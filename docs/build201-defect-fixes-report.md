# Build 201 — management defect fixes report

**Version:** `1.1.4+201` (Android `versionCode` 201)  
**Branch:** `dev/1.1.4-customer-campaigns`  
**Backend deploy:** None (client-only fixes; `getDrivingRoute` already live)  
**Published 1.1.3:** Unchanged  

---

## 1. Logout / auth loop (CRITICAL)

### Root cause
- **Profile gate** required `age > 0` for all roles (`AppUser.isProfileComplete`). Customers with name but `age: 0` (or empty name from early `users/{uid}` backfill) were sent to `CustomerProfileScreen` (name + age + gender).
- **Stale profile stream** after sign-out: `_profileFor(null)` used a `null` stream, so `StreamBuilder` could keep the previous account’s profile and alternate between signed-out shell and incomplete profile → flicker.
- **Incomplete signup merge:** `_createUserProfileAfterSignup` returned early when a backfill doc existed without patching empty `name`/`phone`.
- **Logout** did not always clear saved role mode or pop to root.

### Fix
- Customers: profile complete when **name** is non-empty only; age/gender not required for gate.
- `CustomerProfileScreen`: name-only recovery + logout action.
- `logoutFromApp()`: sign out, `clearMode()`, `popUntil` root (customer/driver/missing-profile).
- Profile stream emits explicit `null` when `uid == null`.
- Signup patches existing backfill docs; customer signup writes `age: 0`.

### Automated tests
| Test | Result |
|------|--------|
| `test/customer_profile_gate_test.dart` | **3/3 PASS** |
| `test/system_navigation_padding_test.dart` | **4/4 PASS** |

### Device re-test required
Logout, login, account switch, cold start (management checklist).

---

## 2. Area after registration

### Root cause
Governorate/district/subdistrict UI depended on `ServiceAreaCatalog.hasSynced`. Until all four Firestore snapshot listeners fired, `activeSubsForDistrict` was empty and province labels were blank.

### Fix
- `ServiceAreaService.warmCatalogFromServer()` — parallel `.get()` on area collections.
- Called on **customer entry** and after **express registration**.
- Booking home: **Babil seed fallback** for subdistrict list and **Babil province label** until live catalog is ready.

### Device re-test required
Fresh registration → home should show governorate/district/subdistrict without restart.

---

## 3. Route distance (CRITICAL)

### Root cause
`BookRideScreen` showed `quickQuote()` immediately, which uses **straight-line × 1.3** (`estimateRouteSync`), while users expect **road distance**. Example: ~9 km road can present as ~22 km when the inflated estimate is shown before/async route fails.

### Fix
- Removed interim `quickQuote` from booking UI (loading state until real quote).
- `quoteRide()` passes **fareGuard** (`districtId` / `subDistrictId`) into `getDrivingRoute` (same path as backend fare routing).
- If only an **estimated** distance is available, booking shows **retry error** instead of a wrong km/fare (no straight-line substitute for display).

### Road distance verification (production Directions, same coords as live rides)

Verified **2026-12-14** with Google Directions (`mode=driving`, `region=iq`) — same source as deployed `getDrivingRoute`.

| Sample | Pickup | Destination | Stored ride km | Old UI estimate (straight×1.3) | **Road km** |
|--------|--------|-------------|----------------|----------------------------------|-------------|
| Ride `hXyVB1iZPt6kjmbcxddT` | 32.4198, 44.6790 | 32.4570, 44.6769 | 9.065 | 5.38 | **9.07** |
| Ride `zuBoX0x6fWnPAhFqfWx9` | 32.4066, 44.6789 | 32.4500, 44.6801 | 9.687 | 6.27 | **9.69** |

Build **201** booking UI waits for `quoteRide()` road metrics (`isEstimatedDistance: false`) and rejects fare display on estimate-only fallback, so the customer sees **~9 km road**, not an interim straight-line guess.

Raw output: `tmp/build201_road_distance_verification.json` (local, not committed).

### Device re-test required
Same pins as management case; confirm in-app km matches Google Maps driving distance and fare.

---

## 4. Slow response

### Mitigations (client)
- Fewer redundant rebuild triggers (no fake quote state).
- Area warm fetch reduces wait for dropdowns.
- Single profile stream cleanup on logout reduces auth/profile churn.

### Device re-test required
Subjective timing on registration, map open, and quote (management).

---

## 5. Empty promotions banner

### Root cause
`CustomerDashboardAdsBar` injected a **placeholder slide** from `homeBanners` theme when no promotions existed.

### Fix
- Removed placeholder slide; widget returns **`SizedBox.shrink()`** when there are no slides and no loyalty free ride.

### Campaigns
Not enabled; no backend campaign changes.

---

## Deliverables

| Platform | Artifact |
|----------|-----------|
| Android APK | `C:\Users\Bi\Desktop\hilla_ride_candidate_201\hilla_ride-1.1.4+201.apk` |
| Android AAB | `C:\Users\Bi\Desktop\hilla_ride_candidate_201\hilla_ride-1.1.4+201.aab` |
| iOS TestFlight | Push `dev/1.1.4-customer-campaigns` — Codemagic `BUILD_NUMBER: 201` |

**Build 200** preserved at `C:\Users\Bi\Desktop\hilla_ride_candidate_200\`.

---

## Administration / production

No admin or Cloud Function changes in this build. Published **1.1.3** and live admin controls remain as deployed in closeout.

---

## Suggested management re-test (Build 201)

1. Fresh install → customer register (name + phone only) → areas visible.  
2. Logout → role chooser / login (no profile loop).  
3. Book ~9 km route → road distance and fare.  
4. Home with no promos → no empty banner box.  
5. Repeat on **iOS** TestFlight 201 when Codemagic completes.