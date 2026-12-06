#!/bin/bash
# 素材を取得して、ビルドできる状態にする。何度実行してもよい。
#   scripts/setup.sh [日本語フォークのソース ZIP]
#
# 1. 日本語フォークのソース ZIP から日本語化パッチを作る（generated/）
# 2. Android ポート（Andiweli/OpenMW-Android）を決まったコミットで取得し、このキットの変更を当てる
# 3. 日本語化パッチを Android ポートに置く（中身が変わったときは、展開済みのソースを退避する）
# 4. 作者のリリース APK から omwfx（ポストエフェクト）を取り出して置く
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# ---- 動作を確認したバージョン（更新するときは AGENTS.md の「更新」を参照）
PORT_REPO=https://github.com/Andiweli/OpenMW-Android.git
PORT_COMMIT=4ef8fef496b09201ca2fde357bc6b5574dda4c9d   # main（0.51.0-20 以降の最新、2026-12 時点）
OMWFX_TAG=0.51.0-20
OMWFX_APK=OpenMW.0.51-20.apk
ZIP_PAGE=https://nettoge.com/openmw-morrowind-japanese/downloads/

PORT_DIR=android/OpenMW-Android
JA_DIR=$PORT_DIR/source/buildscripts/patches/openmw-ja
BUILD_DIR=$PORT_DIR/source/buildscripts/build

say() { echo "==> $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

for c in git python3 curl unzip docker; do
    command -v "$c" >/dev/null || die "$c が見つからない"
done

# ---- 1. 日本語フォークのソース ZIP
ZIP="${1:-}"
if [ -z "$ZIP" ]; then
    shopt -s nullglob
    zips=(openmw-source-*-ja-locale-beta.zip)
    shopt -u nullglob
    if [ ${#zips[@]} -eq 0 ]; then
        cat >&2 <<EOF
ERROR: 日本語フォークのソース ZIP が無い。
  $ZIP_PAGE
から「openmw-source-YYYYMMDD-ja-locale-beta.zip」（ソースコード版）を手動でダウンロードし、
$ROOT/ に置いてから、もう一度実行すること。
EOF
        exit 2
    fi
    ZIP="${zips[-1]}"   # 名前に日付が入っているので、並べた最後が最新
    [ ${#zips[@]} -gt 1 ] && say "ZIP が複数ある。最新の $ZIP を使う"
fi
[ -f "$ZIP" ] || die "$ZIP が無い"
say "日本語フォーク: $ZIP"

# 外部ファイルを読むので -I を付ける
python3 -I scripts/extract_ja_patch.py "$ZIP" --out generated
[ -s generated/ja-locale.patch ] && [ -s generated/mygui-cjk.patch ] || die "パッチの生成に失敗した"

# ---- 2. Android ポート
if [ ! -d "$PORT_DIR/.git" ]; then
    say "Android ポートを取得: $PORT_REPO ($PORT_COMMIT)"
    mkdir -p "$(dirname "$PORT_DIR")"
    git clone "$PORT_REPO" "$PORT_DIR"
    # 作者のリポジトリへ誤ってプッシュしないようにする
    git -C "$PORT_DIR" remote set-url --push origin DISABLED-do-not-push-upstream
    git -C "$PORT_DIR" checkout -q -b ja-locale "$PORT_COMMIT"
    git -C "$PORT_DIR" apply --index "$ROOT/patches/android-port.patch" \
        || die "patches/android-port.patch が当たらない"
    git -C "$PORT_DIR" -c user.name=openmw-android-ja-kit -c user.email=kit@localhost \
        commit -q -m "Apply openmw-android-ja-kit changes (patches/android-port.patch)"
    # 生成した日本語化パッチは Android ポートの git では管理しない
    printf '%s\n' "/source/buildscripts/patches/openmw-ja/*.patch" >> "$PORT_DIR/.git/info/exclude"
else
    say "Android ポートは取得済み: $PORT_DIR（ブランチ $(git -C "$PORT_DIR" branch --show-current)）"
    if ! git -C "$PORT_DIR" apply --reverse --check "$ROOT/patches/android-port.patch" 2>/dev/null; then
        echo "WARNING: $PORT_DIR に patches/android-port.patch がそのままの形で入っていない。" >&2
        echo "         上流を取り込んだあとなら問題ない。そうでなければ AGENTS.md の「更新」を参照" >&2
    fi
fi

# ---- 3. 日本語化パッチを置く
mkdir -p "$JA_DIR"
changed=()
for f in generated/ja-locale.patch generated/mygui-cjk.patch patches/android-ja-runtime.patch; do
    name="$(basename "$f")"
    if ! cmp -s "$f" "$JA_DIR/$name"; then
        cp "$f" "$JA_DIR/$name"
        changed+=("$name")
    fi
done
if [ ${#changed[@]} -eq 0 ]; then
    say "日本語化パッチは前回と同じ"
else
    say "日本語化パッチを置いた: ${changed[*]}"
    # ExternalProject はパッチの中身が変わっても当て直さないので、展開済みのソースを退避して
    # 展開からやり直させる（依存ライブラリのビルドはそのまま使われる）
    stamp="$(date +%Y%m%d-%H%M%S)"
    for arch_dir in "$BUILD_DIR"/*/; do
        [ -d "$arch_dir" ] || continue
        targets=(openmw-prefix)
        [[ " ${changed[*]} " == *" mygui-cjk.patch "* ]] && targets+=(mygui-prefix)
        for t in "${targets[@]}"; do
            if [ -d "$arch_dir$t" ]; then
                mv "$arch_dir$t" "$arch_dir$t.old-$stamp"
                say "退避: $arch_dir$t → $t.old-$stamp（ビルドが通ったら消してよい）"
            fi
        done
    done
fi

# ---- 4. omwfx
scripts/fetch_omwfx.sh "$OMWFX_TAG" "$OMWFX_APK"

say "準備完了。次は scripts/build_apk.sh でビルドする"
