/**
 * Universal account-control helpers. No account IDs are hardcoded.
 * Financial changes are deltas (or a delta that reaches a target balance).
 * Ride documents are flagged, never deleted. Suspicious activity is never
 * auto-punished by these helpers.
 */

const REVIEW_DECISIONS = new Set(["approved", "rejected", "excluded", "restored"]);
const ACCESS_MODES = new Set(["active", "suspended", "blocked"]);
const PROFILE_FIELDS = new Set([
  "name",
  "email",
  "vehicleType",
  "vehiclePlate",
  "licenseNumber",
]);

function truncInt(value) {
  const n = Math.trunc(Number(value));
  return Number.isFinite(n) ? n : 0;
}

function requireReason(reason) {
  const text = String(reason || "").trim();
  if (text.length < 3) {
    const err = new Error("A short reason is required.");
    err.code = "invalid-argument";
    throw err;
  }
  return text.slice(0, 300);
}

function deltaToReachBalance(currentBalanceIqd, targetBalanceIqd) {
  const current = truncInt(currentBalanceIqd);
  const target = truncInt(targetBalanceIqd);
  if (target < 0) {
    const err = new Error("Target balance cannot be negative.");
    err.code = "invalid-argument";
    throw err;
  }
  return {
    currentBalanceIqd: current,
    targetBalanceIqd: target,
    deltaIqd: target - current,
  };
}

function clampCounter(value) {
  return Math.max(0, truncInt(value));
}

/** Approved rides count toward reward eligibility. Excluded/rejected do not. */
function rewardCountDelta(previousDecision, nextDecision) {
  const prev = String(previousDecision || "");
  const next = String(nextDecision || "");
  const counted = (d) => d === "approved";
  if (counted(prev) === counted(next)) return 0;
  return counted(next) ? 1 : -1;
}

function rideReviewPatch(decision, adminId, reason, nowIso) {
  if (!REVIEW_DECISIONS.has(decision)) {
    const err = new Error("Unsupported ride decision.");
    err.code = "invalid-argument";
    throw err;
  }
  const excluded = decision === "excluded";
  const status =
    decision === "restored" ? "pending" : decision;
  return {
    rewardApprovalStatus: status,
    rewardExcluded: excluded,
    rewardReviewedBy: adminId,
    rewardReviewReason: reason,
    rewardReviewedAt: nowIso,
  };
}

function accessPatch(mode) {
  if (!ACCESS_MODES.has(mode)) {
    const err = new Error("Unsupported access mode.");
    err.code = "invalid-argument";
    throw err;
  }
  const blocked = mode !== "active";
  return {
    accountAccess: mode,
    isBlocked: blocked,
    rewardEligibility: mode === "blocked" ? "suspended" : undefined,
  };
}

function pickProfilePatch(input) {
  const src = input && typeof input === "object" ? input : {};
  const patch = {};
  for (const key of PROFILE_FIELDS) {
    if (src[key] == null) continue;
    const value = String(src[key]).trim();
    if (!value) continue;
    patch[key] = value.slice(0, 120);
  }
  if (!Object.keys(patch).length) {
    const err = new Error("No profile fields to update.");
    err.code = "invalid-argument";
    throw err;
  }
  return patch;
}

function idempotencyDocId(raw) {
  const key = String(raw || "").trim();
  if (key.length < 8 || key.length > 120) {
    const err = new Error("idempotencyKey is required.");
    err.code = "invalid-argument";
    throw err;
  }
  return key.replace(/[^A-Za-z0-9_-]/g, "_");
}

module.exports = {
  REVIEW_DECISIONS,
  ACCESS_MODES,
  requireReason,
  deltaToReachBalance,
  clampCounter,
  rewardCountDelta,
  rideReviewPatch,
  accessPatch,
  pickProfilePatch,
  idempotencyDocId,
};
