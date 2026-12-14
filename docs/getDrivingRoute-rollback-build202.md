# Rollback — `getDrivingRoute` shortest-route fix (Build 202)

**Project:** `hello-tiktok-57dc5`  
**Function:** `getDrivingRoute` only (`us-central1`, v1 callable)

## Pre-change behavior (backup)

- Directions request **without** `alternatives=true`
- Distance from **`routes[0].legs[0]`** only
- See git commit before Build 202 routing deploy: `functions/index.js` `exports.getDrivingRoute`

## Deployed change

- `alternatives=true`
- `selectShortestDrivingRoute()` from `functions/driving_route_select.js`
- Distance/duration from **summed legs** on the shortest route

## Rollback steps

1. Revert `getDrivingRoute` block in `functions/index.js` to pre-202 version (remove `driving_route_select` require, remove `alternatives`, use `routes[0]` leg distance).
2. Deploy **only** that function:
   ```bash
   cd functions
   firebase deploy --only functions:getDrivingRoute --project hello-tiktok-57dc5
   ```
3. **Do not** redeploy other functions, rules, or indexes.
4. Published **1.1.3** clients continue to call the same callable name; rollback restores previous distance behavior.

## Client note

Build **202** app expects shortest-route distances from the server. After rollback, Build 202 quotes may disagree with production until clients use Build 201 or server is re-forwarded.