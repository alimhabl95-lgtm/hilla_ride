# Final release verification — presence builds 223 / 224

**Status:** Read-only / field testing complete where noted. **No production deploy**, **no store submit**, **no mandatory driver enforcement activated** without explicit approval.

**Evidence date:** 2026-12-19 (Baghdad). Designated private-test driver tail `WPmsP2` (+9647810860777, Shumali).

---

## 1. Installed build numbers

| Platform | Expected | Verification | Result |
|----------|----------|--------------|--------|
| Android presence release | **223** | Tested on device; prod `users.appBuild` was **223** during Android session (later account moved to iOS). | **PASS** |
| iOS presence release | **224** | Prod `users.appBuild` **224**, `presenceVersion: 2`. | **PASS** |
| Main repo `pubspec.yaml` | `1.1.6+224` | Single tree bump for iOS; Android **223** APK/AAB should be built from presence release branch/commit with `1.1.5+223` (or agreed unified version). | **NOT VERIFIED** in this workspace until AAB is built |

---

## 2. Presence & connectivity (locked screen + offline)

| Check | Android 223 | iOS 224 |
|-------|-------------|---------|
| GPS/HB pause during **intentional ~10 min offline** | Expected (no Firestore writes). ~11 min gap before ride #1602 aligns with disconnect. | N/A for same window |
| Resume after reconnect **without reopening app** | **PASS** (behavioral): notification after restore; native `onAvailable` → `retryPending()` + forced location (code review). Server timestamp resume at minute granularity **NOT VERIFIED**. | **PASS** at snapshot: fresh GPS/HB after iPhone login |
| Prolonged **screen lock** + notify | **PASS** (your physical test) | **PASS** (your physical test + #1603 notified 07:45 Baghdad) |
| 60-minute GPS dispatch rule unchanged | **PASS** (`driver_dispatch_freshness.js` untouched) | **PASS** |
| No artificial stale GPS refresh | **PASS** (`DriverPresencePublisher` design) | **PASS** |

---

## 3. Dispatch, notifications, ride flow

| Check | Result | Notes |
|-------|--------|-------|
| Dispatch eligibility (private test) | **PASS** | #1602 / #1603 matched designated driver |
| FCM / offer notification | **PASS** | `notifiedDriverIds` + your locked-screen delivery |
| Sound (iOS APNs `ride_request.wav`) | **NOT VERIFIED** this session | Previously probed on build 221 |
| Ride acceptance | **NOT VERIFIED** full accept on #1602/#1603 (cancelled quickly) | Earlier private completes #1578–1584 **PASS** |
| Live driver tracking | **NOT VERIFIED** this lock/offline matrix | Standard trip map unchanged |
| Fare / commission / wallet settlement | **NOT VERIFIED** on 223/224 private cancel rides | Prior completed private rides exercised settlement |

---

## 4. Stability & device

| Check | Result |
|-------|--------|
| Crashes | **NOT VERIFIED** (no Crashlytics pass in this task) |
| Permissions | **NOT VERIFIED** automated; manual path used for presence |
| Battery / excessive wakeups | **NOT VERIFIED** (needs Profiler / battery stats on 223/224) |

---

## 5. Release artifacts (prepare only — not uploaded)

| Artifact | Action | Result |
|----------|--------|--------|
| Signed Android **AAB** 223 | Build from isolated presence branch; `flutter build appbundle --release` (use WSL/Linux if Windows CMake lock). | **PENDING** — run after final commit identity frozen |
| iOS **IPA** / archive 224 | Codemagic internal or `flutter build ipa`; TestFlight build **224** already published internally per prior pipeline. | **NOT VERIFIED** in this run |

**Do not** submit to public stores until this report and driver-enforcement staging sign-off are approved.

---

## 6. PASS / FAIL summary

- **Presence + notify after lock/offline:** **PASS** (Android 223 + iOS 224, your tests).
- **Full commercial ride lifecycle on 223/224:** **NOT VERIFIED** (cancelled probes only).
- **Release binaries in hand:** **NOT VERIFIED** until CI/local AAB step completes.

---

## 7. Rollback plan

| Layer | Rollback |
|-------|----------|
| Mobile | Keep store listings on **222 / 221**; do not promote 223/224 to production track until approved. |
| Cloud Functions | Deploy previous `rides.js` / `index.js` revision without `driver_version_gate` hooks (or leave hooks — disabled when `driverUpdateEnforcementEnabled` is false). |
| Admin config | Use **Turn mandatory updates off now** (customer + driver enforcement flags). Do **not** raise `minAndroidBuild` / `minIosBuild`. |
| Driver enforcement feature | Default **off** in code and config; staging-only until explicit prod enable. |