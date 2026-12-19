# Build 228 (1.1.6) — finalization report

**Date:** 2026-12-19  
**Branch:** `release/public-inbox-presence`  
**Version:** `1.1.6+228`  
**Production project:** `hello-tiktok-57dc5`  
**Release approval:** blocked until physical-device testing passes and final approval is given.  
**Publication:** none. No public release, no production deploy, no mandatory update.

## 1. Firestore settings applied once

Build 227 aborted because `cloud_firestore` assigned `FIRFirestore.settings` after Firestore had already started.

Build 228 applies the 20 MB persistent cache settings once, before first use:

- iOS: `HillaApplyFirestoreSettingsIfNeeded()` runs after Firebase is configured and before Flutter starts. Native presence calls the same function before its first Firestore write.
- Android: `HillaApplication.onCreate()` applies the same settings. Presence and ride-offer reads call `applyIfNeeded()` again; a second call is a no-op.
- Dart mobile startup no longer assigns Firestore settings.
- The `cloud_firestore` 6.6.0 plugin is patched at build time. After the host assignment succeeds, the plugin reuses the existing instance settings and does not assign again.
- The previous swizzle, `@catch`, and silent ignore of later `setSettings:` calls were removed. A settings failure now surfaces.

Offline persistence remains enabled. Cache size remains 20 MB.

## 2. Second iOS crash report

Only one Build 227 crash file is present on this machine:

`C:\Users\Bi\Downloads\Runner-2026-12-19-132533.ips`

Searched Downloads, Desktop, Documents, the project tree, and the earlier App Store Connect crash-submission dumps. No second `.ips` or `.crash` file was found.

The earlier 12:59 Asia/Baghdad crash was reported without a crash file. That event cannot be matched to a root cause.

The available 13:25:33 report remains the already-started Firestore settings abort:

- `EXC_CRASH (SIGABRT)`, uncaught Objective-C exception, Thread 0
- UUID `9E95E37C-DFBA-3741-A792-5BA54A2D4EE1`
- `querySnapshot` → plugin instance create → `-[FIRFirestore setSettings:]` → `Firestore::set_settings` → `ThrowIllegalState`

A second report with the same frames would be the same root cause. No such second report is available to confirm.

## 3. Offline cache, network recovery, background GPS, Firebase sync

Source still enables persistence and the 20 MB cache. Native presence still writes fresh GPS and independent heartbeats, retries after network recovery, and does not rewrite a stale coordinate. The 60-minute GPS rule is unchanged.

These paths were not re-run on a physical phone in this session.

| Check | Result |
|------|--------|
| Persistence and 20 MB cache configured once before first use | **PASS** in source and Android build |
| Offline cache read after a previous online session | **NOT TESTED** on device |
| Network recovery after airplane mode | **NOT TESTED** on device |
| Background GPS / heartbeat | **NOT TESTED** on device |
| Firebase sync after reconnect | **NOT TESTED** on device |

## 4. Notification center

Local 228 source now includes:

- Customer bell opens `AnnouncementsScreen(audience: 'customers')` with an unread badge
- Driver header bell opens `AnnouncementsScreen(audience: 'drivers')` with an unread badge
- Driver side menu and customer menu open the same inbox
- Inbox reads `announcements` and the existing visible competitions
- Query errors are shown instead of an empty list
- Tapping an item opens announcement or competition details, including dates, prizes, and rules
- Production `announcements` is still empty; the three live New Year competitions remain the inbox source

| Check | Result |
|------|--------|
| Customer bell navigation in source | **PASS** |
| Driver bell navigation in source | **PASS** |
| Competition fallback without writing production data | **PASS** |
| Unread badge widgets | **PASS** in source and widget test |
| Detail screen fields | **PASS** in source |
| Physical customer and driver inbox | **NOT TESTED** |

## 5. Commercial advertisements

Read-only production inspection at 2026-12-19 14:36 Asia/Baghdad:

| Field | Value |
|------|--------|
| Active ad | `commercial_ads/ad_1797616985066` |
| Title | مشاويرك تربحك لغاية 25,000 دينار! |
| Placement | `banner` |
| Targeting | `allCustomers=false`, `allActiveAreas=true` |
| Window | 2026-12-17 21:00Z → 2026-12-31 20:59:59Z |
| Daily cap | 5 |
| Catalog version | `1797616985363` |

Targeting and campaign rules were not changed.

Eligible customers below today's cap exist. Examples with count 1: `+9647838155544`, `+9647718810240`. The earlier tester `+9647731030415` is still at 5/5 today, so that account must not be used to judge banner visibility.

| Check | Result |
|------|--------|
| Active production ad, dates, targeting, cap | **PASS** |
| Eligible customer below daily cap identified | **PASS** |
| Banner visible on a physical eligible account | **NOT TESTED** |

## 6. Production data

No production writes, announcement backfill, competition edits, reward changes, wallet changes, or notification sends were made.

Live competitions remain:

- `pW1DX4rgoFocYjGTRgPM` customer
- `oxn5HldxRPAohslFWvt2` driver
- `y65aIMfdMV3lnpEqmNXm` customer

## 7. Regression tests

`flutter test` on this machine: **253 tests passed**.

