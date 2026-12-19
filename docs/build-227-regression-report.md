# Build 227 — regression fixes (226 physical-device findings)

**Branch:** `release/public-inbox-presence`  
**Version:** 1.1.6+227  
**Production Firebase:** `hello-tiktok-57dc5` (no prod backend deploy in this change set)

Feature development is frozen pending comprehensive Android and iOS physical-device testing.

## Verified root causes

| # | Issue | Root cause (verified in code) | Fix (227) | Backend-only? |
|---|--------|-------------------------------|-----------|---------------|
| 1 | **iOS crash after offline reopen** | `FirebaseConfig.ensureInitialized()` re-applied `FirebaseFirestore.instance.settings` on every cold start when `[DEFAULT]` already existed. Reconfiguring Firestore after the native SDK has started can terminate iOS. Secondary: 30s APNs polling on every resume when offline. | Apply Firestore settings once per process; fail-fast FCM on iOS when APNs is unavailable; defer native `resumeIfNeeded` off plugin register. | No — mobile |
| 2 | **Missing commercial ads** | Catalog start was delayed 1.5s. Empty or failed first fetch could leave the home screen without ads until the next catalog version. Targeting, dates, and dismissal were otherwise the published 222 rules. | Start the catalog immediately; read with `serverAndCache`; force refresh on resume. Keep published targeting, including `allActiveAreas` requiring a resolved service area. | No — mobile |
| 3 | **Empty notification center** | Merged inbox streams used `onError: addError`; dashboard filters used `title.trim().isEmpty`, hiding `titleAr`/`titleEn`-only legacy docs. | Resilient merged listeners; `hasDisplayTitle`; cache hydrate that does not overwrite a live snapshot. | No — mobile (data unchanged) |
| 4 | **iOS status bar contrast** | Customer booking home uses light chrome without `SystemUiOverlayStyle`. | Dark status bar icons on customer home. | No — mobile |

**Not obtained:** Symbolicated TestFlight `.ips` for 226.

## Commercial advertisement verification (code)

Compared with published Android 222 / iOS 221:

| Rule | Result |
|------|--------|
| Audience / targeting (`allCustomers`, governorate, district, area) | **PASS** — same `commercialAdMatchesTarget` as 222 |
| Active service-area restriction (`allActiveAreas` requires a resolved area/district/governorate) | **PASS** — restored to published 222 behavior |
| Start / end dates and Iraq daily hours | **PASS** — `commercialAdIsEligible` unchanged |
| Daily impression cap | **PASS** |
| Session dismissal (close hides banner/popup for this session; daily cap still applies) | **PASS** — same as 222 |
| Cache cannot revive paused or expired campaigns | **PASS** — cache load and refresh drop inactive or expired rows; a successful empty catalog replaces the previous cache |
| Fetch error keeps last cache | **PASS** — only on exception, then eligibility still hides expired/paused rows that fail `commercialAdMayRemainCached` on next load |

## Preserved

- Static startup surface and personalized greeting
- Native background GPS / heartbeat / locked-screen ride notifications
- 60-minute GPS eligibility rule
- App gate: global `decideAppUpdate` only
- No production Cloud Functions / Firestore rules deploy
- No notification resend or competition data reset

## PASS / FAIL (pre–physical-device retest)

| Area | Automated | Physical device (226) | 227 |
|------|-----------|----------------------|-----|
| iOS offline reopen | N/A | **FAIL** | **PENDING** TestFlight 227 |
| Commercial ads (prod) | **PASS** (policy + cache tests) | **FAIL** | **PENDING** device retest |
| Notification center (prod) | **PASS** | **FAIL** | **PENDING** device retest |
| Status bar (customer home) | N/A | **FAIL** | **PASS** (code) |
| Startup / greeting / presence | **PASS** | **PASS** | **PASS** (no intentional regressions) |

**Release readiness:** **CONDITIONAL** — internal TestFlight / Android 227 only. No public release.

## Approval still required before

- Production backend deploy or Firestore rules change
- Public store release or mandatory update activation
