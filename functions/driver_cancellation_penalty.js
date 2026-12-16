/**
 * Driver cancellation penalties. Disabled unless an admin sets
 * config/driverCancellationPenalties.enabled = true.
 * Automatic restrictions stay off unless autoRestrict is also true.
 * Build 211 clients do not send appBuild >= 215, so they are not charged.
 */
const { createdAtMillis } = require("./ride_request_expiry");

const CONFIG_DOC = "driverCancellationPenalties";
const PRESENCE_MIN_BUILD = 215;

const JUSTIFIED_REASONS = new Set([
  "customer_no_show",
  "technical_failure",
  "emergency",
  "safety",
  "connectivity",
  "customer_cancelled",
  "system",
]);

const DEFAULT_CONFIG = {
  enabled: false,
  autoRestrict: false,
  penaltyAmountIqd: 500,
  warningThreshold: 3,
  restrictionThreshold: 5,
  restrictionDurationHours: 24,
  monitoringPeriodDays: 7,
  repeatedViolationThreshold: 5,
};

function normalizePenaltyConfig(raw) {
  const data = raw && typeof raw === "object" ? raw : {};
  return {
    enabled: data.enabled === true,
    autoRestrict: data.autoRestrict === true,
    penaltyAmountIqd: Math.max(0, Math.trunc(Number(data.penaltyAmountIqd) || DEFAULT_CONFIG.penaltyAmountIqd)),
    warningThreshold: Math.max(1, Math.trunc(Number(data.warningThreshold) || DEFAULT_CONFIG.warningThreshold)),
    restrictionThreshold: Math.max(1, Math.trunc(Number(data.restrictionThreshold) || DEFAULT_CONFIG.restrictionThreshold)),
    restrictionDurationHours: Math.max(1, Math.trunc(Number(data.restrictionDurationHours) || DEFAULT_CONFIG.restrictionDurationHours)),
    monitoringPeriodDays: Math.max(1, Math.trunc(Number(data.monitoringPeriodDays) || DEFAULT_CONFIG.monitoringPeriodDays)),
    repeatedViolationThreshold: Math.max(1, Math.trunc(Number(data.repeatedViolationThreshold) || DEFAULT_CONFIG.repeatedViolationThreshold)),
  };
}

function isUnjustifiedDriverCancel({ appBuild, reason, previousStatus }) {
  const build = Number(appBuild) || 0;
  if (build < PRESENCE_MIN_BUILD) return false;
  const status = String(previousStatus || "");
  if (status !== "accepted" && status !== "arrivingPickup" && status !== "inProgress") {
    return false;
  }
  const why = String(reason || "").trim().toLowerCase();
  if (!why || JUSTIFIED_REASONS.has(why)) return false;
  return true;
}

/**
 * One penalty per ride. Idempotent on driverCancellationPenalties/{rideId}.
 * Does not make the wallet negative. Outstanding amount is stored separately.
 */
