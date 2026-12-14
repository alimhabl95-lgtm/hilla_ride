/**
 * Pick the shortest driving route from a Google Directions API response.
 * SOURCE ONLY until getDrivingRoute deploy is approved.
 */
function totalLegMeters(route) {
  const legs = Array.isArray(route?.legs) ? route.legs : [];
  let meters = 0;
  for (const leg of legs) {
    const value = Number(leg?.distance?.value);
    if (Number.isFinite(value) && value > 0) meters += value;
  }
  return meters;
}

function totalLegSeconds(route) {
  const legs = Array.isArray(route?.legs) ? route.legs : [];
  let seconds = 0;
  for (const leg of legs) {
    const value = Number(leg?.duration?.value);
    if (Number.isFinite(value) && value > 0) seconds += value;
  }
  return seconds;
}

/**
 * @param {object} body Directions JSON (status OK, routes array)
 * @returns {{ route: object, leg: object, distanceMeters: number, durationSeconds: number } | null}
 */
function selectShortestDrivingRoute(body) {
  if (!body || body.status !== "OK") return null;
  const routes = Array.isArray(body.routes) ? body.routes : [];
  if (!routes.length) return null;

  let bestRoute = null;
  let bestMeters = Infinity;
  for (const route of routes) {
    const meters = totalLegMeters(route);
    if (meters > 0 && meters < bestMeters) {
      bestMeters = meters;
      bestRoute = route;
    }
  }
  if (!bestRoute) return null;

  const leg = Array.isArray(bestRoute.legs) ? bestRoute.legs[0] : null;
  if (!leg?.distance?.value || !leg?.duration?.value) return null;

  return {
    route: bestRoute,
    leg,
    distanceMeters: totalLegMeters(bestRoute),
    durationSeconds: totalLegSeconds(bestRoute),
  };
}

module.exports = {
  selectShortestDrivingRoute,
  totalLegMeters,
  totalLegSeconds,
};