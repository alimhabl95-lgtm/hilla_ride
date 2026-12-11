const test = require("node:test");
const assert = require("node:assert/strict");
const {
  isWalletRideSuspended,
  evaluateRideSuspendTransition,
  walletRideSuspendCopy,
} = require("../wallet_ride_suspend");

test("zero and negative balances are suspended", () => {
  assert.equal(isWalletRideSuspended({ balanceIqd: 0, minBalanceIqd: 1 }), true);
  assert.equal(isWalletRideSuspended({ balanceIqd: -5, minBalanceIqd: 1 }), true);
  assert.equal(isWalletRideSuspended({ balanceIqd: 1, minBalanceIqd: 1 }), false);
});

test("blocked status is suspended even with residual balance", () => {
  assert.equal(
    isWalletRideSuspended({
      balanceIqd: 50,
      minBalanceIqd: 1,
      walletStatus: "blocked",
    }),
    true,
  );
});

test("notifies once when entering suspension", () => {
  const decision = evaluateRideSuspendTransition({
    previousBalanceIqd: 500,
    nextBalanceIqd: 0,
    minBalanceIqd: 1,
    previousWalletStatus: "low",
    nextWalletStatus: "blocked",
  });
  assert.deepEqual(decision, {
    shouldNotifySuspend: true,
    clearSuspendLatch: false,
  });
});

test("does not re-notify while already suspended", () => {
  const decision = evaluateRideSuspendTransition({
    previousBalanceIqd: 0,
    nextBalanceIqd: 0,
    minBalanceIqd: 1,
    previousWalletStatus: "blocked",
    nextWalletStatus: "blocked",
    suspendNotified: true,
  });
  assert.equal(decision.shouldNotifySuspend, false);
});

test("clears latch when balance becomes positive again", () => {
  const decision = evaluateRideSuspendTransition({
    previousBalanceIqd: 0,
    nextBalanceIqd: 3000,
    minBalanceIqd: 1,
    previousWalletStatus: "blocked",
    nextWalletStatus: "active",
    suspendNotified: true,
  });
  assert.deepEqual(decision, {
    shouldNotifySuspend: false,
    clearSuspendLatch: true,
  });
});

test("suspend copy is bilingual", () => {
  assert.match(walletRideSuspendCopy("ar").title, /إيقاف/);
  assert.match(walletRideSuspendCopy("en").body, /insufficient/i);
});
