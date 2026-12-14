/**
 * Separates operational ride completion from administratively approved
 * ride-based reward eligibility. Legacy rides without rewardApprovalStatus
 * are treated as approved (no retroactive withdrawal).
 */

function truncInt(value) {
  const n = Math.trunc(Number(value));
  return Number.isFinite(n) ? n : 0;
}

/** @param {Record<string, unknown>} ride */
function rideAdminRewardApproved(ride) {
  if (!ride || typeof ride !== "object") return false;
  const status = String(ride.rewardApprovalStatus || "").trim();
  if (!status) return true;
  if (status === "approved") return true;
  if (status === "excluded" || status === "rejected") return false;
  return false;
}

/** Count on user/driver profile used for min/max ride eligibility rules. */
function ridesForRewardEligibility(profile = {}) {
  if (
    profile &&
    Object.prototype.hasOwnProperty.call(profile, "rewardEligibleRideCount")
  ) {
    return Math.max(0, truncInt(profile.rewardEligibleRideCount));
  }
  return Math.max(0, truncInt(profile.completedRidesCount));
}

/** Driver campaign lifetime completed-trips metric. */
function driverRewardTripCount(driver = {}) {
  if (
    driver &&
    Object.prototype.hasOwnProperty.call(driver, "rewardEligibleRideCount")
  ) {
    return Math.max(0, truncInt(driver.rewardEligibleRideCount));
  }
  return Math.max(0, truncInt(driver.completedRidesCount));
}

module.exports = {
  rideAdminRewardApproved,
  ridesForRewardEligibility,
  driverRewardTripCount,
  truncInt,
};