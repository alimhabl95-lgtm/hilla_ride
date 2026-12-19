#!/bin/bash
set -euo pipefail
export JAVA_HOME="$HOME/dev/jdk"
export ANDROID_HOME="$HOME/dev/android-sdk"
export PATH="$HOME/dev/flutter/bin:$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"

SRC_WIN="/mnt/c/Users/Bi/Projects/hilla_ride_hotfix_1.1.4"
DEST="$HOME/hilla_build_228_$$"
mkdir -p "$DEST"
rsync -a --delete \
  --exclude build --exclude .dart_tool --exclude .git --exclude tmp \
  "$SRC_WIN/" "$DEST/"

cd "$DEST"
flutter pub get
python3 scripts/patch_cloud_firestore_settings.py "$DEST"
flutter test test/mobile_startup_test.dart test/customer_startup_flicker_test.dart test/announcement_notification_center_test.dart test/firestore_settings_once_test.dart test/commercial_ad_policy_test.dart
flutter build apk --release --build-name=1.1.6 --build-number=228
flutter build appbundle --release --build-name=1.1.6 --build-number=228

OUT="/mnt/c/Users/Bi/Desktop"
cp -f build/app/outputs/flutter-apk/app-release.apk "$OUT/hilla-prod-1.1.6-228.apk"
cp -f build/app/outputs/bundle/release/app-release.aab "$OUT/hilla-prod-1.1.6-228.aab"
echo "WSL_BUILD_OK apk+aab on Desktop"
AAPT="$(find "$ANDROID_HOME/build-tools" -name aapt -type f 2>/dev/null | sort -V | tail -1)"
if [ -n "$AAPT" ]; then
  "$AAPT" dump badging build/app/outputs/flutter-apk/app-release.apk | grep -E 'package:|versionCode|versionName' || true
fi
