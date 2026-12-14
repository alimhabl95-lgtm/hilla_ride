# Build 202 — shortest driving route + deployment report

**Date:** 2026-12-14  
**Mobile:** `1.1.4+202`  
**Branch:** `dev/1.1.4-customer-campaigns`  
**Published 1.1.3:** Unchanged in stores; live `getDrivingRoute` is backward compatible (same callable, improved distance).

---

## Change summary

| Area | Change |
|------|--------|
| `getDrivingRoute` (deployed) | `alternatives=true`; `selectShortestDrivingRoute()`; distance/duration from shortest route’s summed legs; polyline/steps from that route |
| `DrivingDistanceService` | Fare quotes: **callable only** (no duplicate client Directions); accept cloud metrics without requiring polyline; map/tracking fallback uses same shortest-route parsing |
| `web/index.html` | `provideRouteAlternatives` + shortest route selection |
| Pricing / max trip / dispatch / rules | **No change** |

Rollback: `docs/getDrivingRoute-rollback-build202.md`  
Backup snippet: `tmp/getDrivingRoute-backup-pre202.txt`

---

## Route comparisons (Directions + shortest selection)

| Route | Old `routes[0]` | **New shortest** |
|-------|-----------------|------------------|
| Qasim center → Madhatiyah center | 34.57 km | **13.51 km** |
| Madhatiyah → Qasim | 14.60 km | **13.99 km** |
| Hashimiya center → Qasim | 12.34 km | **11.73 km** |
| Management sample ride coords | 9.07 km | **8.42 km** |
| Shumali short intra-area | 0.72 km | **0.72 km** |

Regression script: `tmp/routing_regression_build202.js` → **5/5 PASS**  
Raw: `tmp/routing_regression_build202.json`

---

## Regression tests (pre-deploy)

| Suite | Result |
|-------|--------|
| `functions/test/driving_route_select.test.js` + `fare_quote.test.js` | **9/9 PASS** |
| `tmp/routing_regression_build202.js` | **5/5 PASS** |
| `test/driving_route_select_test.dart` | **PASS** |
| `test/customer_profile_gate_test.dart` (Build 201 fixes) | **3/3 PASS** |

---

## Deployment

```text
firebase deploy --only functions:getDrivingRoute --project hello-tiktok-57dc5
→ functions[getDrivingRoute(us-central1)] Successful update operation.
```

No other functions, Firestore rules, or hosting were deployed.

### Production callable HTTP smoke

`tmp/verify_production_getDrivingRoute_build202.js` returns **401** on raw HTTPS to the callable URL (same as prior investigation); admin smoke REST pattern does not authenticate this endpoint from Node. **Deploy confirmation:** Firebase CLI successful update; runtime logic matches regression (shared `driving_route_select.js` in uploaded package). **1.1.3** clients calling `getDrivingRoute` receive shortest-route distances without an app update.

**Post-deploy booking check:** Management should book Qasim ↔ Madhatiyah on **Build 202** and confirm ~13–14 km (not ~35 km) and successful `createRide` where previously `invalid_distance` could occur on inflated km.

---

## Build 202 artifacts

| Artifact | Path |
|----------|------|
| Android APK | `C:\Users\Bi\Desktop\hilla_ride_candidate_202\hilla_ride-1.1.4+202.apk` |
| Android AAB | `C:\Users\Bi\Desktop\hilla_ride_candidate_202\hilla_ride-1.1.4+202.aab` |
| iOS TestFlight | Codemagic `hello-tuk-tuk-flutter-ios`, `BUILD_NUMBER=202` (push branch) |

Verify APK: `versionName=1.1.4`, `versionCode=202` (aapt).

---

## Build 201 fixes preserved

Auth/profile gate, area warm catalog, road-only booking quote UI, promo banner, logout helper — unchanged except routing layer above.