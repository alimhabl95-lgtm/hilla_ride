/** Classifies a phone without returning a name or any other private field. */
function classifyPhoneAccounts(roles, authAccountExists, lookupFailed) {
  if (lookupFailed) return "unavailable";
  const list = (roles || []).map((role) => String(role || ""));
  if (list.includes("customer")) return "customer";
  if (list.includes("driver")) return "driver_only";
  if (list.length > 0 || authAccountExists) return "customer";
  return "new";
}

function canonicalIraqiMobile(raw) {
  let digits = String(raw || "").replace(/\D/g, "");
  if (digits.startsWith("964")) digits = digits.substring(3);
  while (digits.startsWith("0")) digits = digits.substring(1);
  return digits;
}

function iraqiPhoneVariants(raw) {
  const local = canonicalIraqiMobile(raw);
  if (!/^7\d{9}$/.test(local)) return [];
  return [`+964${local}`, `0${local}`, local, `964${local}`];
}

function lookupCallerAddress(rawIp, forwardedFor) {
  const direct = String(rawIp || "").trim();
  if (direct) return direct;
  const parts = String(forwardedFor || "")
    .split(",")
    .map((part) => part.trim())
    .filter(Boolean);
  return parts.length > 0 ? parts[parts.length - 1] : "";
}

function publicLookupStatus(status) {
  if (
    status === "customer" ||
    status === "driver_only" ||
    status === "new" ||
    status === "unavailable"
  ) {
    return status;
  }
  return "unavailable";
}

function lookupWindowAllows(previousCount, windowStartedMs, nowMs, limit = 8, windowMs = 10 * 60 * 1000) {
  const fresh = !windowStartedMs || nowMs - windowStartedMs >= windowMs;
  const count = fresh ? 0 : Math.max(0, Math.trunc(Number(previousCount) || 0));
  if (count >= limit) return { allowed: false, count, windowStartedMs: fresh ? nowMs : windowStartedMs };
  return {
    allowed: true,
    count: count + 1,
    windowStartedMs: fresh ? nowMs : windowStartedMs,
  };
}

module.exports = {
  classifyPhoneAccounts,
  canonicalIraqiMobile,
  iraqiPhoneVariants,
  lookupCallerAddress,
  publicLookupStatus,
  lookupWindowAllows,
};
