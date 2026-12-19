const functions = require("firebase-functions");

let cache = { at: 0, data: null };

async function readAppConfig(db) {
  const now = Date.now();
  if (cache.data && now - cache.at < 60000) return cache.data;
  const snap = await db.collection("config").doc("app").get();
  cache = { at: now, data: snap.exists ? (snap.data() || {}) : {} };
  return cache.data;
}

function platformRule(config, platform) {
  const ios = platform === "ios";
  return {
    mode: String(ios ? config.iosUpdateMode : config.androidUpdateMode || "off"),
    minimum: Number(ios ? config.minIosBuild : config.minAndroidBuild) || 0,
    confirmed: (ios ? config.iosStoreConfirmed : config.androidStoreConfirmed) === true,
  };
}

function ruleBlocks(rule, build) {
  if (rule.mode !== "mandatory" || rule.minimum <= 0 || !rule.confirmed) return false;
  return !Number.isFinite(build) || build < rule.minimum;
}

/**
 * Blocks a new booking only after an administrator has turned mandatory
 * update on, set a minimum build, and confirmed the store listing.
 * While those switches are off, every current app keeps booking.
 * A missing platform is blocked only when both stores are enforced, so
 * turning on one store does not reject the other store's older apps.
 */
async function assertClientVersionAllowed(db, data) {
  let config;
  try {
    config = await readAppConfig(db);
  } catch (error) {
    functions.logger.warn("app version config unreadable", {
      message: String(error && error.message ? error.message : error),
    });
    return;
  }
  const platform = String(data.appPlatform || "").toLowerCase();
  const build = Number(data.appBuild);
  if (platform === "android" || platform === "ios") {
    if (ruleBlocks(platformRule(config, platform), build)) {
      throw new functions.https.HttpsError("failed-precondition", "update_required");
    }
    return;
  }
  const android = platformRule(config, "android");
  const ios = platformRule(config, "ios");
  if (ruleBlocks(android, build) && ruleBlocks(ios, build)) {
    throw new functions.https.HttpsError("failed-precondition", "update_required");
  }
}

function clearAppVersionCache() {
  cache = { at: 0, data: null };
}

module.exports = {
  assertClientVersionAllowed,
  clearAppVersionCache,
  readAppConfig,
  platformRule,
  ruleBlocks,
};
