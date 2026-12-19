#!/bin/bash
set -euo pipefail
export JAVA_HOME="$HOME/dev/jdk"
export ANDROID_HOME="$HOME/dev/android-sdk"
export PATH="$HOME/dev/flutter/bin:$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"

SRC_WIN="/mnt/c/Users/Bi/Projects/hilla_ride_hotfix_1.1.4"
DEST="$HOME/hilla_build_226_$$"
mkdir -p "$DEST"
rsync -a --delete \
  --exclude build --exclude .dart_tool --exclude .git --exclude tmp \
  "$SRC_WIN/" "$DEST/"

cd "$DEST"
flutter pub get
flutter build apk --release --build-name=1.1.6 --build-number=226
flutter build appbundle --release --build-name=1.1.6 --build-number=226

OUT="/mnt/c/Users/Bi/Desktop"
cp -f build/app/outputs/flutter-apk/app-release.apk "$OUT/hilla-prod-1.1.6-226.apk"
cp -f build/app/outputs/bundle/release/app-release.aab "$OUT/hilla-prod-1.1.6-226.aab"
echo "WSL_BUILD_OK apk+aab on Desktop"
jarsigner -verify -verbose -certs build/app/outputs/flutter-apk/app-release.apk 2>&1 | head -5 || true
aapt dump badging build/app/outputs/flutter-apk/app-release.apk 2>/dev/null | tr '\n' ' ' || \
  "$ANDROID_HOME/build-tools/"*/aapt dump badging build/app/outputs/flutter-apk/app-release.apk | rg "package:|versionCode|versionName"