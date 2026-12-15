# quoteDistanceKm + outside-area message fix (1.1.4 source)

**Status:** source + unit tests only. **Not deployed** to production.  
**Routing mode:** keep **DRIVING + shortest alternative** (no walking in normal booking; no extra Directions calls per booking).  
**Pricing brackets:** unchanged. **20 km** trip maximum preserved.

## Problems

1. **Valid routes rejected** — `quoteDistanceKm` used `straight × 1.3 × 1.35 + 0.5`. Real Babil roads often exceed that (canals / one-ways), e.g. Mgmt sample **8.42 km** on **4.14 km** straight, Al-Shomali **1.675 km** on **~0.55 km** straight → `invalid_distance`.
2. **Wrong “outside area” feel** — distance-limit quotes used title `outOfServiceZone` (“خارج نطاق الخدمة”), which reads like an area block. `invalid_distance` / `out_of_service` on createRide fell through to generic `bookRideFailed`.
3. **Fare-quote GPS requirement** — `assertFareRouteAllowed` required `customerLat` on every `purpose: fare` call. Quotes omit GPS → `location_required` → client fell back to estimates / confusing failures, while real `outside_area` on endpoints was easy to misread.

## Fixes (source)

| File | Change |
| --- | --- |
| `functions/fare_quote.js` | Accept winding roads up to `min(tripCap+0.5, max(straight×3.5+1, estimated×2.2+0.5))`. Still reject over-cap / extreme loops. |
| `functions/rides.js` | Pass pricing trip cap into `quoteDistanceKm` (load pricing first). |
| `functions/service_area_gate.js` | Fare guard always checks origin/destination polygons; customer GPS only when provided. |
| `lib/.../pricing_service.dart` | Map `outside_area` to `RideQuoteBlock.outsideArea` (do not estimate). |
| `lib/.../book_ride_screen.dart` | Distance limit → `maxDistanceLimit` title; map `invalid_distance` / `out_of_service` on book. |

## 3.8 km vs ~40 km investigation

Probe: `tmp/probe_walk_3_8_vs_drive_40.js` → `tmp/probe_walk_3_8_vs_drive_40.json`.

**No O/D returned walk ≈ 3.8 km and drive ≈ 40 km.** Closest facts:

| Observation | Numbers |
| --- | --- |
| Hamza pair **straight** | **3.83 km**; drive shortest **7.27**, walk **7.11** (not 40) |
| Shumali → Qasim | drive **42.69** (~40); walk **33.57** (not 3.8); straight **21.7** |
| Shipping path | DRIVING + shortest — no extra API vs Build 202 |

Likely report mix: a **~3.8 km straight** (or short local) trip vs a **~40 km** cross-corridor driving quote (Shumali class), not a single walk-vs-drive mode pair.

## Verification (local)

```text
cd functions && node --test test/fare_quote.test.js test/driving_route_select.test.js
```

Do **not** deploy Cloud Functions until management confirms booking on a 1.1.4 test build with these sources.
