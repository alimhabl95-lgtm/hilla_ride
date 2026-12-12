const test = require("node:test");
const assert = require("node:assert/strict");
const { createReferralProgramme } = require("../referrals");
const { createRidesModule } = require("../rides");
const { createRewardsModule } = require("../rewards");
const { DEFAULT_CONFIG, normalizeConfig, budgetPeriods, discountFor } = require("../referral_math");

const start = Date.parse("2026-12-06T20:55:00Z");
const day = 86400000;
const context = (uid) => ({ auth: { uid } });

// Snapshot-isolated emulator double with optimistic retry and read-before-write
// enforcement. Callback writes are buffered and discarded on conflict/failure.
function fixture() {
  let now = start;
  let serial = 0;
  let generated = 0;
  let store = new Map();
  const identities = new Map();
  const firebase = {
    https: {
      onCall: (handler) => handler,
      HttpsError: class extends Error {
        constructor(code, message) { super(message); this.code = code; }
      },
    },
    firestore: { document: () => ({ onWrite: (handler) => handler }) },
    logger: { warn() {}, info() {} },
  };
  class Ref {
    constructor(path) { this.path = path; this.id = path.split("/").at(-1); }
    get parent() { return new Query(this.path.split("/").slice(0, -1).join("/")); }
    collection(name) { return new Query(`${this.path}/${name}`); }
    async get() { return snapshot(this, store.get(this.path)); }
    async set(data, opts) { await db.runTransaction((tx) => tx.set(this, data, opts)); }
  }
  class Query {
    constructor(path, filters = [], max = Infinity, order = null, after = null, group = false) {
      this.path = path; this.filters = filters; this.max = max; this.order = order;
      this.after = after; this.group = group;
    }
    get id() { return this.path.split("/").at(-1); }
    get parent() {
      return this.path.includes("/") ? new Ref(this.path.split("/").slice(0, -1).join("/")) : null;
    }
    doc(id = `auto${++generated}`) { return new Ref(`${this.path}/${id}`); }
    where(field, op, value) { return new Query(this.path, [...this.filters, { field, op, value }], this.max, this.order); }
    limit(max) { return new Query(this.path, this.filters, max, this.order, this.after, this.group); }
    orderBy(field, dir) { return new Query(this.path, this.filters, this.max, { field, dir }, this.after, this.group); }
    startAfter(doc) { return new Query(this.path, this.filters, this.max, this.order, doc.id, this.group); }
    select() { return this; }
    read(view) {
      const docs = [...view].filter(([key, data]) => (this.group
        ? key.split("/").at(-2) === this.path
        : key.startsWith(`${this.path}/`) && !key.slice(this.path.length + 1).includes("/")) &&
        this.filters.every(({ field, op, value }) =>
          op === "in" ? value.includes(data[field]) : data[field] === value))
        .map(([key, data]) => snapshot(new Ref(key), data));
      if (this.order) docs.sort((a, b) => (a.get(this.order.field) - b.get(this.order.field)) *
        (this.order.dir === "desc" ? -1 : 1));
      const offset = this.after ? docs.findIndex((doc) => doc.id === this.after) + 1 : 0;
      const sliced = docs.slice(offset, offset + this.max);
      return { docs: sliced, empty: !sliced.length, size: sliced.length, forEach: (fn) => sliced.forEach(fn) };
    }
    async get() { return this.read(store); }
    async add(data) { return this.doc().set(data); }
  }
  function snapshot(ref, value) {
    return { ref, id: ref.id, exists: value !== undefined, data: () => value && structuredClone(value),
      get: (name) => structuredClone(value?.[name]) };
  }
  function merge(previous, values) {
    const result = { ...previous };
    for (const [field, value] of Object.entries(values)) {
      if (value?.op === "increment") result[field] = (result[field] || 0) + value.by;
      else if (value?.op === "timestamp") result[field] = now;
      else if (value?.op === "delete") delete result[field];
      else result[field] = structuredClone(value);
    }
    return result;
  }
  const db = {
    collection: (name) => new Query(name),
    collectionGroup: (name) => new Query(name, [], Infinity, null, null, true),
    async runTransaction(handler) {
      for (let attempt = 0; attempt < 30; attempt++) {
        const view = store;
        const version = serial;
        const writes = [];
        const tx = {
          async get(ref) {
            assert.equal(writes.length, 0, "transaction read after write");
            return ref instanceof Query ? ref.read(view) : snapshot(ref, view.get(ref.path));
          },
          create(ref, data) { writes.push({ kind: "create", ref, data }); },
          set(ref, data, opts) { writes.push({ kind: opts?.merge ? "merge" : "set", ref, data }); },
          update(ref, data) { writes.push({ kind: "update", ref, data }); },
        };
        let result;
        try {
          result = await handler(tx);
        } catch (error) {
          if (serial !== version) continue;
          throw error;
        }
        if (serial !== version) continue;
        if (!writes.length) return result;
        const fresh = new Map(store);
        for (const { kind, ref, data } of writes) {
          if (kind === "create") assert(!fresh.has(ref.path));
          if (kind === "update") assert(fresh.has(ref.path));
          fresh.set(ref.path, merge(["update", "merge"].includes(kind) ? fresh.get(ref.path) : {}, data));
        }
        serial++;
        store = fresh;
        return result;
      }
      throw new Error("Too many retries");
    },
  };
  const admin = {
    firestore: Object.assign(() => db, {
      Timestamp: { fromMillis: (value) => value, now: () => ({ toMillis: () => now }) },
      FieldValue: {
        increment: (by) => ({ op: "increment", by }),
        serverTimestamp: () => ({ op: "timestamp" }),
        delete: () => ({ op: "delete" }),
      },
    }),
    auth: () => ({ getUser: async (uid) => {
      if (!identities.has(uid)) throw Object.assign(new Error("not found"), { code: "auth/user-not-found" });
      return identities.get(uid);
    } }),
  };
  const authorize = async (ctx) => {
    if (ctx.auth?.uid !== "manager") throw new Error("forbidden");
  };
  const programme = createReferralProgramme({
    admin, functions: firebase, assertAdminPermission: authorize, clock: () => now,
  });
  const rideModule = createRidesModule({
    admin, functions: firebase, assertAdminPermissionAny: authorize, referrals: programme,
    rewardsRuntime: { mod: createRewardsModule({ admin, functions: firebase }) },
    referralWalletConfig: async () => ({ minBalanceIqd: 1, lowBalanceWarningIqd: 2000 }),
  });
  return {
    admin, db, programme, rideModule, identities,
    setTime: (value) => { now = value; }, time: () => now,
    put(path, data) { serial++; store = new Map(store).set(path, structuredClone(data)); },
    get: (path) => store.get(path),
    remove(path) { serial++; store = new Map(store); store.delete(path); },
    prefix: (prefix) => [...store].filter(([key]) => key.startsWith(prefix)),
    addCustomer(uid, number, createdAt = start - 60 * 60 * 1000, extra = {}) {
      this.put(`users/${uid}`, { role: "customer", ...extra });
      identities.set(uid, { email: `${number}@hello-tiktok.app`, metadata: { creationTime: new Date(createdAt).toISOString() } });
    },
    async enable(config = {}) {
      await programme.adminSaveReferralProgramme({
        config: { enabled: true, dailyBudgetIqd: null, weeklyBudgetIqd: null, monthlyBudgetIqd: null, ...config },
      }, context("manager"));
    },
    addReward(uid, rewardId = "reward", extra = {}) {
      this.put(`customerReferralMembers/${uid}/rewards/${rewardId}`, {
        terms: DEFAULT_CONFIG.referredReward, remainingRides: 1, reservedRides: 0,
        expiresAt: start + day, eligibleDistrictIds: [], eligibleSubDistrictIds: [], ...extra,
      });
    },
    async reserve(rideId, customerId, rewardId = "reward", status = "awaitingCashPayment") {
      const rideRef = db.collection("rides").doc(rideId);
      const driverId = status === "awaitingCashPayment" ? "driver" : "";
      return db.runTransaction(async (tx) => {
        const plan = await programme.readReservation(tx, {
          rideId, customerId, rewardId, districtId: "district", subDistrictId: "sub",
          originalFareIqd: 3000, fareAmountIqd: 1500, fingerprint: rideId,
        });
        plan.write();
        tx.create(rideRef, {
          customerId, driverId, status, commissionPercent: 10, referralVersion: 1,
          referralRewardId: rewardId, referralSettlement: "reserved", referralDiscountIqd: 1500,
          originalFareIqd: 3000, fareAmountIqd: 1500, districtId: "district", subDistrictId: "sub",
          startedAt: now - 60_000, endedAt: now,
        });
      });
    },
  };
}

