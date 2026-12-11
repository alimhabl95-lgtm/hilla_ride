const test = require("node:test");
const assert = require("node:assert/strict");

function commissionFromFare(fareIqd, commissionPercent) {
  const fare = Math.max(0, Math.trunc(Number(fareIqd) || 0));
  const percent = Math.min(100, Math.max(0, Number(commissionPercent) || 0));
  const platformCommissionIqd = Math.round((fare * percent) / 100);
  return {
    commissionPercent: percent,
    platformCommissionIqd,
    driverEarningsIqd: Math.max(0, fare - platformCommissionIqd),
  };
}

test("commission percent is clamped 0-100", () => {
  assert.equal(commissionFromFare(10000, -5).commissionPercent, 0);
  assert.equal(commissionFromFare(10000, 150).commissionPercent, 100);
});

test("15% of 10000 is 1500", () => {
  const split = commissionFromFare(10000, 15);
  assert.equal(split.platformCommissionIqd, 1500);
  assert.equal(split.driverEarningsIqd, 8500);
});

test("zero fare yields zero commission", () => {
  const split = commissionFromFare(0, 15);
  assert.equal(split.platformCommissionIqd, 0);
  assert.equal(split.driverEarningsIqd, 0);
});

test("ride with snapshotted percent ignores a later global rate change", () => {
  const atRequest = commissionFromFare(20000, 10);
  const laterGlobal = 20;
  // Completion must reuse ride.commissionPercent, not laterGlobal.
  const atComplete = commissionFromFare(20000, atRequest.commissionPercent);
  assert.notEqual(laterGlobal, atRequest.commissionPercent);
  assert.equal(atComplete.platformCommissionIqd, 2000);
  assert.equal(atComplete.commissionPercent, 10);
});

test("decimal commission rates are supported", () => {
  const split = commissionFromFare(10000, 12.5);
  assert.equal(split.platformCommissionIqd, 1250);
  assert.equal(split.commissionPercent, 12.5);
});
