# Walking route test (1.1.4 only)

**Scope:** client test builds with `--dart-define=HILLA_TEST_ROUTE_MODE=walking`.  
**Not deployed:** Cloud Functions stay on driving `getDrivingRoute`. Published **1.1.3** unchanged.

## Why walking

Google Directions `TWO_WHEELER` is unsupported in Iraq. Walking is the only non-driving mode available to probe shorter / more accessible local paths for tuk-tuks without changing production routing.

## How it works

| Layer | Behavior |
| --- | --- |
| Default / 1.1.3 | Cloud `getDrivingRoute` (driving + shortest alt) |
| Test build only | `MapsConfig.useWalkingRouteTest` → client Directions `mode=walking` |
| Area validation | Still calls cloud with `fareGuard` / `assertFareRouteAllowed` before using walking metrics |
| Fare brackets | Same `quoteFareFromDistanceKm` on measured km |

Build flag:

```text
flutter build apk --release --dart-define=HILLA_TEST_ROUTE_MODE=walking
```

## Distance compare (Iraq corridors)

Source: `tmp/compare_walking_vs_driving.json`

| Corridor | Straight km | Drive default | Drive shortest | Walk shortest | Δ (drive short − walk) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Qasim → Madhatiyah | 11.08 | 34.57 | 13.51 | 12.84 | 0.67 |
| Madhatiyah → Qasim | 11.08 | 14.60 | 13.99 | 12.84 | 1.15 |
| Hashimiya → Qasim | 8.39 | 12.34 | 11.73 | 9.86 | 1.87 |
| Mgmt sample | 4.14 | 9.07 | 8.42 | 8.34 | 0.08 |
| Shumali short | 1.45 | 0.72 | 0.72 | 0.73 | −0.01 |
| Shumali → Qasim | 21.70 | 42.69 | 42.69 | 33.57 | 9.12 |

### Tuk-tuk accessibility notes

- Walking returned OK on all samples, but Google always warns: walking directions are **beta** and may use sidewalks / footpaths tuk-tuks cannot use.
- Walking is often **shorter** than driving (especially vs long driving loops like Qasim→Madhatiyah default 34.57). That helps expose path length, not vehicle legality.
- Walking ETAs are pedestrian (hours) and must **not** be shown as ride ETAs in a shipping product; this flag is for distance/access probes only.

## Fare consistency

Same pricing brackets; walk vs shortest-drive fare IQD:

| Corridor | Walk km | Drive short km | Fare walk | Fare drive short | Same bracket |
| --- | ---: | ---: | ---: | ---: | --- |
| Qasim → Madhatiyah | 12.84 | 13.51 | 3500 | 3500 | yes |
| Madhatiyah → Qasim | 12.84 | 13.99 | 3500 | 3500 | yes |
| Hashimiya → Qasim | 9.86 | 11.73 | 3000 | 3000 | yes |
| Mgmt sample | 8.34 | 8.42 | 3000 | 3000 | yes |
| Shumali short | 0.73 | 0.72 | 1000 | 1000 | yes |
| Shumali → Qasim | 33.57 | 42.69 | out_of_range | out_of_range | both >20 km max |

**Verdict:** For in-range corridors, walking km stayed in the **same fare bracket** as shortest driving. No pricing table change required for this probe.

## createRide `quoteDistanceKm` gate

Rule: reject client km if `client > straight×1.3×1.35 + 0.5`.

| Corridor | Walk accepted | Drive short accepted | Notes |
| --- | --- | --- | --- |
| Qasim → Madhatiyah | yes | yes | Default drive 34.57 still rejected (Build 202 fix still needed for that path) |
| Hashimiya → Qasim | yes | yes | |
| Mgmt sample | **no** | **no** | Both fail the same gate (road ≈2× straight); pre-existing, not walking-specific |
| Shumali short | yes (floored to est. 1.89) | yes | Client &lt; 0.75×straight → estimated road |
| Shumali → Qasim | yes km / fare blocked | rejected km | Both over max trip for fare |

## Area validation

Walking test path still invokes cloud `getDrivingRoute` with `fareGuard` when quoting. `assertFareRouteAllowed` checks customer location freshness/accuracy and that customer, origin, and destination are inside active service areas — **independent of travel mode**. Outside-area / stale location still blocks quoting.

## Isolation guarantees

- No Cloud Function deploy for this experiment.
- Flag defaults off; store 1.1.3 never passes the dart-define.
- Production route selection for published apps remains driving + shortest alternative.

## Recommendation

- Keep **driving + shortest alternative** as the shipping route mode for tuk-tuks in Iraq.
- Use walking **only** on labeled 1.1.4 internal APKs to inspect shorter corridors; treat footpath warnings as “not tuk-tuk legal.”
- Do not enable walking in production until polyline vehicle suitability is reviewed (many walk paths are not tuk-tuk roads).
