# Routing distance defect — investigation (Build 201 → 202)

**Date:** 2026-12-14  
**Status:** Root cause confirmed. **No Cloud Function deploy** in this step. **No Build 202** artifacts yet.  
**Published 1.1.3:** Unchanged.

---

## Symptom (management, Build 201)

- A trip that should be ~**9 km** (Google Maps / local driving) is quoted around **22 km** (or similarly inflated).
- Route on the map looks **unnecessarily long** (highway-style detours).
- Fare follows `distanceKm`, so brackets inflate with the bad route.

Build 201 removed straight-line **interim** quotes on the booking screen; the remaining bug is **which Google Directions result** we trust, not the ×1.3 UI estimate.

---

## Routing stack (current production)

| Layer | Implementation |
|--------|----------------|
| **Provider** | Google **Directions API** (legacy REST `maps/api/directions/json`) |
| **Profile** | `mode=driving`, `region=iq`, language from client (default `ar`) |
| **Callable** | `getDrivingRoute` (`functions/index.js`) — auth required; `purpose: fare` runs `assertFareRouteAllowed` + `assertClientVersionAllowed` |
| **Client** | `DrivingDistanceService` → callable first (mobile), then **second** client-key Directions request if polyline/cache path fails |
| **Selection** | **`routes[0]` only** — no `alternatives=true`, no shortest-route comparison |
| **Snapping** | Coordinates passed as-is (`originLat/Lng`, `destLat/Lng`); Google snaps via Directions (leg start/end addresses in response) |
| **Pricing** | `quoteRide()` uses returned `distanceKm`; `createRide` validates via `quoteDistanceKm` (rejects absurd client km vs straight line) — does **not** re-call Directions |

There is **no** tuk-tuk-specific profile in Google’s API; practical local roads must be chosen explicitly from alternatives.

---

## Root cause

Google often returns **several legally drivable routes** when `alternatives=true`. The app (and `getDrivingRoute`) always use **`routes[0]`**, which Google ranks as the default “recommended” route. In Babil **cross-nahiya trips** (especially **Al-Qasim ↔ Al-Madhatiyah / Highway 8 vs Route 27**), that default can be a **long motorway loop**, while a **much shorter local road** exists as another alternative.

**This is not** straight-line ×1.3 in Build 201 booking (those quotes are blocked when `isEstimatedDistance` is true). It is **real Directions road distance on the wrong route alternative**.

---

## Route comparisons (live Directions, same coords management would use)

### Critical: Al-Qasim center → Al-Madhatiyah center

| | Distance | Duration | Summary |
|---|----------|----------|---------|
| **App today (`routes[0]`)** | **34.57 km** | 41 min | Route 8 + Route 27 (motorway-style) |
| **Shortest alternative** | **13.51 km** | 18 min | Route 8 (local) |
| **Δ** | **21.06 km** | | Matches “~9 vs ~22” scale when pins differ slightly or rounding/UI labels differ |

Straight-line between centers: **11.08 km** (not 9). Old UI estimate (×1.3): **14.4 km** — not the 22 km case.

**Reverse (Madhatiyah → Qasim):** default **14.6 km** vs shortest **13.99 km** (smaller gap).

### Hashimiya areas (management ride sample)

Ride `hXyVB1iZPt6kjmbcxddT` coords  
Pickup `32.4198, 44.6790` → Dest `32.4570, 44.6769`:

| Route | Distance |
|--------|----------|
| `routes[0]` | **9.07 km** |
| Shortest of 3 alternatives | **8.42 km** |

Here default is already sensible (~9 km). Defect shows on **other** O/D pairs (Qasim–Madhatiyah class).

### Local nahiya checks

| Trip | Default | Shortest | Δ |
|------|---------|----------|---|
| Shumali short intra | 0.72 km | 0.72 km | 0 |
| Qasim intra | 1.24 km | 1.13 km | 0.11 km |
| Madhatiyah intra | 2.97 km | 2.41 km | 0.56 km |
| Shumali center → Qasim center | **42.69 km** | **42.69 km** | 0 (no shorter alt returned) |

Raw JSON: `tmp/routing_investigation_201.json` (local).

### Backend fare guard interaction

For Qasim → Madhatiyah with **34.57 km** client distance and **11.08 km** straight line, `quoteDistanceKm` max plausible ≈ **19.9 km** → **`createRide` would reject** with `invalid_distance`. Users can still **see** the inflated quote on the booking screen before submit fails — consistent with “wrong distance” reports.

---

## Duplicate API usage / cost

On mobile, `DrivingDistanceService.getDrivingRouteDetails`:

1. Calls **`getDrivingRoute`** (Directions inside Cloud Function).
2. If the result is not `isRoadRoute` (e.g. decoded polyline &lt; 3 points), issues a **second** Directions call from the device (`_tryDirectionsRouteDetails`).

Both calls still use **`routes[0]`** today, so behavior matches but **cost doubles** on the fallback path.

---

## Proposed fix (Build 202 — needs approval if deploying callable)

**Single Directions request** with `alternatives=true`, then select the route with **minimum total leg distance** (all legs summed). No new pricing rules, no straight-line multipliers.

1. **Cloud Function `getDrivingRoute` (deploy)**  
   - Add `alternatives=true`.  
   - Use `selectShortestDrivingRoute()` (`functions/driving_route_select.js`, unit-tested, **not wired yet**).  
   - Return polyline/steps from the **chosen** route.

2. **Flutter `DrivingDistanceService` (client-only in Build 202)**  
   - Mirror the same selection if client Directions fallback is kept.  
   - Prefer **one** callable per fare quote; avoid second Directions when cloud already returned valid `distanceKm`.

3. **Parity**  
   - `web/index.html` Directions helper also uses `routes[0]` — update when fixing mobile.

**No change** to `fare_quote.js` brackets, `quoteDistanceKm` formula, or admin pricing.

---

## Approval requested

Deploy **only** the updated `getDrivingRoute` implementation (shortest-route selection + `alternatives=true`) to `hello-tiktok-57dc5`, with client Build 202 consuming the same distance. No other function or rules deploy.

Until approved:

- Build 201 remains current for testing.
- Source-only helper: `functions/driving_route_select.js` + `functions/test/driving_route_select.test.js`.

---

## Tests run (investigation)

| Test | Result |
|------|--------|
| `tmp/routing_investigation_201.js` (6 area pairs + alternatives) | **Completed** — see JSON |
| `functions/test/driving_route_select.test.js` (local) | Run: `cd functions && npm test -- driving_route_select.test.js` |
| Build 201 booking (no interim `quickQuote`) | Already verified in prior gate tests; does not fix route ranking |

---

## Suggested management re-check after fix

1. Repeat failing O/D (report exact pickup/destination pins).  
2. Compare in-app km to Google Maps **driving** distance for the **same coordinates**.  
3. Qasim ↔ Madhatiyah should drop from ~**35 km** class quotes to ~**13–15 km** class (exact pins may vary).  
4. Confirm `createRide` succeeds when distance matches shortest road route.