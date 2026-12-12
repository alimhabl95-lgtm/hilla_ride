// Run explicitly under `firebase emulators:exec --only firestore` with a demo
// project. The ordinary Node suite does not require Java or a server.
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
const { createReferralProgramme } = require("./referrals");
const { createRidesModule } = require("./rides");
const { DEFAULT_CONFIG } = require("./referral_math");

const projectId = "demo-hello-tuktuk-referral";
assert.match(process.env.FIRESTORE_EMULATOR_HOST || "", /^(?:127\.0\.0\.1|localhost):\d+$/);
const app = admin.initializeApp({ projectId });
const db = admin.firestore();
const functions = {
  https: {
    onCall: (handler) => handler,
    HttpsError: class extends Error {
      constructor(code, message) { super(message); this.code = code; }
    },
  },
  firestore: { document: () => ({ onWrite: (handler) => handler }) },
  logger: { warn() {}, info() {} },
};

async function main() {
  const now = Date.now();
  const customerId = "emulator_customer";
  const driverId = "emulator_driver";
  const rewardId = "emulator_reward";
  const rideId = "emulator_ride";
  const settings = db.doc("customerReferralProgramme/settings");
  const customer = db.doc(`users/${customerId}`);
  const driver = db.doc(`drivers/${driverId}`);
  const reward = db.doc(`customerReferralMembers/${customerId}/rewards/${rewardId}`);
  const ride = db.doc(`rides/${rideId}`);
  const programme = createReferralProgramme({
    admin, functions, clock: () => now,
    assertAdminPermission: async (context) => {
      if (context.auth?.uid !== "emulator_admin") throw Error("not admin");
    },
  });
  const runtime = createRidesModule({
    admin, functions, referrals: programme,
    referralWalletConfig: async () => ({ minBalanceIqd: 1, lowBalanceWarningIqd: 2000 }),
  });
  await Promise.all([
    settings.set({ config: { ...DEFAULT_CONFIG, enabled: true,
      dailyBudgetIqd: 1500, weeklyBudgetIqd: 1500, monthlyBudgetIqd: 1500 } }),
    customer.set({ role: "customer" }),
    driver.set({ walletBalanceIqd: 1000, walletStatus: "active", outstandingPlatformCommissionIqd: 90 }),
    reward.set({
      terms: DEFAULT_CONFIG.referredReward,
      remainingRides: 1, reservedRides: 0,
      eligibleDistrictIds: [], eligibleSubDistrictIds: [],
      expiresAt: admin.firestore.Timestamp.fromMillis(now + 60000),
    }),
  ]);
  const request = {
    customerId, rewardId, districtId: "hashimiya", subDistrictId: "shumali",
    originalFareIqd: 3000, fareAmountIqd: 1500, fingerprint: "demo",
  };
  await db.runTransaction(async (tx) => {
    const reservation = await programme.readReservation(tx, { rideId, ...request });
    reservation.write();
    tx.create(ride, {
      ...request, driverId, commissionPercent: 10, referralVersion: 1,
      referralSettlement: "reserved", referralDiscountIqd: 1500,
      referralRewardId: rewardId, status: "awaitingCashPayment",
      startedAt: admin.firestore.Timestamp.fromMillis(now - 600000),
      endedAt: admin.firestore.Timestamp.fromMillis(now - 1000),
    });
  });
  await assert.rejects(() => db.runTransaction(async (tx) => {
    await programme.readReservation(tx, { rideId: "over_budget", ...request });
  }), /referral_reward_unavailable|referral_budget_exhausted/);
  // An active, authorized commitment still settles if an admin pauses new rides.
  await settings.update({ "config.enabled": false });
  const input = { rideId };
  await Promise.all(Array.from({ length: 3 }, () =>
    runtime.confirmCashCollected(input, { auth: { uid: driverId } })));

  const finished = (await ride.get()).data();
  assert.equal(finished.status, "completed");
  assert.equal(finished.platformCommissionIqd, 300);
  assert.equal(finished.driverEarningsIqd, 2700);
  const posted = (await driver.get()).data();
  assert.equal(posted.walletBalanceIqd, 2200);
  assert.equal(posted.outstandingPlatformCommissionIqd, 90);
  assert.equal((await reward.get()).get("remainingRides"), 0);
  const ledger = await db.collection("walletLedger").where("rideId", "==", rideId).get();
  assert.deepEqual(ledger.docs.map((row) => row.get("amountIqd")).sort((a, b) => a - b), [-300, 1500]);
  const report = await programme.adminGetReferralProgramme({}, { auth: { uid: "emulator_admin" } });
  assert.equal(report.stats.liabilities.redeemedRewards, 1);
  assert.equal(report.stats.liabilities.reservedIqd, 0);
  assert.equal(report.stats.totals.totalDriverCompensationIqd, 1500);
  console.log("Referral Firestore emulator: 3 duplicate/concurrent calls, 1 compensation credit, 1 gross-fare commission, 2,700 IQD net.");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
}).finally(() => app.delete());
