# OpenMW Android (Andiweli/OpenMW-Android, CaveBros 系) ビルド環境
# - ネイティブ: buildscripts/build.sh（NDK r26b はスクリプト自身が取得）
# - APK: Gradle 8.9 / AGP 8.7.2 / JDK 17 / compileSdk 35
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential gcc-multilib g++-multilib \
        cmake make ninja-build pkg-config autoconf automake libtool \
        python3 python-is-python3 perl nasm yasm \
        git curl wget ca-certificates unzip zip bzip2 xz-utils file rsync patch \
        gettext-base ccache \
        openjdk-17-jdk-headless \
    && rm -rf /var/lib/apt/lists/*

# Android SDK（Gradle の ndkBuild 用に NDK 26.1.10909125 も入れる）
ENV ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ARG CMDLINE_TOOLS=commandlinetools-linux-11076708_latest.zip
RUN mkdir -p $ANDROID_HOME/cmdline-tools \
    && curl -fsSL https://dl.google.com/android/repository/$CMDLINE_TOOLS -o /tmp/clt.zip \
    && unzip -q /tmp/clt.zip -d $ANDROID_HOME/cmdline-tools \
    && mv $ANDROID_HOME/cmdline-tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest \
    && rm /tmp/clt.zip \
    && yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --licenses > /dev/null \
    && $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager \
        "platform-tools" "platforms;android-35" "build-tools;35.0.0" "ndk;26.1.10909125" > /dev/null \
    && chmod -R a+rwX $ANDROID_HOME

ENV PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH \
    GRADLE_USER_HOME=/cache/gradle \
    CCACHE_DIR=/cache/ccache

WORKDIR /work
