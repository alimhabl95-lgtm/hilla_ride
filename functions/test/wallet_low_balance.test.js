const test = require("node:test");
const assert = require("node:assert/strict");
const {
  evaluateLowBalanceAlert,
  walletLowBalanceCopy,
  utcDayKey,
} = require("../wallet_low_balance");

const day = (iso) => new Date(`${iso}T12:00:00.000Z`);

test("notifies when balance is at/below threshold and not yet notified today", () => {
  const decision = evaluateLowBalanceAlert({
    nextBalanceIqd: 2000,
    thresholdIqd: 2000,
    lastNotifiedDay: null,
    now: day("2026-12-10"),
  });
  assert.deepEqual(decision, {
    clearAlert: false,
    shouldNotify: true,
    notifiedDay: "2026-12-10",
  });
});

test("prevents duplicate notifications on the same UTC day", () => {
  const decision = evaluateLowBalanceAlert({
    nextBalanceIqd: 500,
    thresholdIqd: 2000,
    lastNotifiedDay: "2026-12-10",
    now: day("2026-12-10"),
  });
  assert.deepEqual(decision, {
    clearAlert: false,
    shouldNotify: false,
    notifiedDay: "2026-12-10",
  });
});

test("allows another notification the next UTC day while still low", () => {
  const decision = evaluateLowBalanceAlert({
    nextBalanceIqd: 500,
    thresholdIqd: 2000,
    lastNotifiedDay: "2026-12-09",
    now: day("2026-12-10"),
  });
  assert.equal(decision.shouldNotify, true);
  assert.equal(decision.notifiedDay, "2026-12-10");
});

test("stops and clears when balance rises above threshold", () => {
  const decision = evaluateLowBalanceAlert({
    nextBalanceIqd: 2500,
    thresholdIqd: 2000,
    lastNotifiedDay: "2026-12-10",
    now: day("2026-12-10"),
  });
  assert.deepEqual(decision, {
    clearAlert: true,
    shouldNotify: false,
    notifiedDay: null,
  });
});

test("utcDayKey is YYYY-MM-DD", () => {
  assert.equal(utcDayKey(day("2026-12-10")), "2026-12-10");
});

test("driver copy stays bilingual", () => {
  const ar = walletLowBalanceCopy({
    locale: "ar",
    balanceIqd: 1500,
    thresholdIqd: 2000,
  });
  assert.match(ar.title, /منخفض/);
  const en = walletLowBalanceCopy({
    locale: "en",
    balanceIqd: 1500,
    thresholdIqd: 2000,
  });
  assert.match(en.body, /1500/);
});
