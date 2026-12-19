# Build 227 acceptance failure — verified findings

**Date:** 2026-12-19  
**Production project:** `hello-tiktok-57dc5`  
**Staging project:** `hilla-ride-stg-209`  
**Rebuilds:** stopped. No production writes, no public release, no mandatory update.

The screenshots attached in this session were older GPS notes and a driver UI mock, not the 12:59 iOS crash or the 227 customer home. Findings below are from live production/staging reads, deployed rules, and source.

## 1. iOS intermittent crash — FAIL for release, root cause now verified

The 13:25:33 Asia/Baghdad `.ips` and the matching 227 IPA are now symbolicated. Details are in `docs/build-227-ios-crash-symbolication.md`.

- UUID `9E95E37C-DFBA-3741-A792-5BA54A2D4EE1` matches the crash, IPA Runner, and IPA symbols package
- Faulting path: `querySnapshot` → plugin `getFIRFirestoreFromAppNameFromPigeon` → `-[FIRFirestore setSettings:]` → `Firestore::set_settings` → `ThrowIllegalState`
- The `.ips` file itself has no exception-reason field. The illegal-state settings abort is identified from the symbolicated frames and the Runner binary string
- Local crash guard is prepared and unbuilt
- 20 consecutive cold launches, including offline and recovery, have **not** been run

Release remains blocked until a new internal build passes physical-device regression.

## 2. Commercial advertisements — mixed

### Production document (admin read, 2026-12-19)

| Field | Value |
|------|--------|
| Collection / ID | `commercial_ads/ad_1797616985066` |
| Title | مشاويرك تربحك لغاية 25,000 دينار! |
| Status | `active` |
| Placement | `banner` |
| Targeting | `allCustomers=false`, `allActiveAreas=true`, empty geo ID lists |
| Window | 2026-12-17 21:00Z → 2026-12-31 20:59:59Z |
| Daily cap | 5 |
| Catalog | `config/commercialAdsCatalog` version `1797616985363` |
| Image | HTTP 200, JPEG, 143495 bytes |
| Rules | signed-in users may read `status=='active'`; catalog readable when signed in |

The ad is inside its dates today. Customer home always supplies a district (`_districtFor` falls back to Hashimiya), so `allActiveAreas` can match.

### Live impression evidence

`commercial_ad_daily` has **16** documents for `2026-12-19` and this ad ID. Other customers saw the banner today.

The customer `kIsunCs3onQvDEfx810XDNFRL9w2` (`علي محمد`, `+9647731030415`, role `customer`) recorded:

- 2026-12-18: count **2**
- 2026-12-19: count **5** (daily cap)

Published eligibility hides the banner once `impressionsToday >= maxImpressionsPerDay`. For this account, a missing banner today is explained by the cap, not by a missing production document.

**Not completed:** authenticated production customer query with that account’s password (password not available here). Staging has **0** commercial ads, so staging cannot prove production display.

## 3. Customer notification center — FAIL, two verified causes

### Production announcements collection is empty

Admin `list` and `runQuery` on `announcements` both returned **0** documents.

The three live New Year competitions are present and announced:

| ID | Audience | audienceKey | announcedAt |
|----|----------|-------------|-------------|
| `pW1DX4rgoFocYjGTRgPM` | customer | `customer_visible` | 2026-12-18T16:37:39.896Z |
| `oxn5HldxRPAohslFWvt2` | driver | `driver_visible` | 2026-12-18T17:20:10.315Z |
| `y65aIMfdMV3lnpEqmNXm` | customer | `customer_visible` | 2026-12-18T17:38:27.147Z |

The inbox reads `announcements` only. With that collection empty, the UI correctly shows “No announcements”, even though the competition documents still exist.

`saveCompetition` on production was last updated **2026-12-10**. Local Dec 10/16 backups write an announcement when a competition is published. Those announcement documents are not in production now. Admin rules allow announcement delete. Recent `adminAuditLogs` did not include a broadcast/delete action in the last 30 rows. Deployed function source could not be downloaded (`storage.objects.get` denied).

