#!/usr/bin/env bash
# Production-signed artifacts after staging QA. Never pass HILLA_STAGING.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_NAME="${BUILD_NAME:-1.1.6}"
BUILD_NUMBER="${BUILD_NUMBER:-225}"

if [[ "${HILLA_STAGING:-}" == "true" ]]; then
  echo "ERROR: Refusing production build with HILLA_STAGING=true"
  exit 1
fi

echo "=== Production Android AAB ${BUILD_NAME} (${BUILD_NUMBER}) ==="
flutter pub get
flutter build appbundle --release \
  --build-name="$BUILD_NAME" \
  --build-number="$BUILD_NUMBER" \
  --dart-define=HILLA_RIDE_DIAGNOSTICS=false

echo "AAB: build/app/outputs/bundle/release/app-release.aab"
echo "iOS: run Codemagic workflow hello-tuk-tuk-flutter-ios (HILLA_STAGING=false)."