test("disabled by default, config preview is read-only and strictly validates independent terms", async () => {
  const f = fixture();
  f.addCustomer("a", "9647700000001");
  assert.deepEqual(await f.programme.getReferralDashboard({}, context("a")), {
    enabled: false, code: "", invitedCount: 0, pendingCount: 0, successfulCount: 0, rewards: [], signupReferral: null,
  });
  assert.deepEqual(await f.programme.quoteReferralDiscount({ originalFareIqd: 3000 }, context("a")),
    { originalFareIqd: 3000, discountIqd: 0, finalFareIqd: 3000 });
  const result = await f.programme.adminSaveReferralProgramme({
    config: { enabled: true, referredReward: { type: "fixed", value: 1000 } }, previewOnly: true,
  }, context("manager"));
  assert.equal(result.preview.referredDiscountIqd, 1000);
  assert.equal(result.preview.referrerDiscountIqd, 1500);
  assert.equal(f.get("customerReferralProgramme/settings"), undefined);
  await assert.rejects(() => f.programme.adminSaveReferralProgramme({ config: {} }, context("a")), /forbidden/);
  assert.throws(() => normalizeConfig({ referredReward: { value: 101 } }), /referredReward.value/);
  assert.throws(() => normalizeConfig({ dailyBudgetIqd: "1000" }), /dailyBudgetIqd/);
  assert.equal(discountFor({ type: "percent", value: 90, maxDiscountIqd: 500 }, 3000), 500);
});

