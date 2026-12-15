# Build 203 — prepare report (no production deploy)

**Version:** `1.1.4+203`  
**Branch:** `dev/1.1.4-customer-campaigns`  
**Firebase production:** `hello-tiktok-57dc5` — **untouched** (no function/rules/hosting deploy in this step)  
**Published store:** **1.1.3** unchanged  

## What Build 203 includes (client)

- Driving + **shortest** route (Build 202 behavior; walking remains dart-define test-only)
- Distance-gate messaging fix (distance limit ≠ outside-area title)
- `invalid_distance` / `out_of_service` book-error mapping
- Fare-quote: map real `outside_area` instead of swallowing into estimates
- No pricing bracket changes; no new features; no extra Directions calls per booking

## Artifacts

| Artifact | Path |
| --- | --- |
| Android APK | `C:\Users\Bi\Desktop\hilla_ride_candidate_203\hilla_ride-1.1.4+203.apk` |
| Android AAB | `C:\Users\Bi\Desktop\hilla_ride_candidate_203\hilla_ride-1.1.4+203.aab` |
| aapt | `versionName=1.1.4`, `versionCode=203` |
| iOS | Codemagic `hello-tuk-tuk-flutter-ios` → `BUILD_NUMBER=203`, `submit_to_testflight: false` |

### iOS next step (when ready)

Push this branch (or open a Codemagic build with `BUILD_NUMBER=203`). Archive uploads only if publishing is enabled; TestFlight submit stays **false**. No App Store review submit from this prepare step.

## Isolated server test environment

Server changes for the distance gate + fare-guard GPS relaxation are **source only**. They are verified locally so production callables stay on the current live code (including Build 202 `getDrivingRoute`).

### Run (Windows)

```powershell
powershell -File scripts/isolated_booking_env.ps1
```

### Run (bash)

```bash
bash scripts/isolated_booking_env.sh
```

### What it covers (no Google API, no production)

| Check | Module |
| --- | --- |
| Area polygons (Qasim / Madhatiyah / Baghdad) | `service_area_gate` |
| Fare quote without customer GPS; outside origin blocked | `assertFareRouteAllowed` |
| Shortest route 13.51 vs 34.57 fixture | `driving_route_select` |
| Winding-road accept; highway loop / over-20 reject + fare IQD | `fare_quote` + booking mirror |

`--deploy` / `-Deploy` is **refused**.

### Optional local emulators

```powershell
powershell -File scripts/isolated_booking_env.ps1 -Emulators
```

Uses demo project **`demo-hilla-203`** (auth + functions + firestore). UI `http://127.0.0.1:4000`. Does **not** write `hello-tiktok-57dc5`.

## How this maps to device testing

| Layer | On device with APK 203 vs production today |
| --- | --- |
| Route distance (`getDrivingRoute` shortest) | Already live since Build 202 deploy — quotes ~13–14 km Qasim↔Madhatiyah |
| Client UI (distance vs outside-area copy) | Live with APK/IPA 203 |
| `createRide` winding-road gate + fare-guard GPS rules | **Not on production until an approved functions deploy** — use isolated harness above |

## Explicit non-goals

- No production Cloud Function deploy  
- No mandatory-update / pricing / campaign activation  
- No public store submit  
- No walking mode in shipping Build 203  
- No extra Directions API usage beyond the existing single fare-route call  
