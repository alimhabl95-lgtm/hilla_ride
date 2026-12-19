# Build 225 — internal staging QA (driver gate + presence)

**Date:** 19 Dec 2026  
**Git branch (Codemagic):** `internal/staging-build-225` (commit `403c5a3`+)  
**Notification center WIP:** `dev/notification-center-inbox` (not in this build)  
**Production:** `hello-tiktok-57dc5` — **unchanged** (no hosting, functions, global mins, or mandatory activation).  
**Staging backend:** `hilla-ride-stg-209` (driver-only enforcement UI + functions already deployed for gate tests).

## Codemagic workflows (auto on push to `internal/staging-build-225`)

| Workflow | Artifact |
|----------|----------|
| **Hello Tuk-Tuk Flutter Android Staging 225** | `hilla-staging-1.1.6-225.apk` |
| **Hello Tuk-Tuk Flutter iOS Staging 225** | `build/ios/ipa/*.ipa` |

Open [Codemagic → hilla_ride](https://codemagic.io/apps), select the build for branch **`internal/staging-build-225`**, then **Artifacts** for direct downloads.  
iOS staging has **no** App Store Connect publishing block (artifacts only — not uploaded to the production listing).

## Staging admin

| Item | Value |
|------|--------|
| URL | https://hilla-ride-stg-209.web.app |
| Manager phone | **7700000209** |
| Password | **Staging209Hilla!** |
| Driver enforcement | Admin → **App updates** → **Driver updates** section (off by default) |

## Staging test accounts

Password for 215x accounts: **Staging215Test!**

| Role | Phone | Notes |
|------|-------|--------|
| Customer (Android QA) | **7700002151** | createRide / booking |
| Customer (iOS QA) | **7700002152** | iOS 221-style booking tests |
| Driver | **7700002154** | offers, accept, GPS, wallet |
| Alt driver | **7700002153** | isolation / multi-driver |

Private-testing manager flow (if enabled on staging): same manager account above.

## Mobile binaries

### Android staging APK

**Preferred:** Codemagic workflow **`hello-tuk-tuk-flutter-android-staging`** (Linux builder, no Windows CMake lock).

**Local WSL:** requires a **Linux** Flutter SDK (the Windows SDK under `/mnt/c/...` hits CRLF/shebang errors). Script: `scripts/build_android_staging_apk.sh`.

Output name: `hilla-staging-1.1.6-225.apk` — staging Firebase + `HILLA_STAGING=true`.

**Note:** This machine’s Windows `flutter build` failed with CMake file-lock; Gradle `--stop` and `arm64`-only splits did not clear it.

### iOS staging IPA (Codemagic — separate from production listing)

Workflow: **`hello-tuk-tuk-flutter-ios-staging`**  
Vars: `BUILD_NAME=1.1.6`, `BUILD_NUMBER=225`, `HILLA_STAGING=true`  
Post-build check enforces Firebase project **`hilla-ride-stg-209`**.  
`submit_to_testflight: false` — internal artifact only; **do not** treat as production App Store build.

Trigger manually in Codemagic (no store submission).

## Device test matrix (physical)

1. **Driver-only updates (staging admin)**  
   - Enforcement **off**: driver build **222** still receives offers.  
   - Enforcement **on**, driver min **225**: build **222** sees **mandatory update** in `AppGate` (not silent silence); no new offers; active trip can still end.  
   - Kill switch off → offers resume.

2. **Ride flow**  
   Background GPS, locked-screen ride request sound, accept, in-trip tracking, cash fare, commission, wallet debit on `confirmCashCollected`.

3. **Network recovery**  
   Airplane mode mid-idle → restore → presence heartbeat resumes (≤60 min GPS rule unchanged).

4. **Customers on 221/222 behaviour**  
   On **production**, unchanged; on **staging**, script-proven book/create with globals untouched.

## Production RC (after staging PASS only)

Same **git tree** that passed staging device QA:

```bash
./scripts/build_production_release.sh   # Linux/WSL — AAB, no HILLA_STAGING
```

iOS: **`hello-tuk-tuk-flutter-ios`** (`HILLA_STAGING=false`, `BUILD_NUMBER=225`).  
No Play/App Store publish without explicit approval.

## Automated backend staging (already PASS)

`hilla_driver_updates_stg`: `node scripts/driver_version_gate_staging_test.js`