test("Baghdad budgets roll at midnight and use Monday weeks across month boundaries", () => {
  assert.deepEqual(budgetPeriods(new Date("2026-11-30T20:59:59Z")), {
    dailyBudgetIqd: "day_2026-11-30", weeklyBudgetIqd: "week_2026-11-30", monthlyBudgetIqd: "month_2026-11",
  });
  assert.deepEqual(budgetPeriods(new Date("2026-11-30T21:00:00Z")), {
    dailyBudgetIqd: "day_2026-12-01", weeklyBudgetIqd: "week_2026-11-30", monthlyBudgetIqd: "month_2026-12",
  });
  assert.equal(budgetPeriods(new Date("2026-12-06T21:00:00Z")).weeklyBudgetIqd, "week_2026-12-07");
});

test("signup retries are idempotent and only two eligible distinct rides award the terms", async () => {
  const f = fixture();
  const inviter = context("inviter");
  const referred = context("referred");
  f.addCustomer("inviter", "9647700000001", start - 2 * day);
  f.addCustomer("referred", "9647700000002");
  f.addCustomer("old", "9647700000003", start - 1.5 * day);
  f.addCustomer("reuse", "9647700000002");
  f.addCustomer("other", "9647700000004");
  f.put("drivers/driver", { approvalStatus: "approved" });
  f.put("drivers/fake", { approvalStatus: "approved", isFakeDriver: true });
  f.put("drivers/unaudited", { approvalStatus: "approved" });
  f.put("adminAuditLogs/approval", {
    entityId: "driver", entityType: "driver", action: "driver.approved", createdAt: start - day,
  });
  await f.enable({ eligibleDistrictIds: ["district"], eligibleSubDistrictIds: ["sub"], maxRewardedReferrals: 1,
    referredReward: { type: "fixed", value: 700, discountedRides: 2 } });
  const { code } = await f.programme.getReferralDashboard({}, inviter);
  await assert.rejects(() => f.programme.registerReferral({ code }, inviter), /referral_self/);
  await assert.rejects(() => f.programme.registerReferral({ code }, context("old")), /signup_only/);
  await Promise.all([f.programme.registerReferral({ code }, referred), f.programme.registerReferral({ code }, referred)]);
  await assert.rejects(() => f.programme.registerReferral({ code }, context("reuse")), /identity_already_used/);
  await f.programme.registerReferral({ code }, context("other"));
  f.setTime(start + 3000);
  function putRide(customerId, id, fields = {}) {
    f.put(`rides/${id}`, {
      customerId, driverId: "driver", status: "completed", paymentMethod: "cash", earningsApplied: true,
      cashCollectedByDriver: true, eligible: true, fareAmountIqd: 3000, districtId: "district", subDistrictId: "sub",
      createdAt: start + 1, startedAt: start + 2, endedAt: start + 3, completedAt: start + 4, ...fields,
    });
  }
  putRide("referred", "fake", { driverId: "fake" });
  putRide("referred", "unaudited", { driverId: "unaudited" });
  putRide("referred", "cancelled", { status: "cancelled" });
  putRide("referred", "outside", { subDistrictId: "elsewhere" });
  putRide("referred", "free", { loyaltyFreeRide: true, fareAmountIqd: 0 });
  putRide("referred", "original", { createdAt: start - 1 });
  for (const id of ["fake", "unaudited", "cancelled", "outside", "free", "original"]) {
    await f.programme.earnForRide(id, "referred");
  }
  assert.equal(f.get("customerReferralInvites/referred").completedRides, 0);
  putRide("referred", "one");
  await Promise.all([f.programme.earnForRide("one", "referred"), f.programme.earnForRide("one", "referred")]);
  assert.equal(f.get("customerReferralInvites/referred").completedRides, 1);
  putRide("referred", "two");
  putRide("referred", "three");
  await Promise.all([f.programme.earnForRide("two", "referred"), f.programme.earnForRide("three", "referred")]);
  await f.programme.adminSaveReferralProgramme({ config: { referredReward: { value: 1000 } } }, context("manager"));
  const dashboard = await f.programme.getReferralDashboard({}, referred);
  assert.equal(dashboard.rewards.length, 1);
  assert.equal(dashboard.rewards[0].value, 700);
  assert.equal(dashboard.rewards[0].remainingRides, 2);
  assert.equal(dashboard.signupReferral.completedRides, 2);
  putRide("other", "other1");
  putRide("other", "other2");
  await Promise.all([f.programme.earnForRide("other1", "other"), f.programme.earnForRide("other2", "other")]);
  assert.equal(f.get("customerReferralInvites/other").status, "capped");
  const inviterStats = await f.programme.getReferralDashboard({}, inviter);
  assert.equal(inviterStats.successfulCount, 1);
  assert.equal(inviterStats.pendingCount, 0);
  assert.equal(inviterStats.invitedCount, 2);
});

