# Build 226 (1.1.6) — final report

**Branch:** `release/public-inbox-presence`  
**Version:** `1.1.6+226` (`pubspec.yaml`)  
**Date:** 2026-12-19  

**Overall release readiness:** **CONDITIONAL** — automated gates **PASS**; physical-device and store-artifact checks **pending your Codemagic run and on-device QA**.

---

## 1. Startup optimization

| Item | Status |
|------|--------|
| Remove 3.4s animated tuk-tuk intro | **Done** — `WelcomeSplashGate` no longer blocks the widget tree |
| Static brand splash | **Done** — `StartupSurface` uses `assets/images/app_logo.png` (high-quality), diagonal brand accents, welcome copy |
| No artificial animation delays | **Done** |
| Essential init only before home | **Unchanged** — auth, `AppGate` (global mandatory update), session guard, active ride streams |
| Nonessential async | **Unchanged** — `NotificationService.initialize()` remains post-frame; maps warmup parallels Firebase on mobile |

---

## 2. iOS Build 224 crash investigation

### Evidence available in repo / ops

- **No** `.ips` / symbolicated crash logs were present in the workspace; App Store Connect crash reports were not attached to this session.
- **Production read-only** scan (`tmp/presence_223_224_readonly_result.json`, 2026-12-19) shows an **iOS build 224 driver online** with `presenceVersion: 2`, fresh GPS/heartbeat — so **224 is not universally broken** for all users/devices.

### Likely causes (ranked)

1. **Early native Firebase / presence race (fixed in 226)**  
   `DriverPresenceLocation.start()` could call `FirebaseApp.configure()` before Flutter `Firebase.initializeApp(options: …)`.  
   **226 change:** require Flutter-configured Firebase; removed `resumeIfNeeded()` from `AppDelegate` cold path; resume only when `FirebaseApp.app() != nil`.

2. **iOS 26 + Flutter engine VSync (mitigated on 224+ if workaround shipped)**  
   `VSyncWorkaround.m` no-ops touch/keyboard vsync hooks on iOS 26+ to avoid null task-runner crashes. Confirm affected devices run a build that includes `HillaRideInstallVSyncWorkaround()` (present in current `AppDelegate`).

3. **Per-device / one-off** (corrupt install, low storage, MDM) — needs Organizer crash symbolication.

### Build 226 verification (automated only)

| Scenario | Automated | Physical device |
|----------|-----------|-----------------|
| Cold launch | **Not run** | **Required** |
| Repeated launch | **Not run** | **Required** |
| Background resume | **Not run** | **Required** |
| Upgrade from store build without delete | **Not run** | **Required** |

**Crash investigation conclusion:** **INCONCLUSIVE** without crash logs; **226 includes targeted launch hardening** — physical re-test required to confirm **PASS**.

---

## 3. Preserved improvements

All prior scope on this branch remains:

- Native background GPS + heartbeat (Android/iOS)
- Locked-screen ride alerts + sounds
- Reconnect / notification-center inbox + push → announcement detail
- Personalized customer greeting
- Global `decideAppUpdate` only (**driver-only mandatory deferred**)
- Competition public model (no ranks / participant lists in client)

**Not changed:** dispatch, pricing, 60‑minute GPS rule, wallets, commissions, campaigns logic in production.

---

## 4. Final quality assurance

### Automated tests — **PASS**

```text
flutter test test/mobile_startup_test.dart \
  test/customer_startup_flicker_test.dart \
  test/announcement_notification_center_test.dart \
  test/driver_presence_ready_test.dart
```

**13/13 passed** (local, 2026-12-19).

### Staging backend (announcement ordering) — **PASS**

Deployed to **`hilla-ride-stg-209` only** (not production):

- `sendBroadcast` — announcement doc created **before** FCM; payload includes `announcementId`
- `saveCompetition` — same pattern + `competitionId`

```text
firebase deploy --only functions:sendBroadcast,functions:saveCompetition --project hilla-ride-stg-209
```

### Physical / E2E — **NOT RUN (FAIL until completed)**

| Area | Status |
|------|--------|
| Book → accept → track → complete → fare | Not tested this session |
| Cancel flows | Not tested |
| Wallets / commissions / rewards | Not tested (no code changes intended) |
| Staging push → tap → inbox detail | Not tested (needs staging 226 APK/IPA) |
| Backward compat upgrade from Play/App Store build | Not tested |

---

## 5. Release preparation (artifacts)

**Production Firebase** for release workflows: `hello-tiktok-57dc5` (verified in Codemagic scripts).  
**Staging Firebase** for staging workflows: `hilla-ride-stg-209`.

### Codemagic workflows (manual start — no auto push on this branch)

| Workflow | Artifact | Firebase |
|----------|----------|----------|
| `hello-tuk-tuk-flutter-android-release-226` | `hilla-prod-1.1.6-226.apk` + `.aab` | Production |
| `hello-tuk-tuk-flutter-ios-release-226-internal` | IPA build **226** | Production |
| `hello-tuk-tuk-flutter-android-staging-226-inbox` | `hilla-staging-1.1.6-226.apk` | Staging |
| `hello-tuk-tuk-flutter-ios-staging-226-inbox` | Staging IPA | Staging |

**Install locations after you start a build:** Codemagic → build → **Artifacts** tab (paths above).

**Local Windows `flutter build`:** not used (CMake lock history); rely on Codemagic for signed APK/AAB/IPA.

### Build number

**226** is the target for this release candidate. Do **not** rebuild **224** TestFlight unless you explicitly approve replacing that binary.

---

## Summary PASS / FAIL

| Gate | Result |
|------|--------|
| Startup static + no delay | **PASS** (code + widget tests) |
| Feature scope preserved | **PASS** (diff-scoped) |
| Automated unit/widget tests | **PASS** |
| Staging announcement functions | **PASS** (deployed stg-209 only) |
| iOS 224 crash root cause | **INCONCLUSIVE** (mitigations in 226) |
| iOS 226 launch regression | **PENDING** (device) |
| Full ride/wallet/regression QA | **PENDING** (device) |
| Signed APK / AAB / IPA produced | **PENDING** (Codemagic manual) |
| Production deploy / mandatory activation / public release | **NOT DONE** (per your approval gate) |

---

## Recommended next steps (your approval)

1. Push `release/public-inbox-presence` and run **staging** Android/iOS 226 workflows → physical E2E including announcement push on staging.
2. If staging PASS, run **production** `hello-tuk-tuk-flutter-android-release-226` + **iOS release 226 internal** (TestFlight upload only, `submit_to_testflight: false`).
3. Attach **Xcode Organizer** or App Store crash logs for any 224 launch failures to confirm the presence/Firebase hypothesis.
4. After your sign-off: production function deploy for announcements only, then store submission — **not before**.