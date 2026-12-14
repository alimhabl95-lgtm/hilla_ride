const test = require("node:test");
const assert = require("node:assert");
const {
  sanitizePromotion,
  sanitizeRules,
  promotionIsLive,
  profileEligible,
  evaluateTrip,
  rideRewardReached,
  DEFAULT_RULES,
} = require("../promotions");

const minutesAgo = (m) => new Date(Date.now() - m * 60000);

const goodRide = (overrides = {}) => ({
  customerId: "c1",
  driverId: "d1",
  distanceKm: 2.4,
  startedAt: minutesAgo(12),
  endedAt: minutesAgo(1),
  fareAmountIqd: 2000,
  ...overrides,
});

test("a normal ride qualifies", () => {
  const r = evaluateTrip({ ride: goodRide(), rules: DEFAULT_RULES });
  assert.deepStrictEqual(r, { qualified: true, reasons: [] });
});

test("short, quick, repeated or self rides are flagged", () => {
  const rules = DEFAULT_RULES;
  assert.deepStrictEqual(
    evaluateTrip({ ride: goodRide({ distanceKm: 0.1 }), rules }).reasons,
    ["short_distance"],
  );
  assert.deepStrictEqual(
    evaluateTrip({ ride: goodRide({ startedAt: minutesAgo(1.5), endedAt: minutesAgo(1) }), rules }).reasons,
    ["short_duration"],
  );
  assert.deepStrictEqual(
    evaluateTrip({ ride: goodRide(), rules, customerDay: { count: 10 } }).reasons,
    ["customer_daily_limit"],
  );
  assert.deepStrictEqual(
    evaluateTrip({ ride: goodRide(), rules, customerDay: { count: 1, pairs: { d1: 3 } } }).reasons,
    ["same_pair_limit"],
  );
  assert.deepStrictEqual(
    evaluateTrip({ ride: goodRide(), rules, customerPhone: "9647701", driverPhone: "9647701" }).reasons,
    ["same_phone"],
  );
  assert.ok(evaluateTrip({ ride: goodRide({ driverId: "c1" }), rules }).reasons.includes("self_ride"));
});

test("missing start time does not fail the duration check", () => {
  const r = evaluateTrip({ ride: goodRide({ startedAt: null }), rules: DEFAULT_RULES });
  assert.strictEqual(r.qualified, true);
});

test("disabled rules still block self rides and same phone", () => {
  const rules = sanitizeRules({ enabled: false });
  assert.strictEqual(evaluateTrip({ ride: goodRide({ distanceKm: 0 }), rules }).qualified, true);
  assert.strictEqual(
    evaluateTrip({ ride: goodRide(), rules, customerPhone: "1", driverPhone: "1" }).qualified,
    false,
  );
});

test("a missed free-ride multiple is still owed once", () => {
  const { freeRidesOwed, loyaltyCyclesOwed } = require("../promotions");
  const promo = { type: "free_ride_every_n", config: { ridesRequired: 3, repeats: true }, maxRewardsPerUser: 100 };
  assert.strictEqual(freeRidesOwed({ ...promo, windowRides: 2, rewardsCount: 0 }), 0);
  assert.strictEqual(freeRidesOwed({ ...promo, windowRides: 3, rewardsCount: 0 }), 1);
  assert.strictEqual(freeRidesOwed({ ...promo, windowRides: 4, rewardsCount: 0 }), 1);
  assert.strictEqual(freeRidesOwed({ ...promo, windowRides: 4, rewardsCount: 1 }), 0);
  assert.strictEqual(freeRidesOwed({ ...promo, windowRides: 6, rewardsCount: 1 }), 1);
  assert.strictEqual(loyaltyCyclesOwed(3, 3, true, 0), 1);
  assert.strictEqual(loyaltyCyclesOwed(4, 3, true, 1), 0);
  assert.strictEqual(loyaltyCyclesOwed(3, 3, true, 1), 0);
});

test("free ride every N rides repeats", () => {
  const cfg = { ridesRequired: 10 };
  const reached = (n) => rideRewardReached({ type: "free_ride_every_n", config: cfg, windowRides: n, rewardsInWindow: 0 });
  assert.strictEqual(reached(9), false);
  assert.strictEqual(reached(10), true);
  assert.strictEqual(reached(11), false);
  assert.strictEqual(reached(20), true);
});

test("monthly cash reward is granted once per month", () => {
  const cfg = { ridesRequired: 100, window: "month" };
  const reached = (n, r) => rideRewardReached({ type: "ride_count_cash", config: cfg, windowRides: n, rewardsInWindow: r });
  assert.strictEqual(reached(99, 0), false);
  assert.strictEqual(reached(100, 0), true);
  assert.strictEqual(reached(101, 1), false);
  assert.strictEqual(reached(200, 1), false);
});

