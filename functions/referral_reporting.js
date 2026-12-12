function summarizeRewards(grants, now, reservedIqd = 0) {
  const result = {
    issuedRewards: 0,
    availableRewards: 0,
    redeemedRewards: 0,
    expiredRewards: 0,
    availableRewardUses: 0,
    redeemedRewardUses: 0,
    uncappedRewardUses: 0,
    maximumUnreservedLiabilityIqd: 0,
    reservedIqd,
  };
  for (const grant of grants) {
    if (!grant.terms || !Number.isSafeInteger(grant.remainingRides)) continue;
    const remaining = grant.remainingRides;
    const reserved = Number(grant.reservedRides) || 0;
    const expiry = grant.expiresAt?.toMillis?.() ?? Number(grant.expiresAt);
    result.issuedRewards++;
    result.redeemedRewardUses += Math.max(0, grant.terms.discountedRides - remaining);
    if (remaining === 0) {
      result.redeemedRewards++;
      continue;
    }
    if (expiry <= now) {
      result.expiredRewards++;
      continue;
    }
    const available = Math.max(0, remaining - reserved);
    if (available === 0) continue;
    result.availableRewards++;
    result.availableRewardUses += available;
    const { type, value, maxDiscountIqd: cap } = grant.terms;
    const max = type === "fixed" ? Math.min(value, cap ?? value) : cap;
    if (max == null) result.uncappedRewardUses += available;
    else result.maximumUnreservedLiabilityIqd += available * max;
  }
  result.maximumKnownLiabilityIqd = result.maximumUnreservedLiabilityIqd + reservedIqd;
  return result;
}

module.exports = { summarizeRewards };