async function applyDriverCancellationPenalty(db, input) {
  const configSnap = await db.collection("config").doc(CONFIG_DOC).get();
  const config = normalizePenaltyConfig(configSnap.exists ? configSnap.data() : null);
  if (!config.enabled) return { applied: false, reason: "disabled" };
  if (!isUnjustifiedDriverCancel(input)) return { applied: false, reason: "not_applicable" };

  const rideId = String(input.rideId || "").trim();
  const driverId = String(input.driverId || "").trim();
  if (!rideId || !driverId) return { applied: false, reason: "missing_ids" };

  const penaltyRef = db.collection("driverCancellationPenalties").doc(rideId);
  const driverRef = db.collection("drivers").doc(driverId);
  let result = { applied: false };

  await db.runTransaction(async (tx) => {
    const existing = await tx.get(penaltyRef);
    if (existing.exists) {
      result = { applied: false, reason: "duplicate", id: rideId };
      return;
    }
    const driverSnap = await tx.get(driverRef);
    if (!driverSnap.exists) {
      result = { applied: false, reason: "driver_missing" };
      return;
    }
    const driver = driverSnap.data() || {};
    const balance = Math.trunc(Number(driver.walletBalanceIqd) || 0);
    const amount = config.penaltyAmountIqd;
    const deducted = Math.min(Math.max(balance, 0), amount);
    const outstanding = amount - deducted;
    const nextBalance = balance - deducted;
    const unjustified = Math.trunc(Number(driver.unjustifiedCancellationCount) || 0) + 1;
    const totalPenalties = Math.trunc(Number(driver.penaltyTotalIqd) || 0) + amount;
    const outstandingTotal = Math.trunc(Number(driver.penaltyOutstandingIqd) || 0) + outstanding;

    const withinWindow = countRecent(driver.recentUnjustifiedCancelMs, config.monitoringPeriodDays);
    const recent = withinWindow + 1;
    let restriction = null;
    if (config.autoRestrict && recent >= config.restrictionThreshold) {
      const until = Date.now() + config.restrictionDurationHours * 60 * 60 * 1000;
      restriction = {
        cancellationRestrictedUntil: new Date(until),
        cancellationRestrictionEnforced: true,
        cancellationRestrictionReason: "repeated_unjustified_cancel",
      };
    }

    tx.set(penaltyRef, {
      rideId,
      driverId,
      amountIqd: amount,
      deductedIqd: deducted,
      outstandingIqd: outstanding,
      reason: String(input.reason || ""),
      status: outstanding > 0 ? "outstanding" : "deducted",
      createdAt: new Date(),
      idempotencyKey: rideId,
    });
    tx.set(
      driverRef,
      {
        walletBalanceIqd: nextBalance,
        unjustifiedCancellationCount: unjustified,
        penaltyTotalIqd: totalPenalties,
        penaltyOutstandingIqd: outstandingTotal,
        lastCancellationAt: new Date(),
        recentUnjustifiedCancelMs: recentTimestamps(
          driver.recentUnjustifiedCancelMs,
          config.monitoringPeriodDays,
        ),
        ...(restriction || {}),
      },
      { merge: true },
    );
    tx.set(db.collection("walletTransactions").doc(), {
      driverId,
      type: "cancellation_penalty",
      amountIqd: -deducted,
      outstandingIqd: outstanding,
      rideId,
      createdAt: new Date(),
      idempotencyKey: `penalty:${rideId}`,
    });
    result = {
      applied: true,
      deducted,
      outstanding,
      warning: recent >= config.warningThreshold,
      restricted: Boolean(restriction),
    };
  });

  return result;
}

function countRecent(values, days) {
  const cutoff = Date.now() - days * 24 * 60 * 60 * 1000;
  return (Array.isArray(values) ? values : []).filter((value) => {
    const ms = createdAtMillis(value) || Number(value) || 0;
    return ms >= cutoff;
  }).length;
}

function recentTimestamps(values, days) {
  const cutoff = Date.now() - days * 24 * 60 * 60 * 1000;
  const kept = (Array.isArray(values) ? values : [])
    .map((value) => createdAtMillis(value) || Number(value) || 0)
    .filter((ms) => ms >= cutoff);
  kept.push(Date.now());
  return kept.slice(-30);
}

function restrictionIsActive(driver, nowMs = Date.now()) {
  if (!driver || driver.cancellationRestrictionEnforced !== true) return false;
  const until = createdAtMillis(driver.cancellationRestrictedUntil);
  return Boolean(until) && nowMs < until;
}

function refundableDeduction(penalty) {
  if (!penalty) return 0;
  const status = String(penalty.status || "");
  if (status === "refunded" || status === "waived" || status === "justified") return 0;
  return Math.max(0, Math.trunc(Number(penalty.deductedIqd) || 0));
}

module.exports = {
  CONFIG_DOC,
  DEFAULT_CONFIG,
  PRESENCE_MIN_BUILD,
  JUSTIFIED_REASONS,
  normalizePenaltyConfig,
  isUnjustifiedDriverCancel,
  applyDriverCancellationPenalty,
  restrictionIsActive,
  refundableDeduction,
};
