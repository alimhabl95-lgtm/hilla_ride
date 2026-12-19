# Readiness — legacy update notices + Places API (New) Browser-key removal

**Status:** Prepared for approval — **not executed**  
**Date:** 2026-12-14  
**Project:** `hello-tiktok-57dc5`

---

## 1. Scope and definitions

| Term | Meaning |
|------|---------|
| **Legacy (Places Browser-key risk)** | Client builds that still called Places API (New) `searchText` / `searchNearby` with the Firebase **Browser** key (`AIzaSyAsgktwg…`). In this repo that stopped at **1.1.3 (169)** when `PlacesGateway` (Cloud Functions + `GOOGLE_PLACES_SERVER_KEY`) became the live search path. |
| **Supported for Places removal** | Builds **≥ 169**, including **published Android 1.1.3+190** and **iOS 1.1.3+189**, plus internal **1.1.4** candidates (200–202). |
| **Do not treat as legacy for this Places change** | Published **189 / 190** — they already use the server Places proxy. |

**Store links (correct defaults already in policy / tests):**

| Platform | URL |
|----------|-----|
| Android | `https://play.google.com/store/apps/details?id=com.hillaride.hilla_ride` |
| iOS | `https://apps.apple.com/app/id6786867377` (fallback also used: `…/iq/app/hello-tuk-tuk/id6786867377`) |

Admin can override via `config/app` → `androidStoreUrl` / `iosStoreUrl` (`AdminAppUpdatesPage`).

**Important:** Public stores currently list **1.1.3**, not 1.1.4. Update prompts and mandatory minima for this Places work must **not** require 1.1.4 store builds until 1.1.4 is published and `*StoreConfirmed` is set.

---

## 2. Targeted update notifications (48-hour grace) — proposed copy

### Mechanism (existing — no new feature required)

1. **In-app optional update** — `config/app` via Admin → App Updates (`decideAppUpdate` / `AppGate`).
2. **Optional FCM broadcast** — existing `sendBroadcast` (customers / drivers / both) with store deep links in the message body.
3. **After 48 hours** — switch the same platforms to **mandatory** (see §3). There is **no timed grace field** in Firestore; grace is an **operational window** (optional → mandatory).

### Phase A — Hours 0–48 (notify only; do not block)

| Field | Suggested value |
|-------|-----------------|
| `androidUpdateMode` / `iosUpdateMode` | `optional` |
| `androidStoreConfirmed` / `iosStoreConfirmed` | `true` **only after** verifying the store page for that platform |
| `androidLatestBuild` / `iosLatestBuild` | Current **store** build (e.g. **190** Android / **189** iOS) — or leave as-is if only broadcasting |
| `androidLatestVersion` / `iosLatestVersion` | `1.1.3` (until 1.1.4 is public) |
| Store URLs | Play / App Store links above |
| Optional message (AR) | يتوفر تحديث مهم لـ Hello Tuk-Tuk. يرجى تحديث التطبيق من المتجر خلال 48 ساعة لضمان استمرار البحث عن الأماكن بشكل طبيعي. |
| Optional message (EN) | An important Hello Tuk-Tuk update is available. Please update from the store within 48 hours so place search continues to work normally. |

**Broadcast (optional, same window):**

- Audience: customers + drivers (not managers-only).
- Title AR: `تحديث التطبيق مطلوب قريباً`
- Body AR: include Play / App Store URLs above.
- Title EN: `App update recommended`
- Body EN: same links + 48-hour ask.

Clients **below** `*LatestBuild` see an **optional** banner when `storeListsVersion == true` and confirmed. Builds already on latest stay quiet.

### Phase B — After 48 hours (block new bookings only if approved)

| Field | Suggested value for **Places Browser-key** cutover |
|-------|-----------------------------------------------------|
| Mode | `mandatory` per platform when that store is ready |
| `minAndroidBuild` / `minIosBuild` | **169** (first proxy build) — **not** 191/202 |
| Store confirmed | `true` only if store listing check passes |
| Mandatory AR | يجب تحديث Hello Tuk-Tuk من المتجر للمتابعة. الإصدارات القديمة لم تعد مدعومة. |
| Mandatory EN | Please update Hello Tuk-Tuk from the store to continue. Older versions are no longer supported. |

Published **189 / 190** remain **above** 169 → **not blocked**.

---

## 3. Can legacy builds be identified and blocked safely?

### Identification — **yes, by integer `appBuild` + platform**

| Signal | Source | Reliability |
|--------|--------|-------------|
| Client gate | `package_info` build number → `decideAppUpdate` | Reliable when config loads; iOS 189 can fail **open** if config unread (documented). Android 190 waits on first config read. |
| Server gate | `assertClientVersionAllowed` on `createRide` and `getDrivingRoute` when `purpose: fare` | Uses `appPlatform` + `appBuild` from the callable payload. |
| Telemetry | `users.{appBuild, appVersionName, appBuildSeenAt}` written from `AppGate` | Good for Admin “who is still old”; not required for the gate. |

**Unit coverage:** `test/published_update_policy_test.dart`, `functions/test/app_version_gate.test.js`.

### Blocking — **yes for new bookings; active rides protected**

| Action | Effect on legacy | Effect on supported / active trip |
|--------|------------------|-----------------------------------|
| Client `mandatory` + below min | Full-screen update; store button | Build ≥ min: none. **Active ride → `deferred`** (no blocking screen over trip). |
| Server `update_required` | New `createRide` / fare-route quote rejected | **Does not** run on `startRide`, arrive, cash, `cancelRide`, chat, wallet. |
| Platform independence | Android mandatory does not fail iOS (and vice versa) unless **both** rules would block and platform is omitted | Safe single-store rollout. |
| Store not listed (`storeListsVersion == false`) | Client stays quiet even if mode set | Prevents prompting for a release that is not on the store page. |
| Store confirmed false | Client and server **do not** enforce mandatory | Fail-safe until admin confirms. |

