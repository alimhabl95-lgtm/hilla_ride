/**
 * Dynamic fare escalation decisions.
 * The server is authoritative. Missing or invalid config means the feature is off.
 * Commission is not applied unless an approved mode is stored on the ride.
 */

const COMMISSION_DRIVER_KEEPS_EXTRA = "driver_keeps_extra";
const COMMISSION_ON_FINAL = "commission_on_final";

function asInt(value, fallback = 0) {
  const n = Math.trunc(Number(value));
  return Number.isFinite(n) ? n : fallback;
}

function asNumber(value, fallback = 0) {
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
}

function normalizeConfig(raw) {
  const data = raw && typeof raw === "object" ? raw : {};
  const defaults = [500, 1000, 1500];
  const stageAmountsIqd = defaults.map((fallback, index) => {
    const named = data[`stage${index + 1}Iqd`];
    if (named !== undefined && named !== null && named !== "") {
      return Math.max(0, asInt(named, fallback));
    }
    if (Array.isArray(data.stageAmountsIqd) && data.stageAmountsIqd[index] != null) {
      return Math.max(0, asInt(data.stageAmountsIqd[index], fallback));
    }
    return fallback;
  });
  const areaIds = Array.isArray(data.areaIds)
    ? data.areaIds.map((id) => String(id || "").trim()).filter(Boolean)
    : [];
  return {
    enabled: data.enabled === true,
    minDistanceKm: asNumber(data.minDistanceKm, 8),
    maxDistanceKm: asNumber(data.maxDistanceKm, 20),
    stageAmountsIqd,
    stage1Iqd: stageAmountsIqd[0],
    stage2Iqd: stageAmountsIqd[1],
    stage3Iqd: stageAmountsIqd[2],
    maxAdditionalIqd: Math.max(0, asInt(data.maxAdditionalIqd, 1500)),
    waitSeconds: Math.max(0, asInt(data.waitSeconds, 60)),
    maxSearchSeconds: Math.max(0, asInt(data.maxSearchSeconds, 240)),
    areaIds,
    commissionMode: String(data.commissionMode || "").trim(),
  };
}

function configErrors(config) {
  const errors = [];
  if (!(config.minDistanceKm >= 0)) errors.push("min_distance");
  if (!(config.maxDistanceKm > config.minDistanceKm) || config.maxDistanceKm > 100) {
    errors.push("max_distance");
  }
  const [first, second, third] = config.stageAmountsIqd;
  if (!(first > 0 && second > first && third > second)) errors.push("stages");
  if (third > config.maxAdditionalIqd) errors.push("max_additional");
  if (config.waitSeconds < 15 || config.waitSeconds > 180) errors.push("wait");
  if (config.maxSearchSeconds < 240 || config.maxSearchSeconds > 900) {
    errors.push("search_duration");
  }
  if (config.maxSearchSeconds < config.waitSeconds * 4) errors.push("final_stage_time");
  if (
    config.commissionMode &&
    config.commissionMode !== COMMISSION_DRIVER_KEEPS_EXTRA &&
    config.commissionMode !== COMMISSION_ON_FINAL
  ) {
    errors.push("commission_mode");
  }
  return errors;
}

function distanceEligible(distanceKm, config) {
  return distanceKm > config.minDistanceKm && distanceKm <= config.maxDistanceKm + 1e-9;
}

function areaEligible(subDistrictId, config) {
  if (!config.areaIds.length) return false;
  return config.areaIds.includes(String(subDistrictId || "").trim());
}

function featureCanRun(config) {
  return (
    config.enabled === true &&
    configErrors(config).length === 0 &&
    (config.commissionMode === COMMISSION_DRIVER_KEEPS_EXTRA ||
      config.commissionMode === COMMISSION_ON_FINAL)
  );
}

/**
 * Customer consent is stored only when the displayed maximum matches the
 * current admin maximum. A disabled feature books the original fare.
 */
