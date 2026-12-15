# Pre-release audit — Hello TukTuk (1.1.3 live / 1.1.4 Build 203)

**Date:** 2026-12-15  
**Scope:** Production admin dashboard, published **1.1.3**, candidate **1.1.4+203**  
**Constraints honored:** No promotions activation, no pricing changes, no production rules deploy, no functions deploy, published 1.1.3 untouched. Source-only fixes applied where noted.

---

## Release readiness (summary)

| Surface | Readiness | Blocker |
| --- | --- | --- |
| Published **1.1.3** | Keep live | Must not change without approval |
| **Build 203** Android APK | Internal test OK | Server gate still old on prod |
| **Build 203** iOS | Codemagic archive for testing | Confirm TF internal only |
| Admin (source fixes) | Needs **admin hosting** publish for UI | Campaigns need **rules deploy** (additive, approved) |
| Live Cloud Functions | **getDrivingRoute** shortest live (202) | **createRide** distance gate / fare-guard / leaderboard month key **not** deployed |

**Verdict:** Not ready for store 1.1.4 until (1) approved functions deploy for booking gate + leaderboard month key, (2) admin hosting for nav/UX fixes, (3) optional additive campaign rules deploy, (4) device QA matrix below passes. **No new features.**

---

## Prioritized issues

### P0 — Must resolve before broader 1.1.4 release

| ID | Issue | Root cause | Proposed / applied fix | Test result | Needs prod? |
| --- | --- | --- | --- | --- | --- |
| P0-1 | Valid winding trips fail `createRide` (`invalid_distance`) | Live CF still on old `quoteDistanceKm` ratio | Source already relaxed in Build 203; **deploy** `fare_quote` + `rides` + `service_area_gate` when approved | Isolated harness **23/23** locally; prod bookings still use old gate | **Functions deploy** |
| P0-2 | Fare quote GPS / outside-area confusion | Old fare-guard required customer GPS | Source: GPS optional for O/D area check; client maps `outside_area` | Unit tests pass; prod unchanged until deploy | **Functions + client 203** |
| P0-3 | Campaigns admin `permission-denied` | Rules for campaign collections may be undeployed; also needs pricing/overview/appSettings | **Do not weaken rules.** Deploy existing additive rules when approved. Client Arabic error clarifies access. Source: clearer message on `AdminCampaignsPage` | Explained in UI; live deny until rules publish | **Rules deploy (additive)** |
| P0-4 | Monthly leaderboard empty / wrong | UI not in nav; server set `monthlyRideCount` without `monthlyMonthKey`; client double-increment | **Source:** nav + panel wired; `monthlyMonthKey` in `dashboardCounterPatch`; removed client double-count | Code review; needs CF deploy for data; admin hosting for UI | **Functions + admin host** |
| P0-5 | Assistant create denied for non-managers with confusing UX | CF `createAssistant` managers-only; UI offered create to anyone with `manageAssistants` | **Source:** manager-only create form + Arabic instructions; permission allow-list synced in CF source for next deploy | UI gated; CF create still managers-only until intentional policy change + deploy | Admin host (UI); CF optional |

### P1 — High impact (dispatch / notifications / admin UX)

| ID | Issue | Root cause | Fix | Test | Prod? |
| --- | --- | --- | --- | --- | --- |
| P1-1 | Driver offer via Firestore had **no sound/vibration** when FCM missed | `_notifyDriverRideIfNew` set dialog only | **Source:** always `_presentBackgroundDriverOffer` (local channel sound+vibrate) | Code path fixed in 203 tree; device QA required | **Client 203** |
| P1-2 | Unanswered rides unclear | No single metric | Ops: compare `offeredDriverIds` / `notifiedDriverIds` / FCM logs / 4‑min `no_driver_available` | Playbook documented | Optional logging CF |
| P1-3 | System Management “not opening” | Hub orphaned; settings labeled “Permissions” | **Source:** sidebar **إدارة النظام**; toolbar System + More menu wired | Manual admin UI after host | Admin host |
| P1-4 | Store 1.1.3 auth/profile / interim quote issues | Pre–Build 201 defects | Fixed in 1.1.4 clients | Covered by Build 201/203 reports | **Store 1.1.4** |
| P1-5 | Wallet-blocked drivers still see offers | Server rejects accept; UI shows offer | Surface wallet on offer (future, no feature expand now) | Known gap | Client later |

