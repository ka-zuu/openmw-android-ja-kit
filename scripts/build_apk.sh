#!/bin/bash
# ネイティブ（OpenMW と依存ライブラリ）と APK をビルドし、out/ にコピーする。
#   scripts/build_apk.sh [arm64|x86_64]
#   - arm64（既定）: 実機用
#   - x86_64: エミュレータ専用（docker/emu.sh で使う）
#   - 並列数は JOBS で変えられる（既定: CPU のコア数）
# 初回は依存ライブラリのビルドに数時間かかる。2 回目以降はビルド済みのものが使われる。
# ログは logs/build-<arch>-{native,gradle}.log に残す。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ARCH="${1:-arm64}"
case "$ARCH" in
    arm64) ABI=arm64-v8a ;;
    x86_64) ABI=x86_64 ;;
    *) echo "使い方: $0 [arm64|x86_64]" >&2; exit 1 ;;
esac
JOBS="${JOBS:-$(nproc)}"

SRC=android/OpenMW-Android/source
ASSETS=$SRC/app/src/main/assets
[ -d "$SRC/buildscripts/patches/openmw-ja" ] || { echo "ERROR: 先に scripts/setup.sh を実行すること" >&2; exit 1; }
ls "$ASSETS"/android_omwfx/*.omwfx >/dev/null 2>&1 \
    || { echo "ERROR: omwfx が無い。scripts/setup.sh（または scripts/fetch_omwfx.sh）を実行すること" >&2; exit 1; }

NATIVE_ARGS=(--arch "$ARCH" --jobs "$JOBS" --ccache)
# resources（assets/libopenmw）はアーキテクチャに依存しない。arm64 で配置済みなら x86_64 では上書きしない
if [ "$ARCH" = x86_64 ] && [ -d "$ASSETS/libopenmw" ]; then
    NATIVE_ARGS+=(--no-resources)
fi

mkdir -p logs out
echo "==> ネイティブをビルド: ${NATIVE_ARGS[*]}（ログ: logs/build-$ARCH-native.log）"
docker/run.sh bash -c "cd $SRC/buildscripts && ./build.sh ${NATIVE_ARGS[*]}" </dev/null 2>&1 \
    | tee "logs/build-$ARCH-native.log"

# verifyOpenMwPayload は作者のビルド専用の検査（libopenmw.so の SHA-256 など）なので外す
echo "==> APK をビルド: $ABI（ログ: logs/build-$ARCH-gradle.log）"
docker/run.sh bash -c "cd $SRC && ./gradlew --no-daemon assembleMainlineDebug -x verifyOpenMwPayload -Pabis=$ABI" </dev/null 2>&1 \
    | tee "logs/build-$ARCH-gradle.log"

APK="out/openmw-android-ja-$ARCH-debug.apk"
cp "$SRC/app/build/outputs/apk/mainline/debug/app-mainline-debug.apk" "$APK"
echo "==> できた: $APK"
