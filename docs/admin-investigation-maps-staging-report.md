# Admin investigation maps — staging report

**Date:** 2026-12-18  
**Scope:** Admin dashboard (Flutter web `lib/main_admin.dart`) only. No mobile app rebuilds. No production deploy.

## Summary

Two admin areas were improved using **existing Firestore data only**:

1. **Failed bookings** — rows open a detail screen with customer profile, full failure text, device/build when present, and an OpenStreetMap (`AdminTripInvestigationMap`) with service-area boundaries.
2. **Ride history → trip detail** — replaced broken **Google Maps** widget (admin web) with the same OSM map; shows pickup/destination, optional stored route polyline, timestamps, cancellation fields, and driver offer/notification counts from `rides` documents.

## Data reality (important)

| Field | On `bookingFailures` today | UI behaviour |
|--------|----------------------------|--------------|
| `pickupLat/Lng`, `destinationLat/Lng`, labels | **Usually not logged** | Map shows **service-area boundary** from `districtId` / `subDistrictId` + clear “no coordinates” message |
| `appBuild`, `appPlatform` | **Usually null** (client logger does not send them) | Shown as “Not recorded” when missing |
| `errorCode`, `category`, `functionName`, `source` | Server-side failures only | Shown in detail when present |

| Field | On `rides` | UI behaviour |
|--------|------------|--------------|
| Pickup/destination lat/lng | Present on successful bookings | Pins + straight line if no route |
| `encodedPolyline` / `routePoints` | **Not written by current `createRide`** | Route drawn **only if field exists** on doc |
| `offeredDriverIds`, `notifiedDriverIds` | Maintained by dispatch | Counts shown on detail |

**Nothing is invented:** no live routing API, no geocoding guesses, no synthetic GPS trails.

## Backend changes (not deployed — approval required)

To enrich **future** failed-booking maps without changing booking logic outcomes, optional **logging-only** additions:

1. **Client** `RideService._logBookingFailure` — add optional fields already known at failure time: `pickupLat`, `pickupLng`, `destinationLat`, `destinationLng`, `pickupLabel`, `destinationLabel`, `appBuild`, `appPlatform` (requires `firestore.rules` allow-list update for `bookingFailures` create).
2. **Server** `functions/rides.js` catch block — same coordinates from `createRide` payload when `createRideInternal` fails (Admin SDK bypasses rules).
3. **Optional (rides)** — persist `encodedPolyline` on ride at quote/book time if product wants historical planned route in admin (touches `rides.js` write path — separate approval).

Until approved, admin UI still works on boundaries + ride coords for completed attempts.

## Files touched (admin-only)

- `lib/features/admin/screens/admin_failed_bookings_screen.dart`
- `lib/features/admin/screens/admin_failed_booking_detail_screen.dart` (new)
- `lib/features/admin/screens/admin_ride_detail_screen.dart`
- `lib/features/admin/widgets/admin_trip_investigation_map.dart` (new)
- `lib/features/admin/utils/admin_booking_failure_format.dart` (new)
- `lib/features/admin/utils/admin_geo_coords.dart` (new)
- `lib/features/admin/utils/admin_ride_raw_fields.dart` (new)
- `lib/features/admin/widgets/admin_daily_popup_panel.dart` (failures tab)
- `test/admin_investigation_maps_test.dart` (new)

## Verification performed

- `flutter test test/admin_investigation_maps_test.dart` — passed
- `flutter build web -t lib/main_admin.dart -o build/web_admin --dart-define=HILLA_STAGING=true` — succeeded

### Manual staging checklist (after hosting deploy)

1. Open https://hilla-ride-stg-209.web.app — confirm staging banner.
2. **Failed bookings** — tap a row → customer phone/name, reason, map with red boundary outline.
3. **Ride history** — open a completed ride → map tiles visible (not grey Google placeholder); pickup/destination; counts for offered/notified drivers.
4. Confirm **no** changes to customer/driver mobile apps.

## Isolated admin hosting deploy (staging)

**Target:** Firebase project `hilla-ride-stg-209`, site `build/web_admin` via `firebase.staging.json`.

**Deploy (hosting only — recommended):**

```powershell
cd C:\Users\Bi\Projects\hilla_ride_hotfix_1.1.4
flutter build web --release -t lib/main_admin.dart -o build/web_admin --no-wasm-dry-run --dart-define=HILLA_STAGING=true
firebase deploy --config firebase.staging.json --project hilla-ride-stg-209 --only hosting
```

Do **not** use full `scripts/deploy_staging.ps1` if you want to avoid deploying Firestore rules in the same command.

## Production admin hosting (after your approval only)

**Target:** `hello-tiktok-57dc5-admin` (`firebase.json`), build **without** `HILLA_STAGING`:

```powershell
flutter build web --release -t lib/main_admin.dart -o build/web_admin --no-wasm-dry-run
firebase deploy --only hosting:hello-tiktok-57dc5-admin --project hello-tiktok-57dc5
```

## Rollback plan

| Environment | Rollback |
|-------------|----------|
| **Staging** | Firebase Console → Hosting → **Release history** → Roll back to previous version. Or redeploy prior `build/web_admin` artifact from git tag/commit before this change. |
| **Production admin** | Same Hosting rollback; production customer app and Cloud Functions are unaffected (hosting-only deploy). |
| **Code** | Revert the admin-only commit(s); no mobile binaries or mandatory-update docs involved. |

**Blast radius:** Admin web UI only. Customer/driver apps, dispatch, pricing, wallets, and rewards are unchanged.