No production announcement documents were recreated. No pushes were sent.

### Query errors were hidden

Build 227 inbox listeners used `onError: emit()`, so a permission or network failure became an empty list. Staging authenticated customer `7700002151` reproduced this class of failure:

- Customer `users/iSfpnZvykSe39rMAnFB8Zur0OxV2` has **no `role` field**
- Live/local rules require `userDoc().role == 'customer'`
- Authenticated query `announcements where audience==customers` returned **403 PERMISSION_DENIED**
- Staging driver query returned 200 with 0 docs
- Staging `announcements`, `commercial_ads`, and `competitions` are all empty

Production smoke customer `ouPkwhuMx2T4X9J5wdQoEAtRigW2` does have `role=customer`. The physical-test customer `kIsunCs3onQvDEfx810XDNFRL9w2` also has `role=customer`.

### Client corrections prepared, not rebuilt

- Inbox now surfaces query errors instead of an empty list
- Inbox also reads visible competitions (`customer_visible` / `driver_visible`) so the existing New Year competitions can appear with detail/rules/prizes, without writing production data or sending notifications

These changes are local only. They are not in a new mobile build.

## 4. Driver notification bell — FAIL, verified in source

`DriverHomeScreen` wired the header bell to ride requests:

```dart
onNotifications: () => setState(() => _requestsFocus++),
```

`DriverV115Dashboard` treats `requestsFocus` as a switch to tab 1 (`الطلبات` / ride requests). That matches the reported bug.

Local correction: the bell now opens `AnnouncementsScreen(audience: 'drivers')`. Ride-request tab, sounds, and dispatch were not changed. Push-tap routing was not retested on a device.

## 5. Staging end-to-end — FAIL / incomplete

| Check | Result |
|------|--------|
| Staging admin data for ads/announcements/competitions | Empty |
| Authenticated customer inbox query | **403** (missing `role`) |
| Authenticated customer ads query | 200, 0 ads |
| Authenticated driver inbox query | 200, 0 docs |
| Admin dashboard create/pause/expiry | Not run |
| Push delivery and tap navigation | Not run |
| Screenshots of a working inbox/ad on device | Not available |

## 6. Full regression — not executed

| Area | Status |
|------|--------|
| iOS 20 cold launches, offline/recovery | **FAIL / not run** — crash cause unverified |
| 2-hour background GPS/heartbeat | **Not run** |
| Locked-screen ride notifications | **Not run** |
| Booking / fares / wallets / rewards | **Not run** |
| 60-minute GPS rule | Unchanged in source |
| Fast startup / greeting | Not retested on device |

## PASS / FAIL summary

| Item | Result |
|------|--------|
| iOS crash root cause from symbolicated 227 log | **PASS** — already-started Firestore settings abort. Release still blocked pending physical regression |
| Production ad document, dates, image, rules | **PASS** |
| Ad visible for the capped test customer today | **FAIL** — daily count 5/5 |
| Ad impressions recorded for other customers today | **PASS** |
| Production announcements present | **FAIL** — collection empty |
| New Year competition documents present | **PASS** |
| Inbox hides permission errors | **FAIL** on 227; local fix prepared |
| Driver bell opens inbox | **FAIL** on 227; local fix prepared |
| Staging E2E | **FAIL** |
| Release approval | **FAIL** |

## Still requires physical-device / console access

1. Internal Build 228 only after the local crash, inbox, and bell fixes are accepted for a device build  
2. 20 cold launches on the crash device, including offline and recovery  
3. Confirm whether the missing-ad report was the capped customer `+9647731030415`  
4. Staging role repair and admin-dashboard E2E, without mass notifications  
5. Approval before any production announcement backfill  
6. No publication until physical-device regression passes  
