# Pre-release verification — Build 204 (before any production deploy)

**Branch:** `dev/1.1.4-customer-campaigns`  
**Candidate:** `1.1.4+204`  
**Date:** 2026-12-15  
**Constraints:** No production deploy, no promotion activation, no pricing changes, no new features without approval. Published **1.1.3** and live callables stay as-is until separately approved.

---

## 1. Test results

### 1.1 Automated (this machine)

| Suite | Result |
| --- | --- |
| `test/admin_prerelease_nav_test.dart` | **PASS** (System management, leaderboard, assistant vs campaigns permissions) |
| `test/walking_route_test_mode_test.dart` | **PASS** (walking off by default) |
| `functions/test/build203_booking_isolation.test.js` | **PASS** (area, fare guard, shortest route, winding roads, 20 km) |
| `functions/test/fare_quote.test.js` | **PASS** |
| `functions/test/service_area_gate.test.js` | **PASS** |
| `functions/test/unanswered_rides_ops.test.js` | **PASS** (notification failure vs inactivity vs reject) |
| `scripts/isolated_booking_env.ps1` suite | **PASS** (prior run 23/23; same modules) |

### 1.2 Assistant accounts (create / login / permissions)

| Step | Result | Evidence |
| --- | --- | --- |
| Manager-only create UI | **PASS (code)** | `AdminAssistantsPanel` gated on `isOwnerManager` |
| Arabic instructions | **PASS (code)** | Create/login/approval copy present |
| CF `createAssistant` still managers-only | **PASS (policy)** | Live CF unchanged; source allow-list synced for next deploy |
| Assistant cannot open campaigns without pricing | **PASS (unit)** | `admin_prerelease_nav_test` |
| Live E2E create on production admin | **NOT RUN** | Would write prod Auth/users — deferred to staging host / approved window |

**Staging procedure (when admin hosting includes Build 204 UI):**  
1) Manager: إدارة النظام → الصلاحيات → create assistant (email/password + permissions).  
2) Sign out → assistant email login → pending until approve.  
3) Manager approve → assistant sees only granted nav items.  
4) Confirm assistant cannot create another assistant.

### 1.3 Admin: promotions, discounts, rewards, leaderboard, System Management

| Area | Result | Notes |
| --- | --- | --- |
| Rewards page instructions (AR/EN) | **PASS (code)** | Step list on `AdminSimpleRewardsPage` |
| Referral nav | **PASS (nav)** | `AdminMainNav.referralRewards` |
| Campaigns permission-denied copy | **PASS (code)** | Explains pricing/overview/appSettings + rules publish; **does not weaken rules** |
| Campaigns live read/write on prod | **BLOCKED until additive rules deploy** | Master switch stays **off** |
| Monthly leaderboard in sidebar | **PASS (code + unit)** | `AdminMainNav.monthlyLeaderboard` → `AdminLeaderboardPanel` |
| Leaderboard data freshness | **Needs CF deploy** | Source sets `monthlyMonthKey`; client double-count removed |
| System Management opens | **PASS (code + unit)** | Title `إدارة النظام`; toolbar gear + More menu |

### 1.4 Driver notifications (sound / vibration)

| State | Expected | Verification |
| --- | --- | --- |
| Foreground | Local channel + dialog | Code: Firestore fallback calls `_presentBackgroundDriverOffer` |
| Background | Tray sound/vibrate | Android data-only → local `v19` channel; iOS APNs |
| Locked | High-priority public notification | Channel config; OEM-dependent |
| Physical device matrix | **PENDING on Build 204 APK/IPA** | Use test driver account; do not activate promos |

### 1.5 Unanswered rides

| Classification | How |
| --- | --- |
| Notification failure | `offeredDriverIds` minus `notifiedDriverIds` non-empty |
| Driver rejected | `rejectedDriverIds` set |
| Inactivity / timeout | Notified, then `cancelReason: no_driver_available` |
| Ops helper | `functions/test/unanswered_rides_ops.test.js` (**PASS**) |