Covered in automation: startup, inbox models, ad policy, fares/quotes, wallets, ride offline overlay, presence publish rules, driver dashboard.

Physical booking, acceptance, cancellation, completion, payment, notification delivery, and background presence were not run.

| Area | Result |
|------|--------|
| Automated unit/widget suite | **PASS** |
| Booking | **NOT TESTED** on device |
| Ride acceptance | **NOT TESTED** on device |
| Cancellation | **NOT TESTED** on device |
| Completion | **NOT TESTED** on device |
| Fares | **PASS** automated; **NOT TESTED** on device |
| Wallets | **PASS** automated; **NOT TESTED** on device |
| Payments | **NOT TESTED** on device |
| Notifications | **NOT TESTED** on device |
| Background presence | **NOT TESTED** on device |
| 20 cold launches, including offline/recovery | **NOT TESTED** |

## 8. Build artifacts

### Android — PASS

Signed production-test artifacts on the Desktop:

- `C:\Users\Bi\Desktop\hilla-prod-1.1.6-228.apk` (71,714,033 bytes)
- `C:\Users\Bi\Desktop\hilla-prod-1.1.6-228.aab` (71,582,326 bytes)

Verified:

- package `com.hillaride.hilla_ride`
- versionName `1.1.6`, versionCode `228`
- application class `com.hillaride.hilla_ride.HillaApplication`
- signer `CN=Ali Mohammed Habl Al-Isawi, OU=Hello Tuk-Tuk, O=Hello Tuk-Tuk, L=Hilla, ST=Babil, C=IQ`
- certificate SHA-256 `6aa8681e9c7be274bea2a52490ffd547bd16cb0504bf2b16d716f2e8cbbc5a08`

### iOS — NOT TESTED / not uploaded

This Windows machine cannot produce an XCArchive. Internal TestFlight upload requires the 228 sources on Codemagic. The remote branch is still the 227 commit. The 228 sources are local and uncommitted. No XCArchive, dSYM, or 228 TestFlight build was produced.

Codemagic workflow `hello-tuk-tuk-flutter-ios-release-228-internal` is prepared to retain the IPA, XCArchive, dSYMs, and xcodebuild logs after those sources are committed and pushed.

## 9. Physical-device testing checklist

Use Build 228 only. Do not enable a mandatory update.

### iOS crash and startup

1. Install 228 from internal TestFlight after it is uploaded.
2. Cold-launch 20 times, including 5 launches in airplane mode and 5 after restoring network.
3. Confirm the app stays open for at least 15 minutes in the foreground.
4. Confirm no `SIGABRT` / settings abort.

### Offline, cache, sync

5. Open customer and driver home online, then enable airplane mode and reopen the app.
6. Confirm cached rides, inbox, and ads catalog still load or show a real error.
7. Restore network and confirm Firestore listeners refresh.

### Background presence

8. Driver online, lock the phone, walk or drive for 10 minutes.
9. Confirm fresh GPS and heartbeat continue.
10. Confirm a stale coordinate is not rewritten.
11. Confirm the 60-minute dispatch rule is unchanged.

### Notification center

12. Customer bell opens the customer inbox, not another tab.
13. Driver bell opens the driver inbox, not ride requests.
14. Existing New Year competitions appear for the matching role.
15. Unread badge appears, then clears after the inbox is opened.
16. Competition details show title, description, dates, prizes, and rules.

### Commercial ads

17. Sign in with an eligible customer below today's cap, for example `+9647838155544` if that account is available for testing.
18. Do not use `+9647731030415` for this check; that account is already at 5/5 today.
19. Confirm the banner follows the existing area, date, hour, and cap rules.

### Ride regression

20. Customer books a ride.
21. Driver accepts.
22. Cancel one ride from customer and one from driver, on separate trips.
23. Complete a ride and confirm the fare.
24. Confirm wallet balances and payment records.
25. Confirm ride and inbox notifications arrive and open the correct screen.

## PASS / FAIL / NOT TESTED

| Item | Result |
|------|--------|
| Firestore settings applied once, no swallowed exceptions | **PASS** in source and Android build |
| Second iOS crash report analyzed | **FAIL** — second report not found |
| Available 13:25 iOS crash root cause | **PASS** — already-started settings abort |
| Offline cache / network recovery / background GPS / sync on device | **NOT TESTED** |
| Customer and driver notification center in source | **PASS** |
| Notification center on device | **NOT TESTED** |
| Production ad document and eligible below-cap customers | **PASS** |
| Ad visible on an eligible physical account | **NOT TESTED** |
| Competitions, rewards, balances, production data preserved | **PASS** |
| Automated regression suite | **PASS** — 253 tests |
| Physical ride, wallet, payment, notification, presence regression | **NOT TESTED** |
| Android 1.1.6+228 signed APK and AAB on Desktop | **PASS** |
| iOS 228 internal TestFlight, XCArchive, dSYM, logs | **NOT TESTED** — not built or uploaded |
| Public release / production deploy / mandatory update | not done |
| Release approval | **FAIL** until physical-device testing passes |

## Still required

1. Commit and push the 228 sources if internal TestFlight should be built.
2. Upload iOS 228 to internal TestFlight only.
3. Run the physical-device checklist above.
4. Keep publication, production deploys, and mandatory updates blocked until that testing passes and final approval is given.
