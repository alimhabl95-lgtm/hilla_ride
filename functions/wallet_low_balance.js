/**
 * Low-balance wallet alerts: at most once per UTC day while balance stays
 * at or below the configured threshold. Cleared when balance recovers.
 */

function normalizeAppLocale(value) {
  const code = String(value || "").trim().toLowerCase();
  if (code.startsWith("en")) return "en";
  return "ar";
}

function utcDayKey(date = new Date()) {
  return new Date(date).toISOString().slice(0, 10);
}

/**
 * @param {{
 *   nextBalanceIqd: number,
 *   thresholdIqd: number,
 *   lastNotifiedDay?: string|null,
 *   now?: Date,
 * }} args
 * @returns {{
 *   clearAlert: boolean,
 *   shouldNotify: boolean,
 *   notifiedDay: string|null,
 * }}
 */
function evaluateLowBalanceAlert({
  nextBalanceIqd,
  thresholdIqd,
  lastNotifiedDay = null,
  now = new Date(),
}) {
  const threshold = Math.max(0, Math.trunc(Number(thresholdIqd) || 0));
  const next = Math.trunc(Number(nextBalanceIqd) || 0);
  const today = utcDayKey(now);
  const lastDay = String(lastNotifiedDay || "").trim() || null;

  if (next > threshold) {
    return {
      clearAlert: true,
      shouldNotify: false,
      notifiedDay: null,
    };
  }

  if (lastDay === today) {
    return {
      clearAlert: false,
      shouldNotify: false,
      notifiedDay: lastDay,
    };
  }

  return {
    clearAlert: false,
    shouldNotify: true,
    notifiedDay: today,
  };
}

function walletLowBalanceCopy({
  locale,
  balanceIqd,
  thresholdIqd,
  forAdmin = false,
  driverName = "",
}) {
  const bal = Math.trunc(Number(balanceIqd) || 0);
  const thr = Math.trunc(Number(thresholdIqd) || 0);
  const name = String(driverName || "").trim() || "Driver";
  if (forAdmin) {
    if (normalizeAppLocale(locale) === "en") {
      return {
        title: "Driver wallet low",
        body: `${name} wallet is ${bal} IQD (threshold ${thr} IQD).`,
      };
    }
    return {
      title: "رصيد سائق منخفض",
      body: `محفظة ${name} وصلت إلى ${bal} د.ع (الحد ${thr} د.ع).`,
    };
  }
  if (normalizeAppLocale(locale) === "en") {
    return {
      title: "Low wallet balance",
      body: `Your wallet balance is ${bal} IQD. Please top up soon (alert at ${thr} IQD).`,
    };
  }
  return {
    title: "رصيد المحفظة منخفض",
    body: `رصيد محفظتك ${bal} د.ع. يُرجى الشحن قريباً (تنبيه عند ${thr} د.ع).`,
  };
}

module.exports = {
  evaluateLowBalanceAlert,
  walletLowBalanceCopy,
  normalizeAppLocale,
  utcDayKey,
};