test("simultaneous budget reservations do not overspend; cancellation and deletion release once", async () => {
  const f = fixture();
  await f.enable({ dailyBudgetIqd: 1500, weeklyBudgetIqd: 1500, monthlyBudgetIqd: 1500 });
  for (const [uid, phone] of [["a", "9647700000001"], ["b", "9647700000002"]]) {
    f.addCustomer(uid, phone);
    f.addReward(uid);
  }
  const results = await Promise.allSettled([f.reserve("aRide", "a", "reward", "searching"),
    f.reserve("bRide", "b", "reward", "searching")]);
  assert.equal(results.filter((item) => item.status === "fulfilled").length, 1);
  assert.match(results.find((item) => item.status === "rejected").reason.message, /budget_exhausted/);
  const uid = results[0].status === "fulfilled" ? "a" : "b";
  await Promise.all([f.rideModule.cancelRide({ rideId: `${uid}Ride` }, context(uid)),
    f.rideModule.cancelRide({ rideId: `${uid}Ride` }, context(uid))]);
  for (const [, budget] of f.prefix("customerReferralBudgets/")) assert.equal(budget.reservedIqd, 0);
  assert.equal(f.get(`customerReferralMembers/${uid}/rewards/reward`).remainingRides, 1);
  await f.reserve("delete", uid, "reward", "searching");
  f.remove("rides/delete");
  await Promise.all([f.programme.releaseCancelledOrDeleted("delete"), f.programme.releaseCancelledOrDeleted("delete")]);
  for (const [, budget] of f.prefix("customerReferralBudgets/")) assert.equal(budget.reservedIqd, 0);
});

