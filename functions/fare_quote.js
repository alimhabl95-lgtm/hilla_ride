/**
 * Quote a fare from admin brackets.
 * A positive trip shorter than the first bracket still pays that bracket
 * (the configured minimum fare). Bracket prices themselves are unchanged.
 * The remote max trip distance is shared by quote, customer validation and
 * createRide. Coverage radius stays on the service-area document.
 */
const DEFAULT_MAX_TRIP_KM = 20;

function resolveMaxTripDistanceKm({
  areaMaxDistanceKm,
  globalMaxTripDistanceKm,
  fallback = DEFAULT_MAX_TRIP_KM,
} = {}) {
  const global = Number(globalMaxTripDistanceKm);
  if (Number.isFinite(global) && global > 0) return global;
  const area = Number(areaMaxDistanceKm);
  if (Number.isFinite(area) && area > 0) return area;
  return fallback;
}

function quoteFareFromDistanceKm(distanceKm, config) {
  if (!Number.isFinite(distanceKm) || distanceKm <= 0) {
    return { ok: false, reason: "invalid_distance" };
  }
  const maxDistanceKm = resolveMaxTripDistanceKm({
    areaMaxDistanceKm: config && config.maxDistanceKm,
    globalMaxTripDistanceKm: config && config.maxTripDistanceKm,
  });
  if (maxDistanceKm > 0 && distanceKm > maxDistanceKm + 1e-6) {
    return { ok: false, reason: "out_of_range" };
  }
  const brackets = (Array.isArray(config && config.brackets) ? config.brackets : [])
    .filter((b) => Number(b.priceIqd) > 0 && Number(b.maxKm) >= Number(b.minKm))
    .slice()
    .sort((a, b) => Number(a.minKm) - Number(b.minKm));
  if (brackets.length === 0) return { ok: false, reason: "no_bracket" };

  for (const bracket of brackets) {
    if (distanceKm >= Number(bracket.minKm) && distanceKm <= Number(bracket.maxKm) + 0.05) {
      return { ok: true, fareIqd: Math.trunc(Number(bracket.priceIqd)) };
    }
  }

  const first = brackets[0];
  if (distanceKm < Number(first.minKm)) {
    return { ok: true, fareIqd: Math.trunc(Number(first.priceIqd)) };
  }
  return { ok: false, reason: "no_bracket" };
}

function pricingCategory({ pickupAreaId, destinationAreaId }) {
  const pickup = String(pickupAreaId || "").trim();
  const destination = String(destinationAreaId || "").trim();
  if (!pickup || !destination || pickup === destination) return "local";
  return "cross_area";
}

function fareBracketCoverageKm(brackets) {
  let covered = 0;
  for (const bracket of brackets || []) {
    const maxKm = Number(bracket && bracket.maxKm);
    if (Number.isFinite(maxKm) && maxKm > covered) covered = maxKm;
  }
  return covered;
}

function uncoveredPricingTables({ maxTripDistanceKm, tables }) {
  const entries = Object.entries(tables || {});
  if (entries.length === 0) return [{ tableId: "", coveredKm: 0 }];
  const gaps = [];
  for (const [tableId, brackets] of entries) {
    const coveredKm = fareBracketCoverageKm(brackets);
    if (Number(maxTripDistanceKm) > coveredKm + 1e-6) {
      gaps.push({ tableId, coveredKm });
    }
  }
  return gaps;
}

/**
 * Prefer the customer's measured road distance when it is plausible.
 *
 * Babil tuk-tuk roads often wind well above straight×1.3 (canals, one-ways).
 * The old straight×1.3×1.35 gate rejected valid roads (e.g. ~8.4 km on ~4.1
 * straight, ~1.7 km on ~0.55 straight). Allow up to ~3.5× straight (+1 km),
 * but never above the bookable trip cap — extreme highway loops (~35 km on
 * ~11 km straight) still fail here and/or via quoteFareFromDistanceKm.
 */
function quoteDistanceKm({
  clientKm,
  straightKm,
  maxTripKm = DEFAULT_MAX_TRIP_KM,
} = {}) {
  const client = Number(clientKm) || 0;
  const straight = Number(straightKm) || 0;
  const estimatedRoad = straight * 1.3;
  if (client <= 0) return null;

  const tripCap = Number(maxTripKm);
  const cap =
    Number.isFinite(tripCap) && tripCap > 0 ? tripCap : DEFAULT_MAX_TRIP_KM;
  const windingMax = Math.max(straight * 3.5 + 1.0, estimatedRoad * 2.2 + 0.5);
  const maxPlausible = Math.min(cap + 0.5, windingMax);
  if (client > maxPlausible) return null;
  if (client + 0.05 < straight * 0.75) return estimatedRoad;
  return client;
}

module.exports = {
  DEFAULT_MAX_TRIP_KM,
  resolveMaxTripDistanceKm,
  quoteFareFromDistanceKm,
  quoteDistanceKm,
  fareBracketCoverageKm,
  uncoveredPricingTables,
  pricingCategory,
};
