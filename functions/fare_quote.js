/**
 * Quote a fare from admin brackets.
 * A positive trip shorter than the first bracket still pays that bracket
 * (the configured minimum fare). Bracket prices themselves are unchanged.
 */
function quoteFareFromDistanceKm(distanceKm, config) {
  if (!Number.isFinite(distanceKm) || distanceKm <= 0) {
    return { ok: false, reason: "invalid_distance" };
  }
  const maxDistanceKm = Number(config && config.maxDistanceKm) || 0;
  if (maxDistanceKm > 0 && distanceKm > maxDistanceKm + 0.05) {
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

/** Prefer the customer's measured distance when it is plausible. */
function quoteDistanceKm({ clientKm, straightKm }) {
  const client = Number(clientKm) || 0;
  const straight = Number(straightKm) || 0;
  const estimatedRoad = straight * 1.3;
  if (client <= 0 || client > estimatedRoad * 1.35 + 0.5) return null;
  if (client + 0.05 < straight * 0.75) return estimatedRoad;
  return client;
}

module.exports = { quoteFareFromDistanceKm, quoteDistanceKm };