test("only completed paid rides count toward a reward", () => {
  const { rideCountsTowardReward } = require("../promotions");
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 2500, status: "completed" }), true);
  assert.strictEqual(
    rideCountsTowardReward({
      fareAmountIqd: 2500,
      status: "completed",
      rewardApprovalStatus: "pending",
    }),
    false,
  );
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 2500, status: "cancelled" }), false);
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 2500, status: "inProgress" }), false);
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 0, loyaltyFreeRide: true, status: "completed" }), false);
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 2500, promoCode: "LOYALTY", status: "completed" }), false);
  assert.strictEqual(rideCountsTowardReward({ fareAmountIqd: 0, status: "completed" }), false);
});

test("banner copy shows remaining paid rides and a ready free ride", () => {
  const { rewardProgressCopy } = require("../promotions");
  const progress = rewardProgressCopy({ type: "free_ride_every_n", remaining: 7, target: 10 });
  assert.strictEqual(progress.titleAr, "باقيلك 7 مشاوير وتحصل على مشوار مجاني");
  const one = rewardProgressCopy({ type: "free_ride_every_n", remaining: 1, target: 10 });
  assert.strictEqual(one.titleAr, "باقيلك مشوار واحد وتحصل على مشوار مجاني");
  const ready = rewardProgressCopy({ type: "free_ride_every_n", remaining: 0, ready: true });
  assert.strictEqual(ready.titleAr, "مشوارك القادم مجاني");
  assert.strictEqual(ready.bodyAr, "احجز الآن مجاناً");
});

test("a recurring free-ride campaign restarts after the free ride is used", () => {
  const {
    restartRewardCycle,
    rewardGrantCap,
    driverFreeRideCompensationIqd,
  } = require("../promotions");
  const finished = restartRewardCycle({ windowRides: 7, target: 7 });
  assert.strictEqual(finished.windowRides, 0);
  assert.strictEqual(finished.remaining, 7);
  assert.strictEqual(finished.ready, false);
  const leftover = restartRewardCycle({ windowRides: 9, target: 7 });
  assert.strictEqual(leftover.windowRides, 2);
  assert.strictEqual(leftover.remaining, 5);

  assert.strictEqual(rewardGrantCap({ type: "free_ride_every_n", maxRewardsPerUser: 1, config: {} }), 1000);
  assert.strictEqual(rewardGrantCap({ type: "free_ride_every_n", maxRewardsPerUser: 4, config: { repeats: true } }), 4);
  assert.strictEqual(rewardGrantCap({ type: "free_ride_every_n", maxRewardsPerUser: 1, config: { repeats: false } }), 1);

  assert.strictEqual(driverFreeRideCompensationIqd({
    status: "completed",
    loyaltyFreeRide: true,
    originalFareIqd: 3500,
    fareAmountIqd: 0,
  }), 3500);
  assert.strictEqual(driverFreeRideCompensationIqd({
    status: "completed",
    loyaltyFreeRide: true,
    loyaltyCompensationIqd: 2500,
    originalFareIqd: 3500,
    fareAmountIqd: 0,
  }), 2500);
  assert.strictEqual(driverFreeRideCompensationIqd({
    status: "cancelled",
    loyaltyFreeRide: true,
    loyaltyCompensationIqd: 2500,
  }), 0);
  assert.strictEqual(driverFreeRideCompensationIqd({
    status: "cancelled",
    loyaltyFreeRide: true,
    originalFareIqd: 3500,
  }), 0);
  assert.strictEqual(driverFreeRideCompensationIqd({
    status: "completed",
    fareAmountIqd: 3500,
    originalFareIqd: 3500,
  }), 0);
});

