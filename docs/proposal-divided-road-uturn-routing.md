# Investigation only — missing legal U-turns on divided roads

**Status:** proposal. **Not implemented.** No production deploy.  
**Goals preserved:** normal driving + shortest selection, existing fares / 20 km cap, API cost efficiency (prefer **one** Directions call per quote).

## Problem

On divided roads in Babil service areas, a short tuk-tuk trip may require a **legal median U-turn / opening** that is **not in Google’s map graph**. Directions then returns only a long loop to the next mapped turnaround, so customers see inflated km (and may hit the 20 km cap or look “wrong” vs local knowledge).

This is distinct from the Qasim→Madhatiyah **multiple alternatives** case (already mitigated by Build 202 shortest selection).

## Probe evidence (read-only)

Script: `tmp/probe_divided_road_uturn.js` → `tmp/probe_divided_road_uturn.json`.

| Case | Straight | Shortest drive | Notes |
| --- | ---: | ---: | --- |
| Route 8 Qasim short cross | **0.26** | **1.86** (~7×) | Only long-ish local loop; alts not shorter than default |
| Hashimiya near sides | 0.12 | 0.20 | OK |
| Madhatiyah near sides | 0.18 | 0.21 | OK |
| Qasim→Madhatiyah | 11.08 | **13.51** (vs default 34.57) | Shortest already works; **random mid waypoint made it worse (36 km)** |
| Blind stopover / `via:` midpoints | — | often **longer** or no help | Unsafe as a default |

**Conclusion:** Blind waypoints increase cost behavior (and can destroy good alternatives). Any fix must be **targeted**, not “always add a midpoint.”

## Google API constraints (cost-relevant)

- `alternatives=true` is **unavailable** when intermediate waypoints are present → a waypoint retry **cannot** keep multi-route selection in the same request shape.
- `via:` waypoints **forbid U-turns** through the point → can yield `ZERO_RESULTS` or forced detours; **stopover** waypoints allow U-turn at the stop but still disable alternatives.
- `avoid=highways` did **not** help prior Babil probes.
- Place IDs can improve snapping to the correct carriageway (side-of-road) without inventing a U-turn that Google doesn’t know.

## Recommended approach (do not implement yet)

### Keep as default (zero extra API)

1. Continue **one** `getDrivingRoute` call: `mode=driving`, `alternatives=true`, pick **shortest**.  
2. Keep **fare brackets** and **20 km** trip max unchanged.  
3. When the only Google road is still bookable (&lt;20 km), quote that road — even if local drivers would U-turn sooner.  
4. Clear **distance-limit** messaging when shortest &gt; 20 km (already in Build 203/204 client).

### Targeted option A — curated median openings (best cost/control tradeoff)

Maintain a **small bundled list** (or Firestore admin list) of known legal openings: `{ lat, lng, areaId, noteAr }` inside active polygons only.

**Trigger (server, same quote path):** after the first Directions response, if  
`shortestKm / straightKm >= R` (suggest **R ≈ 5**) **and** `straightKm <= 2` **and** `shortestKm <= 20` **and** a listed opening lies within ~400–600 m of the segment midpoint, then **optionally** issue **at most one** second Directions request with a **single stopover** at that opening (not `via:`).

- Cap: **≤1 extra call**, only on rare pathological short pins.  
- Still run `quoteDistanceKm` + 20 km fare rules on the chosen km.  
- Log `uturn_assist_used` for ops (no pricing change).  
- **Requires approval** before coding or deploying.

### Targeted option B — no extra call (product)

If ratio is extreme and no curated opening matches: show road km from Google, or block with a clear Arabic message that the map has no short legal path — **do not** invent a cheaper fare from straight-line (fraud / fare consistency risk).

### Rejected for shipping without separate product decision

| Idea | Why not (for now) |
| --- | --- |
| Always add mid waypoints | Breaks alternatives; often longer; +cost / wrong fares |
| Walking / TWO_WHEELER | Unsupported or footpaths; not tuk-tuk legal |
| Second provider (HERE, etc.) | New vendor, cost, dual graphs — new feature |
| Straight×factor fare when Google loops | Changes fares; breaks createRide consistency |

## Compatibility with Build 204

- Offer dialog already **stopped** calling Directions (uses booked `distanceKm`) — keeps cost down.  
- Booking still one cloud Directions call when healthy.  
- U-turn assist must not reintroduce per-offer Directions.

## Verification plan (after any future approval)

1. Replay Route 8–class pins with/without curated opening.  
2. Confirm Qasim→Madhatiyah stays ~13.5 km (no regression from waypoints).  
3. Confirm createRide gate + 20 km fare unchanged.  
4. Measure extra Directions volume (should be rare).

## Explicit non-goals

No production deploy, no pricing change, no promotion activation, no map-edit automation from this document.
