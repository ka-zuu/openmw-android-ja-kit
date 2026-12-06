#!/bin/bash
# ビルド用コンテナでコマンドを実行する。
#   docker/run.sh <command...>
# - プロジェクト直下を /work にマウントする（buildscripts/{build,downloads,prefix,toolchain} はホスト側に残る）
# - Gradle / ccache のキャッシュは ./cache/ に保存する（ccache は build.sh に --ccache を付けたときだけ使われる）
# - ホストのユーザー ID で実行する（root 所有のファイルを作らない）
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE=openmw-android-build:latest

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build -t "$IMAGE" "$ROOT/docker"
fi
mkdir -p "$ROOT/cache/gradle" "$ROOT/cache/ccache" "$ROOT/cache/home"

TTY_ARGS=()
[ -t 0 ] && TTY_ARGS=(-it)

exec docker run --rm "${TTY_ARGS[@]}" \
    -u "$(id -u):$(id -g)" \
    -e HOME=/cache/home \
    -e ANDROID_USER_HOME=/cache/home/.android \
    -e JAVA_TOOL_OPTIONS=-Duser.home=/cache/home \
    -e CCACHE_MAXSIZE=20G \
    -v "$ROOT:/work" \
    -v "$ROOT/cache:/cache" \
    -w /work \
    "$IMAGE" "$@"
