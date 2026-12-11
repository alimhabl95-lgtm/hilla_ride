/**
 * Ride-request suspension when wallet balance is at/below zero
 * (or below configured minBalance). Does not cancel ongoing rides.
 */

function isWalletRideSuspended({
  balanceIqd,
  minBalanceIqd = 1,
  walletStatus = "",
}) {
  const balance = Math.trunc(Number(balanceIqd) || 0);
  const min = Math.max(1, Math.trunc(Number(minBalanceIqd) || 1));
  const status = String(walletStatus || "");
  if (status === "blocked") return true;
  if (balance <= 0) return true;
  if (balance < min) return true;
  return false;
}

/**
 * @returns {{
 *   shouldNotifySuspend: boolean,
 *   clearSuspendLatch: boolean,
 * }}
 */
function evaluateRideSuspendTransition({
  previousBalanceIqd,
  nextBalanceIqd,
  minBalanceIqd = 1,
  previousWalletStatus = "",
  nextWalletStatus = "",
  suspendNotified = false,
}) {
  const wasSuspended = isWalletRideSuspended({
    balanceIqd: previousBalanceIqd,
    minBalanceIqd,
    walletStatus: previousWalletStatus,
  });
  const nowSuspended = isWalletRideSuspended({
    balanceIqd: nextBalanceIqd,
    minBalanceIqd,
    walletStatus: nextWalletStatus,
  });

  if (!nowSuspended) {
    return {
      shouldNotifySuspend: false,
      clearSuspendLatch: wasSuspended || suspendNotified === true,
    };
  }

  // Notify once when entering suspension (not while already suspended).
  if (!wasSuspended) {
    return {
      shouldNotifySuspend: true,
      clearSuspendLatch: false,
    };
  }

  return {
    shouldNotifySuspend: false,
    clearSuspendLatch: false,
  };
}

function walletRideSuspendCopy(locale) {
  const code = String(locale || "").trim().toLowerCase();
  if (code.startsWith("en")) {
    return {
      title: "Ride requests paused",
      body: "Your wallet balance is insufficient. Top up to receive new ride requests. Current rides are not affected.",
    };
  }
  return {
    title: "تم إيقاف طلبات المشاوير",
    body: "رصيد محفظتك غير كافٍ. اشحن المحفظة لاستقبال طلبات جديدة. المشاوير الحالية لن تتأثر.",
  };
}

module.exports = {
  isWalletRideSuspended,
  evaluateRideSuspendTransition,
  walletRideSuspendCopy,
};
