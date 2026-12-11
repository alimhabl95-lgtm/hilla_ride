/** Platform commission percent helpers (0–100, up to 2 decimal places). */

const DEFAULT_PLATFORM_PERCENT = 10;

function normalizePlatformPercent(raw) {
  const n = Number(raw);
  if (!Number.isFinite(n) || n < 0 || n > 100) {
    const err = new Error("platformPercent must be between 0 and 100.");
    err.code = "invalid-argument";
    throw err;
  }
  return Math.round(n * 100) / 100;
}

function resolveStoredPlatformPercent(data) {
  if (data == null || data.platformPercent == null || data.platformPercent === "") {
    return DEFAULT_PLATFORM_PERCENT;
  }
  const n = Number(data.platformPercent);
  if (!Number.isFinite(n)) return DEFAULT_PLATFORM_PERCENT;
  return Math.min(100, Math.max(0, Math.round(n * 100) / 100));
}

module.exports = {
  DEFAULT_PLATFORM_PERCENT,
  normalizePlatformPercent,
  resolveStoredPlatformPercent,
};
