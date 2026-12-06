#!/bin/bash
# Android エミュレータ（x86_64、画面なし）で APK を動作確認する。arm64 版は ARM 変換で動くが GLES で落ちるので x86_64 版を使う。
#   docker/emu.sh setup             初回のみ: emulator / system image を取得して AVD を作る
#   docker/emu.sh start             エミュレータをバックグラウンドで起動し、起動完了を待つ
#   docker/emu.sh install [apk]     APK を入れ、全ファイルアクセスを許可する（既定: out/openmw-android-ja-x86_64-debug.apk）
#   docker/emu.sh push-data         ゲームデータ（start 時の EMU_DATA）を /sdcard/ports/Morrowind にコピーする
#   docker/emu.sh shot [file]       画面を PNG で保存する（既定: logs/emu-shot.png）
#   docker/emu.sh mods [file...]    有効にするプラグインを設定する（既定: 本編 3 ESM + tes3jp の 3 ESP + 3 BSA）
#   docker/emu.sh play              ランチャーを開き、Play を押す
#   docker/emu.sh smoke [apk]       動作テスト: (起動 → install →) Play → 監視し、スクショとログを logs/ に残す。終了時に必ずエミュレータを止める
#   docker/emu.sh tap X Y / key K / text S   画面のタップ・キー入力・文字入力（手で触る用）
#   docker/emu.sh adb <args...>     コンテナ内の adb を実行する
#   docker/emu.sh stop              エミュレータを止める（start で手動確認したあとも必ず止める）
# SDK は cache/android-emu-sdk、AVD は cache/android-emu-avd に置く（ホストを汚さない）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE=openmw-android-emu:latest
NAME=openmw-emu
AVD=omw34
SYSIMG="system-images;android-34;google_apis;x86_64"
# ゲームデータのフォルダ（Data Files の中身と Morrowind.ini があるフォルダ）。push-data で使う
DATA_DEFAULT="${EMU_DATA:-}"

ensure_image() {
    if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
        docker image inspect openmw-android-build:latest >/dev/null 2>&1 \
            || docker build -t openmw-android-build:latest "$ROOT/docker"
        docker build -t "$IMAGE" -f "$ROOT/docker/Dockerfile.emu" "$ROOT/docker"
    fi
    mkdir -p "$ROOT/cache/android-emu-sdk" "$ROOT/cache/android-emu-avd" "$ROOT/cache/home"
}

ENV_ARGS=(
    -e HOME=/cache/home
    -e ANDROID_SDK_ROOT=/cache/android-emu-sdk
    -e ANDROID_HOME=/cache/android-emu-sdk
    -e ANDROID_AVD_HOME=/cache/android-emu-avd
    -e ANDROID_EMULATOR_HOME=/cache/home/.android
)
PATH_IN=/cache/android-emu-sdk/emulator:/cache/android-emu-sdk/platform-tools:/opt/android-sdk/cmdline-tools/latest/bin:/usr/bin:/bin

in_running() { docker exec "${ENV_ARGS[@]}" -e PATH="$PATH_IN" "$NAME" "$@"; }

PKG=com.ast.openmw

# ランチャーの画面要素から、text が一致するボタンの中心座標を返す（座標の決め打ちを避ける）
find_button() {
    in_running adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 1
    in_running adb shell cat /sdcard/ui.xml | grep -o '<node[^>]*>' | grep "text=\"$1\"" | head -1 \
        | sed -nE 's/.*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]".*/\1 \2 \3 \4/p' \
        | awk '{ print int(($1+$3)/2), int(($2+$4)/2) }'
}

# ランチャーの Mods 画面の状態（SQLite: databases/ModsDatabase, table mod）を直接書き換える。
# type 1 = プラグイン、2 = BSA。指定したファイルだけを、指定した順で有効にする。
MODS_DEFAULT="Morrowind.esm Tribunal.esm Bloodmoon.esm tes3jp_Morrowind.esp tes3jp_Tribunal.esp tes3jp_Bloodmoon.esp"
BSA_DEFAULT="Morrowind.bsa Tribunal.bsa Bloodmoon.bsa"
set_mods() {
    local sql="UPDATE mod SET enabled=0 WHERE type IN (1,2);" i=0 f
    # shellcheck disable=SC2068
    for f in ${@:-$MODS_DEFAULT}; do
        i=$((i + 1)); sql+="UPDATE mod SET enabled=1, load_order=$i WHERE type=1 AND filename='$f';"
    done
    for f in $BSA_DEFAULT; do
        i=$((i + 1)); sql+="UPDATE mod SET enabled=1 WHERE type=2 AND filename='$f';"
    done
    in_running adb shell am force-stop "$PKG"
    if ! in_running adb shell "run-as $PKG sqlite3 databases/ModsDatabase \"select count(*) from mod\"" >/dev/null 2>&1; then
        echo "Mods database not found: open the launcher, set the game data folder, and open Mods once" >&2; return 1
    fi
    # load_order が重複しないよう、無効なプラグインは後ろへずらす
    sql+="UPDATE mod SET load_order=load_order+1000 WHERE type=1 AND enabled=0;"
    in_running adb shell "run-as $PKG sqlite3 databases/ModsDatabase \"$sql\""
    in_running adb shell "run-as $PKG sqlite3 databases/ModsDatabase \"select filename from mod where enabled=1 order by type,load_order\"" | tr '\r\n' '  '; echo
}

