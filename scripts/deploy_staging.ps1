# Isolated Build 209 admin/backend staging. Never targets production.
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Root) { $Root = (Resolve-Path "$PSScriptRoot\..").Path }
Set-Location $Root

$Project = "hilla-ride-stg-209"
if ($Project -eq "hello-tiktok-57dc5") {
  throw "Refusing production project."
}

Write-Host "Deploying isolated staging to $Project. Production hello-tiktok-57dc5 is not used."

Write-Host "Building staging admin web..."
flutter build web --release -t lib/main_admin.dart -o build/web_admin --no-wasm-dry-run --dart-define=HILLA_STAGING=true
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Allowing iPhone Safari to focus login fields..."
$indexFile = Join-Path $Root "build\web_admin\index.html"
$overlayFile = Join-Path $Root "scripts\staging_safari_login_overlay.html"
if (Test-Path $indexFile) {
  $html = Get-Content $indexFile -Raw
  $html = $html.Replace('width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover', 'width=device-width, initial-scale=1, viewport-fit=cover')
  if (Test-Path $overlayFile) {
    $overlay = Get-Content $overlayFile -Raw
    if ($html -notmatch 'hilla-safari-login') {
      $html = $html.Replace('</body>', ($overlay.Trim() + "`n</body>"))
    }
  }
  Set-Content -Path $indexFile -Value $html -NoNewline
}

Write-Host "Copying Arabic admin guide into staging hosting..."
$guideSrc = Join-Path $Root "docs\admin-guide-ar-build209"
$guideDest = Join-Path $Root "build\web_admin\guide"
New-Item -ItemType Directory -Force -Path $guideDest | Out-Null
Copy-Item -Recurse -Force "$guideSrc\*" $guideDest
Copy-Item -Force (Join-Path $Root "docs\admin-user-guide-ar-build209.md") (Join-Path $guideDest "admin-user-guide-ar-build209.md")
Copy-Item -Force (Join-Path $Root "docs\build209-staging.md") (Join-Path $guideDest "build209-staging.md")

Write-Host "Deploying Firestore rules/indexes and admin hosting to staging only..."
firebase.cmd deploy --config firebase.staging.json --project $Project --only firestore:rules,firestore:indexes,hosting
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host ""
Write-Host "Staging admin: https://hilla-ride-stg-209.web.app"
Write-Host "Functions were not deployed (staging functions stay off until a separate approval)."
Write-Host "Production functions, prices, campaigns and updates were not changed."
