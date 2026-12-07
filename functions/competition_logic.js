/**
 * Pure competition rules. No Firestore or wallet access.
 * Driver prizes are withdrawable wallet credits. Customer prizes are not.
 */

const OPEN_REWARD = ["pending_approval", "crediting", "approved", "paid"];

function sum(values) {
  return values.reduce((total, value) => total + (Number(value) || 0), 0);
}

function budgetSnapshot({ maxBudgetIqd = 0, prizeAmountsIqd = [], entries = [], status = "draft" }) {
  const total = Math.max(0, Math.trunc(Number(maxBudgetIqd) || 0));
  const configured = sum(prizeAmountsIqd.map((value) => Math.max(0, Math.trunc(Number(value) || 0))));
  const committed = sum(
    entries
      .filter((entry) => OPEN_REWARD.includes(entry.rewardStatus))
      .map((entry) => Math.max(0, Math.trunc(Number(entry.prizeIqd) || 0))),
  );
  const approved = sum(
    entries
      .filter((entry) => entry.rewardStatus === "approved" || entry.rewardStatus === "paid")
      .map((entry) => Math.max(0, Math.trunc(Number(entry.prizeIqd) || 0))),
  );
  const paid = sum(
    entries
      .filter((entry) => entry.rewardStatus === "paid")
      .map((entry) => Math.max(0, Math.trunc(Number(entry.prizeIqd) || 0))),
  );
  const reserved = status === "active" ? configured : status === "draft" ? 0 : committed;
  return {
    totalBudgetIqd: total,
    reservedBudgetIqd: reserved,
    approvedRewardsIqd: approved,
    paidRewardsIqd: paid,
    remainingBudgetIqd: Math.max(0, total - reserved),
    configuredPrizeIqd: configured,
  };
}

function canActivate(maxBudgetIqd, prizeAmountsIqd) {
  const snapshot = budgetSnapshot({
    maxBudgetIqd,
    prizeAmountsIqd,
    status: "active",
  });
  return snapshot.configuredPrizeIqd > 0 && snapshot.configuredPrizeIqd <= snapshot.totalBudgetIqd;
}

function selectWinners(entries, { winnerCount, prizeAmountsIqd, maxBudgetIqd, minCompletedPaidRides }) {
  const minRides = Math.max(1, Math.trunc(Number(minCompletedPaidRides) || 1));
  const limit = Math.min(20, Math.max(1, Math.trunc(Number(winnerCount) || 1)));
  const prizes = (prizeAmountsIqd || []).map((value) => Math.max(0, Math.trunc(Number(value) || 0)));
  const budget = Math.max(0, Math.trunc(Number(maxBudgetIqd) || 0));
  const ranked = entries
    .map((entry) => ({
      userId: entry.userId,
      count: Math.trunc(Number(entry.paidRideCount) || 0),
      updated: Number(entry.updatedAt) || 0,
    }))
    .filter((entry) => entry.count >= minRides)
    .sort((a, b) => b.count - a.count || a.updated - b.updated);

  const winners = [];
  let spent = 0;
  for (const entry of ranked) {
    if (winners.length >= limit) break;
    const prize = prizes[winners.length] || 0;
    if (prize <= 0 || spent + prize > budget) break;
    spent += prize;
    winners.push({ userId: entry.userId, rank: winners.length + 1, prizeIqd: prize, paidRideCount: entry.count });
  }
  return { winners, spent, rankedCount: ranked.length };
}

function creditDecision(entry) {
  const status = String((entry && entry.rewardStatus) || "");
  if (!entry || entry.walletCredited === true || status === "paid") return "already";
  if (status === "rejected") return "rejected";
  if (status === "crediting") return "resume";
  if (status === "pending_approval" || entry.provisional === true) return "claim";
  return "blocked";
}

function areaMatches(competition, area) {
  const sub = String((competition && competition.subDistrictId) || "").trim();
  const district = String((competition && competition.districtId) || "").trim();
  const province = String((competition && competition.provinceId) || "").trim();
  const userSub = String((area && area.subDistrictId) || "").trim();
  const userDistrict = String((area && area.districtId) || "").trim();
  const userProvince = String((area && area.provinceId) || "").trim();
  if (sub) return userSub === sub;
  if (district) return userDistrict === district;
  if (province) return userProvince === province;
  return true;
}

const PERIODS = ["weekly", "monthly", "bimonthly", "quarterly", "custom"];

module.exports = {
  budgetSnapshot,
  canActivate,
  selectWinners,
  creditDecision,
  areaMatches,
  PERIODS,
};
