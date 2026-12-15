# Isolated Build 203 booking / area / route / fare checks.
# Never deploys functions, rules, indexes, or hosting to production.
param(
  [switch]$Emulators,
  [switch]$Deploy
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Root) { $Root = (Resolve-Path "$PSScriptRoot\..").Path }
Set-Location $Root

if ($Deploy) {
  Write-Host "Refusing to deploy. This environment stays on this machine."
  exit 1
}

Write-Host "Isolated Build 203 booking tests. Production hello-tiktok-57dc5 is not contacted."
Write-Host "No Google Directions calls in this harness (fixtures + pure functions only)."

Push-Location functions
try {
  node --test `
    test/build203_booking_isolation.test.js `
    test/fare_quote.test.js `
    test/service_area_gate.test.js `
    test/driving_route_select.test.js
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
finally {
  Pop-Location
}

Write-Host ""
Write-Host "Tests passed. Functions, rules, indexes, and hosting were NOT deployed."
Write-Host "Published 1.1.3 and live callables on hello-tiktok-57dc5 are untouched."

if ($Emulators) {
  Write-Host ""
  Write-Host "Starting local emulators on demo project demo-hilla-203."
  Write-Host "UI: http://127.0.0.1:4000  Stop with Ctrl+C. Nothing is written to production."
  npx -y firebase-tools@13.35.1 emulators:start `
    --only auth,functions,firestore `
    --project demo-hilla-203
  exit $LASTEXITCODE
}

Write-Host "Start emulators with: powershell -File scripts/isolated_booking_env.ps1 -Emulators"