### Caveats (must accept before approval)

1. **Grace is procedural**, not a clock in `config/app`. Someone must flip optional → mandatory after 48h.
2. **Pre-169 clients** that never send `appBuild` / `appPlatform` are only blocked if **both** Android and iOS mandatory rules would apply — prefer always sending platform (current apps do).
3. Confirm live `createRide` bundle includes `assertClientVersionAllowed` (source has it; last isolated deploy in this thread was **only** `getDrivingRoute`). Smoke: set a test min temporarily in a non-prod project, or verify function source version in Console before relying on server block.
4. **Do not** set minimum to **191+** until **1.1.4 is publicly listed** and store-confirmed — that would incorrectly force-update all current store users.

---

## 4. Rollback plan — remove **only** Places API (New) from the Browser key

**Key:** Firebase Browser key `AIzaSyAsgktwgQMXi9i5majam_z3Yion1_0qqLY` (Google Cloud → APIs & Services → Credentials).

### Pre-change checklist

- [ ] Snapshot current API restrictions (screenshot / export).
- [ ] Confirm `GOOGLE_PLACES_SERVER_KEY` still has **Places API (New)** enabled (powers `placesAutocomplete` / `placesDetails` / `placesTextSearch`).
- [ ] Confirm Browser key **keeps**: Identity Toolkit, Maps JavaScript API, and any other APIs currently required (Geocoding / Directions if still attached — do **not** strip those in this change).
- [ ] Phase A notifications running ≥ 48h **or** accept risk for any remaining &lt;169 installs.
- [ ] Optional: query `users` where `appBuild < 169` to size residual legacy population.

### Execute (when approved — not now)

1. Edit Browser key → API restrictions → **disable / remove Places API (New) only**.
2. Save. Wait 1–5 minutes for propagation.
3. Run post-change tests (§5).

### Rollback (immediate)

1. Re-enable **Places API (New)** on the same Browser key (restore from snapshot).
2. Save; re-test place search on a known pre-proxy build if available.
3. **No app deploy**, **no Cloud Function deploy**, **no Firestore `config/app` change** required for this rollback.
4. If mandatory update was enabled for this cutover and must be paused: set `androidUpdateMode` / `iosUpdateMode` back to `off` or `optional`, and/or set `*StoreConfirmed` to `false`. Active rides are not rewritten.

### Expected impact after successful removal

| Surface | Expected |
|---------|----------|
| Published 189/190, 1.1.4 candidates | Place search via CF + server key — **OK** |
| Admin Flutter | Places via CF — **OK** |
| Admin / web Maps JS `PlacesService` | Uses legacy JS Places library — should remain OK **if** legacy Places / Maps JS stay enabled; confirm in tests |
| Dead client `GooglePlacesService` SearchText/Nearby | Would 403 if invoked — not on live path ≥169 |

---

## 5. Admin web compatibility + post-change test plan

### Compatibility (read-only conclusion)

- Admin **Flutter** place tools and customer search use **callables** + server key → **compatible** with removing Places API (New) from the Browser key.
- Admin **web** loads Maps JS with the Browser key (`web/index.html`, `libraries=places`). That path uses **legacy** `PlacesService` / AutocompleteService, not necessarily Places API (New) SearchText. **Keep Maps JavaScript API** on the Browser key. Re-test map + any JS place helper after the restriction change.

### Post-change tests (run after Browser-key edit; no other deploys)

| # | Area | Steps | Pass |
|---|------|-------|------|
| 1 | **Admin login** | Open admin hosting URL → manager login | Session OK |
| 2 | **Admin maps** | Live map / service-area map tiles load | Map OK |
| 3 | **Admin places** | Places management list / import UI opens (Firestore) | OK |
| 4 | **Customer registration** | New customer on **190 or 202** — phone/password path | Completes |
| 5 | **Customer login** | Existing customer | OK |
| 6 | **Place search** | Autocomplete + select place in Hashimiya / Qasim | Results via proxy |
| 7 | **Booking** | Quote + createRide short local trip | Distance/fare OK |
| 8 | **Driver** | Online → receive offer → accept → navigate | OK |
| 9 | **Identity** | Confirm Auth still works (Browser key Identity Toolkit untouched) | OK |
| 10 | **Metrics** | Cloud Console: Browser key Places API (New) SearchText/Nearby → drop; server key still serves Places | Trend OK |

Optional: install a **pre-169** APK if available — place SearchText on Browser key should fail; proves cutover.

---

## 6. Approval checklist (nothing executed)

| Item | Ready? |
|------|--------|
| Store URLs documented | Yes |
| 48h grace procedure (optional → mandatory) | Yes — operational |
| Legacy ID for Places cutover (`appBuild < 169`) | Yes |
| Safe block without harming 189/190 or active rides | Yes, with caveats in §3 |
| Browser-key Places API (New)–only rollback | Yes |
| Admin web expectation + test matrix | Yes |
| Config / GCP / deploy / store submission | **Not done — awaiting approval** |

### Recommended approval sequence

1. Approve **Phase A** optional notices + broadcast (config/`sendBroadcast` only).  
2. After 48h, approve **Phase B** mandatory `minBuild = 169` (per platform, store-confirmed).  
3. Approve **GCP**: remove Places API (New) from Browser key only.  
4. Run §5 tests; keep rollback §4 ready.

**Do not** enable mandatory 1.1.4 minima or public store submission as part of this Places key change unless separately approved.