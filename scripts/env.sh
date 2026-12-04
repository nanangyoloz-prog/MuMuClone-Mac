#!/usr/bin/env bash
# Isolated environment setup for MuMuClone-Mac (macOS Apple Silicon)

export MUMUCLONE_ROOT="/Users/needcuan/Desktop/MuMuClone-Mac"
export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export ANDROID_SDK_ROOT="/opt/homebrew/share/android-commandlinetools"
export ANDROID_HOME="$ANDROID_SDK_ROOT"
export ANDROID_AVD_HOME="$MUMUCLONE_ROOT/avd_instances"

export PATH="$JAVA_HOME/bin:$ANDROID_SDK_ROOT/emulator:$ANDROID_SDK_ROOT/platform-tools:$ANDROID_SDK_ROOT/cmdline-tools/latest/bin:$PATH"
