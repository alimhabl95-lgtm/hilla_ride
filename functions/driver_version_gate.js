const functions = require("firebase-functions");
const { readAppConfig } = require("./app_version_gate");

function driverPlatformRule(config, platform) {
  const ios = platform === "ios";
  return {
    mode: String(
      ios ? config.driverIosUpdateMode : config.driverAndroidUpdateMode || "off",
    ),
    minimum: Number(
      ios ? config.driverMinIosBuild : config.driverMinAndroidBuild,
    ) || 0,
  };
}

function isDriverBuildBlocked(config, platform, build) {
  if (config.driverUpdateEnforcementEnabled !== true) return false;
  const rule = driverPlatformRule(config, platform);
  if (rule.mode !== "mandatory" || rule.minimum <= 0) return false;
  return !Number.isFinite(build) || build < rule.minimum;
}

/**
 * Blocks driver actions when role-based enforcement is on. Disabled by default.
 * Does not change customer booking checks (assertClientVersionAllowed).
 */
async function assertDriverBuildAllowed(db, userData) {
  let config;
  try {
    config = await readAppConfig(db);
  } catch (error) {
    functions.logger.warn("driver version config unreadable", {
      message: String(error && error.message ? error.message : error),
    });
    return;
  }
  const platform = String((userData && userData.appPlatform) || "").toLowerCase();
  const build = Number(userData && userData.appBuild);
  if (platform !== "android" && platform !== "ios") return;
  if (isDriverBuildBlocked(config, platform, build)) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "driver_update_required",
    );
  }
}

module.exports = {
  driverPlatformRule,
  isDriverBuildBlocked,
  assertDriverBuildAllowed,
};