test("sanitizePromotion validates each type", () => {
  const free = sanitizePromotion({
    audience: "customer",
    type: "free_ride_every_n",
    titleEn: "10 rides = 1 free",
    config: { ridesRequired: 10 },
  });
  assert.strictEqual(free.config.freeRides, 1);
  assert.strictEqual(free.status, "draft");
  assert.strictEqual(free.titleAr, "10 rides = 1 free");

  const cash = sanitizePromotion({
    audience: "customer",
    type: "ride_count_cash",
    titleAr: "١٠٠ مشوار",
    config: { ridesRequired: 100, amountIqd: 25000, window: "month" },
    budgetIqd: "500000",
    maxBeneficiaries: "",
  });
  assert.strictEqual(cash.budgetIqd, 500000);
  assert.strictEqual(cash.maxBeneficiaries, null);

  const fixed = sanitizePromotion({
    audience: "customer",
    type: "discount",
    titleEn: "1000 off",
    config: { discountKind: "fixed", amountIqd: 1000, ridesPerCustomer: 2, code: "save-1000" },
  });
  assert.strictEqual(fixed.config.discountPercent, 100);
  assert.strictEqual(fixed.config.maxDiscountIqd, 1000);
  assert.strictEqual(fixed.config.code, "SAVE-1000");
  assert.strictEqual(fixed.config.fundedBy, "driver");

  const exemption = sanitizePromotion({
    audience: "driver",
    type: "commission_discount",
    titleEn: "No commission",
    config: { mode: "trips", trips: 5 },
    targetMode: "selected",
    targetEntries: ["+9647700000000", " ", "+9647700000000"],
  });
  assert.strictEqual(exemption.config.discountPercent, 100);
  assert.deepStrictEqual(exemption.targetEntries, ["+9647700000000"]);

  assert.throws(() => sanitizePromotion({ audience: "driver", type: "discount", titleEn: "x" }));
  assert.throws(() => sanitizePromotion({ audience: "customer", type: "ride_count_cash", titleEn: "x", config: { ridesRequired: 5 } }));
  assert.throws(() => sanitizePromotion({ audience: "customer", type: "discount", titleEn: "x", config: { discountKind: "percent", discountPercent: 150, maxDiscountIqd: 1, ridesPerCustomer: 1 } }));
  assert.throws(() => sanitizePromotion({ audience: "customer", type: "discount", titleEn: "x", config: { discountKind: "fixed", amountIqd: 500, ridesPerCustomer: 1, code: "FREE3" } }));
  assert.throws(() => sanitizePromotion({ audience: "customer", type: "free_ride_every_n", titleEn: "x", config: { ridesRequired: 3 }, startAt: "2026-12-10", endAt: "2026-12-01" }));
});

test("customer homeAd is kept and driver promotions have none", () => {
  const customer = sanitizePromotion({
    audience: "customer",
    type: "free_ride_every_n",
    titleEn: "10 for 1",
    config: { ridesRequired: 10 },
    homeAd: {
      enabled: true,
      titleAr: "مشوار مجاني",
      bodyAr: "أكمل 10 مشاوير",
      titleEn: "",
      bodyEn: "",
    },
  });
  assert.strictEqual(customer.homeAd.enabled, true);
  assert.strictEqual(customer.homeAd.titleAr, "مشوار مجاني");

  const driver = sanitizePromotion({
    audience: "driver",
    type: "ride_bonus",
    titleEn: "Bonus",
    config: { ridesRequired: 5, amountIqd: 1000 },
    homeAd: { enabled: true, titleEn: "x" },
  });
  assert.strictEqual(driver.homeAd.enabled, true);
});

test("promotionIsLive respects status and dates", () => {
  const now = new Date("2026-12-05T10:00:00Z");
  assert.strictEqual(promotionIsLive({ status: "active" }, now), true);
  assert.strictEqual(promotionIsLive({ status: "paused" }, now), false);
  assert.strictEqual(promotionIsLive({ status: "active", startAt: new Date("2026-12-06") }, now), false);
  assert.strictEqual(promotionIsLive({ status: "active", endAt: new Date("2026-12-04") }, now), false);
  const baghdadTen = new Date("2026-12-10T07:00:00Z");
  assert.strictEqual(promotionIsLive({
    status: "active",
    startAt: new Date("2026-12-10T06:30:00Z"),
    endAt: new Date("2026-12-10T09:00:00Z"),
  }, baghdadTen), true);
  assert.strictEqual(promotionIsLive({
    status: "active",
    startAt: new Date("2026-12-10T07:30:00Z"),
    endAt: new Date("2026-12-10T09:00:00Z"),
  }, baghdadTen), false);
});

test("profileEligible checks rides, join date, district, rating and test accounts", () => {
  const e = { minCompletedRides: 2, maxCompletedRides: 10, districtIds: ["hilla"], joinedAfter: new Date("2026-01-01"), minRating: 4.5 };
  const driver = { completedRidesCount: 5, createdAt: new Date("2026-03-01"), assignedDistrictId: "hilla", rating: 4.8 };
  assert.strictEqual(profileEligible(e, driver, { audience: "driver" }), null);
  assert.strictEqual(profileEligible(e, { ...driver, completedRidesCount: 1 }, { audience: "driver" }), "min_rides");
  assert.strictEqual(profileEligible(e, { ...driver, completedRidesCount: 11 }, { audience: "driver" }), "max_rides");
  assert.strictEqual(profileEligible(e, { ...driver, createdAt: new Date("2025-06-01") }, { audience: "driver" }), "joined_before");
  assert.strictEqual(profileEligible(e, { ...driver, assignedDistrictId: "kufa" }, { audience: "driver" }), "district");
  assert.strictEqual(profileEligible(e, { ...driver, rating: 4 }, { audience: "driver" }), "rating");
  assert.strictEqual(profileEligible({}, { isFakeDriver: true }, { audience: "driver" }), "test_account");
  assert.strictEqual(profileEligible({ districtIds: ["hilla"] }, {}, { audience: "customer", districtId: "hilla" }), null);
  assert.strictEqual(profileEligible({}, { isBlocked: true }, { audience: "customer" }), "blocked");
});