function consentDecision({
  config,
  distanceKm,
  subDistrictId,
  baseFareIqd,
  clientApprovedMaxIqd,
  nowMs,
  loyaltyFree = false,
  referral = false,
}) {
  const normalized = normalizeConfig(config);
  if (!normalized.enabled || loyaltyFree || referral) {
    return { apply: false, mismatch: false, fields: {} };
  }
  if (!featureCanRun(normalized)) return { apply: false, mismatch: false, fields: {} };
  if (!distanceEligible(distanceKm, normalized) || !areaEligible(subDistrictId, normalized)) {
    return { apply: false, mismatch: false, fields: {} };
  }
  const approved = asInt(clientApprovedMaxIqd);
  if (approved !== normalized.maxAdditionalIqd) {
    return { apply: false, mismatch: true, fields: {} };
  }
  const base = Math.max(0, asInt(baseFareIqd));
  return {
    apply: true,
    mismatch: false,
    fields: {
      fareEscalationConsent: true,
      fareEscalationStage: 0,
      fareEscalationAmountIqd: 0,
      fareEscalationBaseFareIqd: base,
      fareEscalationApprovedMaxIqd: approved,
      fareEscalationCommissionMode: normalized.commissionMode,
      fareEscalationHadOffers: false,
      fareEscalationNextAtMs: nowMs + normalized.waitSeconds * 1000,
      fareEscalationDeadlineMs: nowMs + normalized.maxSearchSeconds * 1000,
      fareEscalationHoldDispatch: false,
    },
  };
}

function nextIncrease(ride, config) {
  const stage = asInt(ride.fareEscalationStage);
  const current = asInt(ride.fareEscalationAmountIqd);
  const approved = asInt(ride.fareEscalationApprovedMaxIqd);
  if (stage >= config.stageAmountsIqd.length) return null;
  const proposed = config.stageAmountsIqd[stage];
  const amount = Math.min(proposed, approved);
  if (!(amount > current)) return null;
  return { stage: stage + 1, amount };
}

/**
 * Increase only after the wait, only if a driver was already offered,
 * and only if at least one driver can receive the new offer now.
 */
function escalationDecision({ ride, config, nowMs, eligibleDriverCount }) {
  const normalized = normalizeConfig(config);
  if (!ride || ride.fareEscalationConsent !== true) {
    return { action: "ignore" };
  }
  const status = String(ride.status || "");
  if (ride.driverId || (status !== "searching" && status !== "matched")) {
    return { action: "stop" };
  }
  if (ride.fareEscalationLocked === true) return { action: "stop" };
  const deadline = asInt(ride.fareEscalationDeadlineMs);
  if (deadline && nowMs >= deadline) return { action: "stop" };
  if (!featureCanRun(normalized)) return { action: "wait" };
  const nextAt = asInt(ride.fareEscalationNextAtMs);
  if (nextAt && nowMs < nextAt) return { action: "wait" };
  if (ride.fareEscalationHadOffers !== true) return { action: "wait" };
  if (asInt(eligibleDriverCount) < 1) {
    return {
      action: "defer",
      nextAtMs: nowMs + normalized.waitSeconds * 1000,
    };
  }
  const increase = nextIncrease(ride, normalized);
  if (!increase) return { action: "stop" };
  const base = asInt(ride.fareEscalationBaseFareIqd);
  return {
    action: "increase",
    stage: increase.stage,
    amount: increase.amount,
    fareAmountIqd: base + increase.amount,
    nextAtMs: nowMs + normalized.waitSeconds * 1000,
  };
}

function commissionSettlement(ride, commissionPercent, commissionFromFare) {
  const extra = asInt(ride && ride.fareEscalationAmountIqd);
  if (extra <= 0) return null;
  const mode = String((ride && ride.fareEscalationCommissionMode) || "");
  const baseFare = asInt(ride.fareEscalationBaseFareIqd);
  const finalFare = asInt(ride.fareAmountIqd);
  if (mode === COMMISSION_DRIVER_KEEPS_EXTRA && baseFare > 0) {
    const split = commissionFromFare(baseFare, commissionPercent);
    return {
      blocked: false,
      commissionPercent: split.commissionPercent,
      platformCommissionIqd: split.platformCommissionIqd,
      driverEarningsIqd: split.driverEarningsIqd + extra,
      fareEscalationCommissionMode: mode,
    };
  }
  if (mode === COMMISSION_ON_FINAL && finalFare > 0) {
    const split = commissionFromFare(finalFare, commissionPercent);
    return {
      blocked: false,
      ...split,
      fareEscalationCommissionMode: mode,
    };
  }
  return { blocked: true };
}

module.exports = {
  COMMISSION_DRIVER_KEEPS_EXTRA,
  COMMISSION_ON_FINAL,
  normalizeConfig,
  configErrors,
  distanceEligible,
  areaEligible,
  featureCanRun,
  consentDecision,
  escalationDecision,
  commissionSettlement,
};
