# Driver role-based updates — staging QA report

**Project:** `hilla-ride-stg-209` only (no production deploy)  
**Date:** 2026-12-19  
**Isolated bundle:** `hilla_driver_updates_stg` worktree (`tmp/driver-updates-stg-deploy` @ `338380b` + driver-gate patch)

## Deployed

| Surface | Items |
|--------|--------|
| Admin hosting | https://hilla-ride-stg-209.web.app — driver enforcement section + kill switch |
| Functions | `saveAppConfig`, ride callables, **`onRideDispatchSync`** (auto-dispatch must ship with the driver build filter) |

## Automated staging matrix — **PASS**

`tmp/driver_version_gate_staging_result.json`  
`hilla_driver_updates_stg`: `node scripts/driver_version_gate_staging_test.js`

| Check | Result |
|-------|--------|
| Global customer mins not raised | PASS |
| Android customer **222** books (enforcement off) | PASS |
| iOS customer **221** books (enforcement off) | PASS |
| Outdated driver excluded from new offers (enforcement on, min **225**) | PASS |
| `acceptRide` → **`driver_update_required`** | PASS |
| Active trip completion not blocked | PASS |
| Full callable cash ride + wallet settlement | PASS |
| Kill switch off | PASS |

**Dart:** `published_update_policy_test.dart` 10/10 PASS.

## Manual / device still open

- Private test ride on **Android + iOS** (GPS, notification sound, UX) on staging builds with `HILLA_STAGING=true`.
- Driver **AppGate** mandatory message on outdated build (policy unit-tested; confirm on device).
- **Production** 222/221 customers — not exercised (by approval).

## Release artifacts (build **225**)

- `pubspec.yaml` and Codemagic `BUILD_NUMBER` set to **225** in the main mobile tree (presence + driver gate).
- Signed **AAB**: Windows CMake file-lock blocked local `flutter build appbundle`; use Linux/WSL or Codemagic/Android CI (existing **223** WSL path in release docs).
- **iOS**: run Codemagic `hello-tuk-tuk-flutter-ios` workflow after push (no store submit without approval).

**Not done:** production deploy, store submission, production mandatory driver enforcement, raising global customer mins.