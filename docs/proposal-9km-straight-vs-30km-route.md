# Proposal only — ~9 km straight vs ~30 km Google route rejection

**Status:** investigation + proposal. **Not implemented.** No production deploy.

## Symptom

A trip that “should be ~9 km” (straight-line / local expectation / Google Maps short path) is associated with a **~30 km** Google driving distance, then booking fails (`invalid_distance` / over trip cap / out-of-service messaging).

## What the probe shows (read-only Directions)

Source: `tmp/probe_9_vs_30_route.js` → `tmp/probe_9_vs_30_route.json` (one-off; not part of booking).

| Corridor | Straight | Drive default | Drive shortest | New createRide gate |
| --- | ---: | ---: | ---: | --- |
| Hashimiya → Qasim | 8.39 | 12.34 | **11.73** | accept |
| Qasim → Madhatiyah | 11.08 | **34.57** | **13.51** | accept shortest |
| Mgmt (~9 km road class) | 4.14 | 9.07 | **8.42** | accept |
| ~9 km straight Hamza NE–SW | 9.09 | 18.08 | **18.08** | accept |
| West Madhatiyah → East Qasim | 12.94 | 43.91 | **21.39** | reject (over **20 km** cap) |
| Shumali west → Qasim | 18.44 | 40.48 | **39.87** | reject (over cap) |

`avoid=highways` did **not** shorten these corridors in Iraq (same or nearly same km).

## Root cause (two layers)

1. **Wrong alternative ranked first (fixed in Build 202 callable)**  
   Google often returns a long motorway-style loop as `routes[0]` (~30–35 km) while a shorter local alternative exists (~13 km). Before shortest selection, the app quoted the long route; `quoteDistanceKm` then rejected it vs ~9–11 km straight.  
   **Already live:** `getDrivingRoute` + `selectShortestDrivingRoute` (Build 202). Build 203 clients keep using that single call (no extra API cost).

2. **True long road vs 20 km fare policy (not a gate bug)**  
   When the **shortest** Google driving route is still **> 20 km** (e.g. 21.39 or ~40 km) while straight is ~9–13 km, rejection is correct: the product max trip is **20 km**. Loosening `quoteDistanceKm` to accept 30 km on 9 km straight would break the fare cap and weaken fraud protection.

## Gate math (Build 203 source, not deployed)

For straight ≈ 9 km, max plausible client km ≈ **20.5** (trip cap). A **30 km** client distance is rejected. A **13–18 km** shortest road is accepted when under the cap.

## Proposed solution (do not implement yet)

### Keep (already decided / shipping direction)

- **DRIVING + shortest alternative** only — one Directions call per quote.  
- **20 km** fare / trip maximum.  
- Clear **distance-limit** UI (Build 203 client) — not an “outside area” title.  
- Do **not** accept 30 km road km as a valid bookable distance under current policy.

### Recommended product behavior

| Situation | Expected UX |
| --- | --- |
| Shortest ≤ 20 km | Quote and book that km / fare bracket |
| Only long loop returned but shorter alt exists | Shortest selection (already on live `getDrivingRoute`) |
| Shortest still > 20 km | Block with **max distance** message; do not call it outside-area |

### Optional follow-ups (need separate approval; still no extra call per booking if done inside the same Directions request)

1. **Deploy** Build 203 server `quoteDistanceKm` / fare-guard fixes so winding roads under 20 km stop failing `invalid_distance` (Mgmt / Shomali class) — independent of the 30 km case.  
2. **Telemetry** on `bookingFailures` for `invalid_distance` with `distanceKm`, straight km, build number — confirm field reports are “long loop still quoted” vs “true >20 km shortest”.  
3. **Do not** adopt walking / `TWO_WHEELER` for production (unsupported / footpaths).  
4. **Do not** rely on `avoid=highways` for Babil (probe: no benefit here).

### Explicit non-goals for this proposal

- No pricing bracket changes  
- No raising the 20 km cap without a business decision  
- No second Directions call per booking  
- No production deploy from this document  

## Verification after any future implement approval

1. Qasim ↔ Madhatiyah on Build 203 → ~13–14 km quote, successful book.  
2. A known >20 km shortest corridor → distance-limit message, no outside-area copy.  
3. Isolated harness: `powershell -File scripts/isolated_booking_env.ps1`  
