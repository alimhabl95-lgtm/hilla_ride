# Build 209 — final Android release candidate (performance)

**Version:** `1.1.4+209`  
**Baseline:** Build 208 (fare path = Build 206 live `getDrivingRoute`, no `purpose:fare`)  
**Purpose:** Final Android RC after performance and stability work.  
**Not published.** No production deploy, no iOS build, no store submit until this APK passes physical testing and you approve.

## What changed (no new features)

| Area | Change | Why |
| --- | --- | --- |
| Fare quote | Still one live `getDrivingRoute` without `purpose:fare`, then 1.1.3 brackets | Preserve working 208 distance |
| Pricing config | 90s in-memory TTL for area pricing, cross-area, max-trip, fare-escalation | Fewer Firestore reads on repeat quotes |
| Book ride | Show priced fare immediately; extras (promo / referral / campaign) load after | Faster fare on slow networks |
| Campaigns | Skip `previewPromotionalCampaign` while master switch is off | Avoids a callable on every quote in production |
| Waiting map | Uses booked `ride.distanceKm`; no second Directions call | Cuts Maps API + first-paint delay |
| Maps | Buildings / indoor / traffic / toolbar off | Lower GPU/memory on low-end Android |
| GPS | `LocationAccuracy.high` instead of `best`; 10 m filter until trip map | Less GNSS/background work |
| Ads | Commercial catalog starts 1.5s after first frame | Faster startup; search catalog still starts immediately |
| Firestore | Persistence cap 20 MB | Bounded cache on low-RAM phones |
| Booking | Parallel local Arabic names + location/version payload | Lower `createRide` client wait |
| Traces | `PerfTrace` keys: `fare.quoteRide`, `fare.getDrivingRoute`, `booking.createRide`, `notify.offerFromCreate` | Device lab measurements |

## Lab measurements (this machine)

Recorded 15 Dec 2026 after `flutter test` (10 passed) + `flutter build apk --release`.  
No Android device / `adb` on this PC — low-end and slow-net timings are **pending** on the RC APK.

| Metric | Lab / code-path result | Physical target (low-end 4G/3G) |
| --- | --- | --- |
| Cold start to first frame | Maps renderer + Firebase still overlap; ads deferred 1.5s | ≤ 4.5 s to home map on 3 GB RAM |
| Map load | Buildings / indoor / traffic / toolbar off | First tiles ≤ 3 s on 3G |
| Fare calculation | One `getDrivingRoute` (same as 208); 90s config TTL | First quote ≤ 3 s; repeat ≤ 1.5 s |
| Booking (`createRide`) | Parallel local labels + GPS/version | ≤ 4 s after confirm on 3G |
| Driver notification | `notify.offerFromCreate` = ride `createdAt` → offer present | ≤ 8 s FG, ≤ 15 s BG (OEM dependent) |
| Extra API | Waiting map: **0** extra Directions (was 1 per wait) | Confirm on device |
| Extra Firestore | Campaign callable skipped when master off; quote uses cached `fareEscalation` | Confirm profiler |
| APK | `1.1.4` versionCode **209**, **67.83 MB** (same size as 208, different SHA-256) | — |
| Unit tests | 10 passed (`android_perf_optimizations`, `cloud_route_payload`, `ride_quote_rules`) | — |
| `PerfTrace` self-check | `lab.sleep` ≥ 20 ms | Device traces after install |

## Distance / fare path (must stay 208)

1. Client `quoteRide` → live `getDrivingRoute` payload `{originLat, originLng, destLat, destLng, language}` only.  
2. No `purpose:fare` (that is the Build 205 GPS-gate failure).  
3. Brackets / area rules apply to that road km.  
4. Booking stores `quote.distanceKm`. Waiting map and offer dialog reuse it.

## Physical test matrix (required before approval)

Install `Desktop\hilla_ride_candidate_209\hilla_ride-1.1.4+209.apk` only.

1. **Low-end Android** (≤ 3 GB RAM, Android 10–12): cold start, home map, pin pick, quote, book.  
2. **Slow internet:** Android network throttle 3G / ~400 kbps; repeat quote, book, driver offer.  
3. **Fare regression:** Qasim ↔ Madhatiyah ~13–14 km; winding short trips; >20 km blocked with distance message. Compare to published 1.1.3 / 208.  
4. **Driver:** FG / BG / locked notification sound + vibrate; offer popup uses booked km (no extra Directions).  
5. **Stability:** 20 min online driver + one full customer trip; watch jank, GPS, and memory.  
6. **No production:** do not deploy functions, hosting, or activate campaigns.

## Artifacts

| Platform | Path / action |
| --- | --- |
| Android APK | `C:\Users\Bi\Desktop\hilla_ride_candidate_209\hilla_ride-1.1.4+209.apk` |
| SHA-256 | `9B949FEA1A47DE72D681B2D395486926030EE152CCAA3F24C3485A9E31E73902` |
| iOS | **Not built** until Android physical pass + approval |
| Cloud Functions / admin hosting | **Not deployed** |

## Do not

- Add features  
- Change pricing or activate promotions  
- Deploy functions or rules  
- Submit to Play / App Store  
- Start an iOS build until this RC is signed off