test("referral booking revalidates the quote, replays a stable request and cannot stack or double-book", async () => {
  const f = fixture();
  const customer = context("customer");
  f.addCustomer("customer", "9647700000001");
  f.addReward("customer", "reward", { remainingRides: 2, eligibleDistrictIds: ["district"], eligibleSubDistrictIds: ["sub"] });
  f.put("serviceCountries/iq", { status: "active" });
  f.put("serviceDistricts/district", { status: "active" });
  f.put("serviceSubDistricts/sub", {
    status: "active", districtId: "district", countryId: "iq", latitude: 33.3152,
    longitude: 44.3661, searchRadiusKm: 10,
  });
  await f.enable();
  const route = {
    pickupLabel: "Pickup", destinationLabel: "Drop-off", pickupLat: 33.3152, pickupLng: 44.3661,
    destinationLat: 33.337, destinationLng: 44.3661, districtId: "district", subDistrictId: "sub",
    customerLat: 33.3152, customerLng: 44.3661, customerAccuracyM: 25, customerLocationAt: Date.now(),
    distanceKm: 2.5,
  };
  const quote = await f.programme.quoteReferralDiscount({ ...route, originalFareIqd: 3000 }, customer);
  assert.deepEqual(quote, { rewardId: "reward", originalFareIqd: 3000, discountIqd: 1500, finalFareIqd: 1500 });
  assert.equal((await f.programme.quoteReferralDiscount({
    ...route, originalFareIqd: 3000, districtId: "other",
  }, customer)).discountIqd, 0);
  const input = {
    ...route, originalFareIqd: quote.originalFareIqd, fareAmountIqd: quote.finalFareIqd,
    referralRewardId: quote.rewardId, requestId: "same-attempt",
  };
  await assert.rejects(() => f.rideModule.createReferralRide({ ...input, promoCode: "EXISTING" }, customer), /cannot_stack/);
  await assert.rejects(() => f.rideModule.createReferralRide({ ...input, districtId: "other" }, customer), /area_mismatch/);
  await assert.rejects(() => f.rideModule.createReferralRide({
    ...input, originalFareIqd: 2000, fareAmountIqd: 1000,
  }, customer), /invalid_fare/);
  await assert.rejects(() => f.rideModule.createReferralRide({
    ...input, fareAmountIqd: 1000,
  }, customer), /quote_changed/);
  const [first, retry] = await Promise.all([
    f.rideModule.createReferralRide(input, customer), f.rideModule.createReferralRide(input, customer),
  ]);
  assert.deepEqual(first, retry);
  assert.equal(f.prefix("customerReferralBookings/").length, 1);
  assert.equal(f.get("customerReferralMembers/customer/rewards/reward").reservedRides, 1);
  await assert.rejects(() => f.rideModule.createReferralRide({
    ...input, requestId: "new-attempt",
  }, customer), /active_ride_exists/);
  await assert.rejects(() => f.rideModule.createReferralRide({
    ...input, destinationLabel: "Different",
  }, customer), /request_id_reused/);
});

test("cash settlement races with repeat/admin calls and still posts gross commission and one credit", async () => {
  const f = fixture();
  f.addCustomer("customer", "9647700000001", start - 2 * day, { walletBalanceIqd: 75 });
  f.put("drivers/driver", { walletBalanceIqd: 1000, outstandingPlatformCommissionIqd: 99 });
  f.addReward("customer");
  await f.enable({ dailyBudgetIqd: 1500, weeklyBudgetIqd: 1500, monthlyBudgetIqd: 1500 });
  await f.reserve("ride", "customer");
  f.setTime(start + day);
  await f.programme.adminSaveReferralProgramme({ config: { enabled: false, dailyBudgetIqd: 0 } }, context("manager"));
  const input = { rideId: "ride" };
  await Promise.all([f.rideModule.confirmCashCollected(input, context("driver")),
    f.rideModule.confirmCashCollected(input, context("driver")), f.rideModule.applyPendingRideEarnings(input, context("manager"))]);
  const ride = f.get("rides/ride");
  assert.equal(ride.status, "completed");
  assert.equal(ride.fareAmountIqd, 1500);
  assert.equal(ride.platformCommissionIqd, 300);
  assert.equal(ride.driverEarningsIqd, 2700);
  assert.equal(ride.walletCommissionChargedIqd, 300);
  assert.equal(ride.referralCompensationIqd, 1500);
  const driver = f.get("drivers/driver");
  assert.equal(driver.walletBalanceIqd, 2200);
  assert.equal(driver.outstandingPlatformCommissionIqd, 99);
  assert.equal(driver.completedRidesCount, 1);
  assert.equal(f.get("users/customer").walletBalanceIqd, 75);
  assert.equal(f.get("users/customer").completedRidesCount, 1);
  assert.deepEqual(f.prefix("walletLedger/").map(([, item]) => item.amountIqd).sort((a, b) => a - b), [-300, 1500]);
  for (const [, budget] of f.prefix("customerReferralBudgets/")) {
    assert.equal(budget.reservedIqd, 0);
    assert.equal(budget.spentIqd, 1500);
  }
  assert.equal(f.get("customerReferralMembers/customer/rewards/reward").remainingRides, 0);
  const credit = f.get("walletLedger/idem_REFERRAL-COMP-ride");
  assert.deepEqual(credit.referralCompensation, {
    originalFareIqd: 3000, customerPaymentIqd: 1500, discountIqd: 1500,
    compensationIqd: 1500, commissionIqd: 300, netDriverEarningsIqd: 2700,
  });
  const report = await f.programme.adminGetReferralProgramme({}, context("manager"));
  assert.equal(report.stats.liabilities.redeemedRewards, 1);
  assert.equal(report.stats.liabilities.reservedIqd, 0);
  assert.equal(report.stats.totals.totalDriverCompensationIqd, 1500);
  assert.equal(report.transactions.find((t) => t.type === "redeemed").netDriverEarningsIqd, 2700);
});

