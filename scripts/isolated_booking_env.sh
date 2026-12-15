#!/bin/bash
# Isolated Build 203 booking / area / route / fare checks.
# Never deploys functions, rules, indexes, or hosting to production.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" == "--deploy" || "${1:-}" == "deploy" ]]; then
  echo "Refusing to deploy. This environment stays on this machine."
  exit 1
fi

echo "Isolated Build 203 booking tests. Production hello-tiktok-57dc5 is not contacted."
echo "No Google Directions calls in this harness (fixtures + pure functions only)."

node --test \
  functions/test/build203_booking_isolation.test.js \
  functions/test/fare_quote.test.js \
  functions/test/service_area_gate.test.js \
  functions/test/driving_route_select.test.js

echo
echo "Tests passed. Functions, rules, indexes, and hosting were NOT deployed."
echo "Published 1.1.3 and live callables on hello-tiktok-57dc5 are untouched."

if [[ "${1:-}" == "--emulators" ]]; then
  echo
  echo "Starting local emulators on demo project demo-hilla-203."
  echo "UI: http://127.0.0.1:4000  Stop with Ctrl+C. Nothing is written to production."
  exec npx -y firebase-tools@13.35.1 emulators:start \
    --only auth,functions,firestore \
    --project demo-hilla-203
fi

echo "Start emulators with: bash scripts/isolated_booking_env.sh --emulators"