### 1.6 Directions cost

| Change | Result |
| --- | --- |
| Driver offer dialog | **No Directions call** — uses `ride.distanceKm` |
| Booking quote | Still **one** `getDrivingRoute` (unchanged) |
| Active navigation map | Still may route (needed for guidance) |

### 1.7 Booking fixes

| Check | Result |
| --- | --- |
| Shortest route selection | Live since Build 202 |
| Winding-road `quoteDistanceKm` | Source ready; **not on production createRide** |
| Fare-guard without GPS | Source ready; **not on production** |
| Distance vs outside-area UI | In client 204 |
| Isolated harness | **PASS** |

---

## 2. Exact deployment scope (when approved — not executed now)

### Allowed later (explicit approval required)

| # | Target | Artifacts |
| --- | --- | --- |
| A | Cloud Functions (narrow) | `fare_quote.js`, `rides.js` (`createRide` path + `monthlyMonthKey`), `service_area_gate.js` (`assertFareRouteAllowed`), optionally `index.js` assistant allow-list only — **not** pricing / campaigns enable |
| B | Admin hosting | Flutter web admin build with Build 204 UI |
| C | Store / TestFlight | Android `1.1.4+204` / iOS 204 — only after QA |
| D | Firestore rules (optional later) | **Additive** promotional campaign paths only; master switch remains off |

### Explicitly out of scope without separate approval

- Promotion / campaign **activation** (`config/promotionalCampaigns.enabled`)  
- Pricing bracket or max-trip changes  
- Broad functions deploy (`firebase deploy --only functions`)  
- Weakening existing security rules  
- Touching published **1.1.3** store listing  

### Not deploying now

This verification run performed **zero** production deploys.

---

## 3. Published 1.1.3 compatibility

| Topic | Compatibility |
| --- | --- |
| Live `getDrivingRoute` shortest | Benefits 1.1.3 already |
| New `createRide` gate (when deployed) | Compatible — accepts valid winding km; still rejects &gt;20 km and fraud ratios |
| Fare-guard without GPS on quote | Compatible — stricter only when GPS fields are sent |
| `monthlyMonthKey` write | Additive field; old clients ignore |
| New client 204 | Optional upgrade; 1.1.3 remains installable |
| Assistant allow-list expansion (CF) | Only affects newly created assistants |
| Offer dialog no Directions | Client-only; 1.1.3 unchanged |

**Risk if CF gate deployed while 1.1.3 still on store:** Low — improves booking success for same road distances 1.1.3 already displays via Build 202 routes.

---

## 4. Backups (before any approved deploy)

1. **Functions:** export current production source snapshot  
   - Keep `tmp/getDrivingRoute-backup-pre202.txt` pattern; before deploy:  
   - `firebase functions:log` note + download current deployed code via CI artifact / previous git tag `256757b` (Build 202) and pre-204 commit.  
2. **Git tags (recommended when approving):**  
   - `backup/pre-204-functions` at current production-tracking commit  
   - `release/1.1.4-204-candidate` at this candidate  
3. **Firestore:** native Firebase PITR / daily export if enabled on `hello-tiktok-57dc5` (ops confirm).  
4. **Admin hosting:** keep previous hosting release in Firebase Hosting history (one-click rollback).  
5. **APK/AAB:** retain `Desktop\hilla_ride_candidate_203` and `...\204`.

---

## 5. Rollback plans

| If this fails | Rollback |
| --- | --- |
| Functions fare/gate | Redeploy previous functions package from git tag / Build 202 commit for those files only |
| Leaderboard month key | Harmless additive; stop writing by redeploying prior `rides.js` patch |
| Admin hosting | Firebase Hosting → rollback to previous version |
| Store 1.1.4 | Halt rollout; 1.1.3 remains listed; staged rollout 0% |
| Client notification change | Ship prior build; or disable via next patch |
| Campaigns rules (if ever deployed) | Restore previous `firestore.rules` revision; keep master switch off |

