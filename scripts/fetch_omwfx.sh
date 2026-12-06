#!/bin/bash
# 作者のリリース APK から android_omwfx（ポストエフェクト 5 本）を取り出し、
# Android ポートの assets に置く。assets は .gitignore 対象でリポジトリに無いため、
# クローンし直したときや Gradle の前に一度実行する。
#   scripts/fetch_omwfx.sh [リリースのタグ] [APK のファイル名]
# - 既定は 0.51.0-20 / OpenMW.0.51-20.apk（Android ポートと同じバージョン）
# - APK は cache/upstream-apk/ に置き、すでにあればダウンロードしない
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:-0.51.0-20}"
APK_NAME="${2:-OpenMW.0.51-20.apk}"
REPO=Andiweli/OpenMW-Android

CACHE="$ROOT/cache/upstream-apk"
DST="$ROOT/android/OpenMW-Android/source/app/src/main/assets/android_omwfx"

if [ ! -d "$ROOT/android/OpenMW-Android/source/app" ]; then
    echo "Android ポートが見つからない: $ROOT/android/OpenMW-Android" >&2
    exit 1
fi

mkdir -p "$CACHE"
if [ ! -s "$CACHE/$APK_NAME" ]; then
    URL="https://github.com/$REPO/releases/download/$TAG/$APK_NAME"
    echo "==> $URL をダウンロード"
    curl -fL --retry 3 -o "$CACHE/$APK_NAME.part" "$URL"
    mv "$CACHE/$APK_NAME.part" "$CACHE/$APK_NAME"
else
    echo "==> キャッシュの $CACHE/$APK_NAME を使う"
fi

# 展開先は毎回新しく作る（古い版の omwfx が混ざらないように）
EX="$(mktemp -d "$CACHE/ex.XXXXXX")"
trap 'rm -rf "$EX"' EXIT
unzip -q "$CACHE/$APK_NAME" 'assets/android_omwfx/*.omwfx' -d "$EX"

shopt -s nullglob
files=("$EX"/assets/android_omwfx/*.omwfx)
if [ ${#files[@]} -eq 0 ]; then
    echo "APK に assets/android_omwfx/*.omwfx が無い" >&2
    exit 1
fi

mkdir -p "$DST"
for f in "${files[@]}"; do
    name="$(basename "$f")"
    if cmp -s "$f" "$DST/$name"; then
        echo "  同じ    $name"
    else
        cp "$f" "$DST/$name"
        echo "  配置    $name"
    fi
done
echo "==> ${#files[@]} 本を $DST に置いた"