### P2 — Cost / maps / promotions UX

| ID | Issue | Root cause | Fix | Test | Prod? |
| --- | --- | --- | --- | --- | --- |
| P2-1 | Extra Directions on driver offer dialog | Re-fetches route | Pass ride `distanceKm` (later) | Noted | Client |
| P2-2 | Heavy driver Firestore listeners | Multiple overlapping watches | Consolidate later | Noted | Client |
| P2-3 | ~9 km straight vs ~30 km Google | Long loop ranked first; >20 km true shortest correctly blocked | Keep shortest + 20 km cap; proposal doc | Probe + proposal | None for policy |
| P2-4 | Rewards page sparse Arabic guidance | Thin copy | **Source:** step-by-step AR/EN instructions | Visual | Admin host |
| P2-5 | Assistant permission keys stripped | CF allow-list incomplete | **Source:** synced allow-list (excl. manageAssistants) | Needs CF deploy | Functions |
| P2-6 | Walking test mode | Dart-define only | Off by default in 203 | Unit test | None |

### P3 — Hygiene

| ID | Issue | Notes |
| --- | --- | --- |
| P3-1 | Orphaned `AdminOffersWorkspace` / hub | Prefer current MainNav; don’t reactivate dead hub without design |
| P3-2 | Month key timezone drift (client vs Baghdad) | Align after leaderboard deploy |
| P3-3 | `fullScreenIntent` false on Android | OEM locked-screen variability |

---

## Maps, fare, areas, API cost

| Check | Status |
| --- | --- |
| Shortest driving (Build 202 callable) | **Live** on production |
| Build 203 client quote UI (road-only, distance vs outside-area copy) | In APK 203 |
| 20 km fare max | Preserved |
| Service-area polygons | Client catalog + server gate; fare O/D check in source |
| Extra API cost | One `getDrivingRoute` per quote when healthy; walking off; Places via CF |
| Duplicate Directions | Offer dialog / track-driver still extra (P2) |

---

## Customer / driver flows (audit)

| Flow | 1.1.3 | 203 | Note |
| --- | --- | --- | --- |
| Registration / login | Age gate issues | Name-only customers | Ship 1.1.4 |
| Booking | May hit old gate | Better errors; still needs CF for winding roads | P0-1 |
| Cancel / dispatch | Live CF | Same | |
| Wallets / rewards | Live | Campaigns gated by build + master switch **off** | Do not activate |
| Driver notifications | FCM + local | Firestore fallback now rings | Device matrix |

### Notification QA matrix (test accounts — do not use prod promotions)

| State | Expect |
| --- | --- |
| Foreground | Dialog + local channel sound/vibrate |
| Background | Tray notification sound |
| Locked | High-priority public notification (OEM-dependent) |
| No FCM token | Ride may lack `notifiedDriverIds` → treat as delivery failure |
| Driver inactive | Offer shown / notified but no accept until 4‑min expiry |

---

## Safety / data preservation

- No production rules or functions deploy executed in this audit.  
- No pricing / promotion activation.  
- Customer balances, rewards, active rides: not migrated or wiped.  
- Isolated booking harness: `powershell -File scripts/isolated_booking_env.ps1` (demo project only).  
- Android candidate: `Desktop\hilla_ride_candidate_203\` (`1.1.4+203`).

---

## Source fixes applied this pass (not deployed)

1. Admin nav: monthly leaderboard + System management label + toolbar System/More.  
2. Assistants: manager-only create UI + Arabic instructions.  
3. Campaigns: permission-denied Arabic explanation (no rule weaken).  
4. Rewards: clearer AR/EN operating instructions.  
5. Leaderboard data: `monthlyMonthKey` on server patch (source); remove client double-count.  
6. CF assistant allow-list sync (source).  
7. Driver Firestore offer path: local sound/vibration.

---

## Recommended approval sequence

1. Device QA Build 203 (Android + iOS internal) — booking, notifications, admin on staging host if available.  
2. Approve **functions** deploy: fare gate + fare-guard + `monthlyMonthKey` (no pricing).  
3. Approve **admin hosting** for dashboard UX.  
4. Approve **additive** campaign Firestore rules only if campaigns go live later (still keep master switch off until separate approval).  
5. Store 1.1.4 only after P0 clear — **1.1.3 remains** until then.