---

## 6. Candidates

| Artifact | Location / action |
| --- | --- |
| Android APK/AAB | `Desktop\hilla_ride_candidate_204\` (`1.1.4+204`) |
| iOS | Codemagic `BUILD_NUMBER=204`, `submit_to_testflight: false` — push branch to build |
| Isolated server | `powershell -File scripts/isolated_booking_env.ps1` |

---

## 7. Remaining verification (Build 204 follow-up)

### 7.1 Assistant login / create (completed without prod writes)

| Check | Result |
| --- | --- |
| `createAssistant` managers-only in source | **PASS** (`assistant_campaign_permissions.test.js`) |
| Assistant allow-list includes notifications/appSettings/reports; excludes manageAssistants | **PASS** |
| Manager-only create UI + Arabic login instructions | **PASS** (code) |
| Live create/login on production Auth | **NOT EXECUTED** (would mutate prod users) — use test manager on staging host after admin hosting publish |

### 7.2 Campaign permissions

| Check | Result |
| --- | --- |
| Repo rules: write = pricing \|\| appSettings \|\| overview | **PASS** (source rules) |
| Rewards/promoCodes alone cannot write campaigns | **PASS** |
| Client Arabic deny copy; no rule weakening | **PASS** |
| Production rules published? | **UNKNOWN / likely gap** — live deny until additive rules deploy approved; master switch stays **off** |

### 7.3 iOS Build 204 confirmation

| Check | Result |
| --- | --- |
| `codemagic.yaml` BUILD_NUMBER | **204**, `submit_to_testflight: false` |
| Push to `dev/1.1.4-customer-campaigns` | **Done** (`813189b`) |
| GitHub check-runs for Codemagic | **None posted** (`total_count: 0`) |
| Codemagic UI confirmation | **PENDING** — sign in at codemagic.io and confirm workflow **Hello Tuk-Tuk Flutter iOS** for commit `813189b` / build 204 |

### 7.4 Physical driver notification tests

| Check | Result |
| --- | --- |
| No phone/emulator attached to this machine | **BLOCKED** (`flutter devices` = Windows + Edge only) |
| Code: channel sound+vibrate; Firestore fallback posts local notification | **PASS** (static review) |
| Device matrix FG / BG / locked | **PENDING** — install `Desktop\hilla_ride_candidate_204\hilla_ride-1.1.4+204.apk` on a test driver |

**Device script (test accounts only):**  
1) Driver online with notifications + battery unrestricted.  
2) Customer creates ride in same area.  
3) Foreground: expect dialog + sound/vibrate.  
4) Background app: expect tray alert with sound.  
5) Locked screen: expect heads-up/public notification (OEM-dependent).  
6) Ops: ride doc has driver in `notifiedDriverIds`; if missing → notification failure, not inactivity.

### 7.5 Divided-road / missing U-turn investigation

See `docs/proposal-divided-road-uturn-routing.md` (investigation only).  
Probe highlight: Route 8 short cross **0.26 km** straight → **1.86 km** drive (~7×) with no shorter alternative; blind waypoints can worsen Qasim→Madhatiyah. Prefer keep one-call shortest; optional curated median openings later (≤1 extra call, approved only).

---

## 8. Go / no-go

| Gate | Status |
| --- | --- |
| Automated booking/admin/notification classification | **GO** |
| Assistant/campaign permission logic (source) | **GO** |
| Directions cost reduction (offer dialog) | **GO** |
| Codemagic iOS 204 artifact confirmed in UI | **NO-GO until Codemagic login confirm** |
| Physical notification matrix on 204 | **NO-GO until device QA** |
| Production functions deploy | **NO-GO until approval** |
| Promotion activation | **NO-GO** |
| Store replace 1.1.3 | **NO-GO until CF + device QA + approval** |
| U-turn routing change | **NO-GO** (investigation only) |
