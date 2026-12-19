#!/usr/bin/env bash
# Build 225 staging APK on Linux/WSL (avoids Windows CMake file-lock).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_NAME="${BUILD_NAME:-1.1.6}"
BUILD_NUMBER="${BUILD_NUMBER:-225}"
GS_PROD="android/app/google-services.json"
GS_STG="android/app/google-services.staging.json"
GS_BACKUP=""

restore_gs() {
  if [[ -n "$GS_BACKUP" && -f "$GS_BACKUP" ]]; then
    cp "$GS_BACKUP" "$GS_PROD"
    rm -f "$GS_BACKUP"
  fi
}
trap restore_gs EXIT

if [[ ! -f "$GS_STG" ]]; then
  echo "ERROR: missing $GS_STG"
  exit 1
fi

GS_BACKUP="$(mktemp)"
cp "$GS_PROD" "$GS_BACKUP"
cp "$GS_STG" "$GS_PROD"
echo "Staging Firebase (hilla-ride-stg-209) bound for this APK."

flutter pub get
flutter build apk --release \
  --build-name="$BUILD_NAME" \
  --build-number="$BUILD_NUMBER" \
  --dart-define=HILLA_STAGING=true

OUT="build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -f "$OUT" ]]; then
  echo "ERROR: APK missing at $OUT"
  exit 1
fi
DEST="build/app/outputs/flutter-apk/hilla-staging-${BUILD_NAME}-${BUILD_NUMBER}.apk"
cp "$OUT" "$DEST"
echo "OK: $DEST ($(du -h "$DEST" | cut -f1))"