test("settlement history pages without losing or repeating transaction rows", async () => {
  const f = fixture();
  for (let i = 1; i <= 55; i++) {
    f.put(`customerReferralTransactions/row_${i}`, { createdAt: start + i, type: "test" });
  }
  const page = await f.programme.adminGetReferralProgramme({}, context("manager"));
  assert.equal(page.transactions.length, 50);
  assert.equal(page.nextTransactionId, "row_6");
  const rest = await f.programme.adminGetReferralProgramme({ afterId: page.nextTransactionId }, context("manager"));
  assert.deepEqual(rest.transactions.map(({ id }) => id), ["row_5", "row_4", "row_3", "row_2", "row_1"]);
  assert.equal(rest.nextTransactionId, null);
});

test("referral ride acceptance requires server-audited driver approval", async () => {
  const f = fixture();
  f.addCustomer("customer", "9647700000001");
  f.addReward("customer");
  f.put("drivers/driver", {
    walletBalanceIqd: 1000, approvalStatus: "approved", assignedDistrictId: "district", assignedSubDistrictId: "sub",
  });
  await f.enable();
  await f.reserve("ride", "customer", "reward", "searching");
  await assert.rejects(() => f.rideModule.acceptRide({ rideId: "ride" }, context("driver")), /referral_driver_ineligible/);
  f.put("adminAuditLogs/approval", {
    entityId: "driver", entityType: "driver", action: "driver.created", createdAt: start - day,
  });
  await f.rideModule.acceptRide({ rideId: "ride" }, context("driver"));
  assert.equal(f.get("rides/ride").status, "accepted");
});

test("failed settlement makes no partial write; legacy driver confirmation still uses cash fare", async () => {
  const f = fixture();
  f.addCustomer("customer", "9647700000001");
  f.addReward("customer");
  await f.enable();
  await f.reserve("ride", "customer");
  await assert.rejects(() => f.rideModule.confirmCashCollected({ rideId: "ride" }, context("driver")), /driver_missing/);
  assert.equal(f.get("rides/ride").status, "awaitingCashPayment");
  assert.equal(f.prefix("walletLedger/").length, 0);
  assert.equal(f.get("customerReferralBookings/ride").state, "reserved");
  f.put("drivers/driver", { walletBalanceIqd: 1000 });
  f.put("rides/legacy", {
    customerId: "customer", driverId: "driver", status: "awaitingCashPayment", commissionPercent: 10,
    originalFareIqd: 3000, fareAmountIqd: 1500, promoCode: "EXISTING", promoDiscountIqd: 1500,
  });
  await f.rideModule.confirmCashCollected({ rideId: "legacy" }, context("driver"));
  assert.equal(f.get("rides/legacy").platformCommissionIqd, 150);
  assert.equal(f.get("users/customer").promoRidesUsed, 1);
  assert.equal(f.prefix("walletLedger/").length, 0); // Legacy trigger owns its debit.
});

test("referral settlement honors and consumes a driver commission benefit once", async () => {
  const f = fixture();
  f.addCustomer("customer", "9647700000001");
  f.addReward("customer");
  f.put("drivers/driver", { walletBalanceIqd: 1000 });
  f.put("drivers/driver/activeRewards/free", {
    status: "active", type: "free_trips", freeTripsRemaining: 2, promotionId: "driverPromo",
  });
  await f.enable();
  await f.reserve("ride", "customer");
  await Promise.all([
    f.rideModule.confirmCashCollected({ rideId: "ride" }, context("driver")),
    f.rideModule.confirmCashCollected({ rideId: "ride" }, context("driver")),
  ]);
  assert.equal(f.get("rides/ride").platformCommissionIqd, 300);
  assert.equal(f.get("rides/ride").walletCommissionChargedIqd, 0);
  assert.equal(f.get("rides/ride").referralCommissionPromotionId, "driverPromo");
  assert.equal(f.get("drivers/driver/activeRewards/free").freeTripsRemaining, 1);
  assert.equal(f.get("drivers/driver").walletBalanceIqd, 2500);
  assert.deepEqual(f.prefix("walletLedger/").map(([, item]) => item.amountIqd), [1500]);
});
