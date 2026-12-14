#!/bin/bash
# Local checks for customer lookup and promotional campaigns.
# Never deploys functions, rules, indexes, or hosting.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" == "--deploy" || "${1:-}" == "deploy" ]]; then
  echo "Refusing to deploy. This environment stays on this machine."
  exit 1
fi

echo "Isolated function tests. Production project hello-tiktok-57dc5 is not contacted."
node --test \
  functions/test/promotional_campaigns.test.js \
  functions/test/fare_quote.test.js \
  functions/test/app_version_gate.test.js

if [[ "${1:-}" == "--emulators" ]]; then
  echo "Starting local emulators on demo project demo-hilla-198."
  echo "Stop them with Ctrl+C. Nothing is written to production."
  exec npx -y firebase-tools@13.35.1 emulators:start \
    --only auth,functions,firestore \
    --project demo-hilla-198
fi

echo "Tests passed. Functions, rules, indexes, and admin hosting were not deployed."
echo "Start the local emulators with: bash scripts/isolated_campaign_env.sh --emulators"