# ゲーム画面に移ったか、ランチャーが警告ダイアログで止まったか（どちらも Play を押し直す必要はない）
launch_done() {
    in_running adb shell dumpsys activity activities 2>/dev/null | grep -q 'ResumedActivity.*GameActivity' && return 0
    [ -n "$(find_button 'Data files not found' || true)$(find_button 'No content files!' || true)" ]
}

play() {
    in_running adb shell am force-stop "$PKG"
    in_running adb shell am start -n "$PKG/ui.activity.MainActivity" >/dev/null
    local xy="" try
    # 起動直後はタップが無視されることがあるので、ゲーム画面に移るか警告ダイアログが出るまで押し直す
    for try in $(seq 1 6); do
        for _ in $(seq 1 30); do
            # 「応答していません」ダイアログが出ていたら「待機」で閉じる
            local w; w="$(find_button Wait || true)"
            # shellcheck disable=SC2086
            [ -n "$w" ] && in_running adb shell input tap $w
            launch_done && return 0
            xy="$(find_button Play || true)"
            [ -n "$xy" ] && break
            sleep 2
        done
        [ -n "$xy" ] || { echo "Play button not found" >&2; return 1; }
        # shellcheck disable=SC2086
        in_running adb shell input tap $xy
        echo "tapped Play at $xy (try $try)"
        sleep 20
    done
    echo "launcher did not start the game" >&2; return 1
}

smoke() {
    local apk="${1:-}" timeout="${SMOKE_TIMEOUT:-300}" interval="${SMOKE_SHOT_INTERVAL:-30}"
    local log="$ROOT/logs/smoke.log"
    mkdir -p "$ROOT/logs"
    # 成否・中断にかかわらず、終わったらエミュレータを止める（CPU 4 コアとメモリ 4GB を使い続けるため）
    trap 'docker rm -f "$NAME" >/dev/null 2>&1 && echo "emulator stopped"' EXIT
    if ! docker ps --format '{{.Names}}' | grep -qx "$NAME"; then "$0" start; fi
    rm -f "$ROOT"/logs/smoke-*.png
    if [ -n "$apk" ]; then "$0" install "$apk"; fi
    in_running adb logcat -G 16M >/dev/null 2>&1 || true
    in_running adb logcat -c
    local t=0 n=0 result=""
    play || true
    # ランチャーが警告ダイアログで止まっていないか
    if [ -n "$(find_button 'Data files not found' || true)" ]; then
        echo "launcher: game data folder is not set (open the launcher and tap Automatic)" >&2
        result=NG-nodata; timeout=0
    elif [ -n "$(find_button 'No content files!' || true)" ]; then
        echo "launcher: no plugins enabled (run: docker/emu.sh mods)" >&2
        result=NG-nomods; timeout=0
    fi
    while [ "$t" -lt "$timeout" ]; do
        sleep 5; t=$((t + 5))
        if in_running adb logcat -d -b crash,main 2>/dev/null | grep -qE 'Fatal signal|OpenMW launch failed'; then
            result=NG-crash; break
        fi
        if [ $((t % interval)) -eq 0 ]; then
            n=$((n + 1))
            in_running bash -c "adb exec-out screencap -p > /work/logs/smoke-$(printf %02d $n).png"
        fi
    done
    in_running bash -c "adb exec-out screencap -p > /work/logs/smoke-last.png"
    in_running adb logcat -d > "$log"
    if [ -z "$result" ]; then
        if ! grep -q 'OpenMW-Native: openmw.log' "$log"; then result=NG-engine-not-started
        elif ! in_running adb shell pidof "$PKG" >/dev/null 2>&1; then result=NG-exited
        else result=OK; fi
    fi
    echo "---- engine log (tail) ----"
    { grep 'OpenMW-Native: openmw.log' "$log" || true; } | sed 's/.*openmw.log: //' | tail -15
    grep -E 'Fatal signal|F DEBUG +: +#[0-9]+ ' "$log" | head -8 || true
    echo "---- result: $result (${t}s)  screenshots: logs/smoke-*.png  log: logs/smoke.log"
    [ "$result" = OK ]
}

cmd="${1:-}"; shift || true
case "$cmd" in
setup)
    ensure_image
    docker run --rm -u "$(id -u):$(id -g)" "${ENV_ARGS[@]}" -e PATH="$PATH_IN" \
        -v "$ROOT/cache:/cache" "$IMAGE" bash -c "
        set -e
        yes | sdkmanager --sdk_root=\$ANDROID_SDK_ROOT --licenses >/dev/null || true
        sdkmanager --sdk_root=\$ANDROID_SDK_ROOT 'cmdline-tools;latest' 'platform-tools' 'emulator' '$SYSIMG' | tr '\\r' '\\n' | grep -v '^\\s*\\[' | tail -3
        if [ ! -d \$ANDROID_AVD_HOME/$AVD.avd ]; then
            echo no | \$ANDROID_SDK_ROOT/cmdline-tools/latest/bin/avdmanager create avd -n $AVD -k '$SYSIMG' -d pixel_6 --force
            cat >> \$ANDROID_AVD_HOME/$AVD.avd/config.ini <<EOF
hw.ramSize=4096
disk.dataPartition.size=8G
hw.gpu.enabled=yes
hw.gpu.mode=swiftshader_indirect
hw.keyboard=yes
EOF
        fi
        echo setup done"
    ;;
start)
    ensure_image
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    # docker rm -f で止めると AVD のロックが残るので消す
    find "$ROOT/cache/android-emu-avd/$AVD.avd" -maxdepth 1 -name "*.lock" -exec rm -rf {} + 2>/dev/null || true
    DATA="$DATA_DEFAULT"
    MOUNT_DATA=()
    [ -n "$DATA" ] && [ -d "$DATA" ] && MOUNT_DATA=(-v "$DATA:/data-src:ro")
    docker run -d --name "$NAME" -u "$(id -u):$(id -g)" \
        --device /dev/kvm --group-add "$(getent group kvm | cut -d: -f3)" \
        "${ENV_ARGS[@]}" -e PATH="$PATH_IN" \
        -v "$ROOT:/work" -v "$ROOT/cache:/cache" "${MOUNT_DATA[@]}" -w /work \
        "$IMAGE" emulator -avd "$AVD" -no-window -no-audio -no-boot-anim -no-snapshot \
            -gpu "${EMU_GPU:-swiftshader_indirect}" -cores 4 -memory 4096 >/dev/null
    echo "waiting for boot..."
    in_running adb wait-for-device
    for _ in $(seq 1 180); do
        if [ "$(in_running adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
            # 起動直後はシステム UI が重く（ANR）、タップが失われるので落ち着くまで待つ
            echo "booted; settling ${EMU_SETTLE:-60}s"; sleep "${EMU_SETTLE:-60}"
            in_running adb shell settings put secure immersive_mode_confirmations confirmed
            exit 0
        fi
        sleep 5
    done
    echo "boot timeout; see: docker logs $NAME" >&2; exit 1
    ;;
install)
    # アンインストールはしない（ランチャー設定が消え、Android/data に旧 UID のファイルが残って EACCES になる）
    APK="${1:-out/openmw-android-ja-x86_64-debug.apk}"
    in_running adb install -r -g "/work/$APK"
    in_running adb shell appops set com.ast.openmw MANAGE_EXTERNAL_STORAGE allow
    # 「全画面表示中」の初回案内を出さない（ゲーム画面の上に重なってスクショを隠すため）
    in_running adb shell settings put secure immersive_mode_confirmations confirmed
    ;;
push-data)
    # start 時に EMU_DATA を /data-src に読み取り専用でマウントしている
    if ! in_running test -d /data-src; then
        echo "ゲームデータがマウントされていない。EMU_DATA=<ゲームデータのフォルダ> docker/emu.sh start で起動し直すこと" >&2
        exit 1
    fi
    in_running adb shell mkdir -p /sdcard/ports
    in_running adb push /data-src /sdcard/ports/Morrowind_tmp
    in_running adb shell "rm -rf /sdcard/ports/Morrowind && mv /sdcard/ports/Morrowind_tmp /sdcard/ports/Morrowind"
    ;;
shot)
    OUT="${1:-logs/emu-shot.png}"
    in_running bash -c "adb exec-out screencap -p > /work/$OUT"
    echo "$ROOT/$OUT"
    ;;
mods)
    set_mods "$@"
    ;;
play)
    play
    ;;
smoke)
    smoke "$@"
    ;;
tap)
    in_running adb shell input tap "$1" "$2"
    ;;
key)
    in_running adb shell input keyevent "$1"
    ;;
text)
    in_running adb shell input text "$1"
    ;;
adb)
    in_running adb "$@"
    ;;
stop)
    docker rm -f "$NAME" >/dev/null && echo stopped
    ;;
*)
    sed -n '2,15p' "$0"; exit 1
    ;;
esac
