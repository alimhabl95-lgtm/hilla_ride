const test = require("node:test");
const assert = require("node:assert/strict");
const {
  discountForFare,
  customerPays,
  settlement,
  reserveAllowance,
  releaseAllowance,
  eligibility,
  abuseFlags,
  fareIsEligible,
  countCompletedPaidRides,
  applyCampaignEdit,
  campaignStats,
  customerCriteriaReason,
} = require("../promotional_campaigns");
const {
  classifyPhoneAccounts,
  canonicalIraqiMobile,
  lookupCallerAddress,
  publicLookupStatus,
  lookupWindowAllows,
} = require("../customer_account_lookup");

const campaign = {
  enabled: true,
  status: "active",
  maxDiscountIqd: 2000,
  rideLimit: 100,
  budgetIqd: 200000,
  maxRidesPerCustomer: 1,
  allAreas: false,
  areaIds: ["shomali"],
  scope: "local",
  audience: "all",
  allowStacking: false,
  startAtMs: Date.parse("2026-01-01T00:00:00Z"),
  endAtMs: Date.parse("2026-01-03T00:00:00Z"),
  reservedRides: 0,
  completedRides: 0,
  reservedBudgetIqd: 0,
  spentBudgetIqd: 0,
};

test("discount examples stay within the configured cap", () => {
  const rows = [
    [1000, 1000, 0],
    [1500, 1500, 0],
    [2000, 2000, 0],
    [2500, 2000, 500],
    [3000, 2000, 1000],
    [4000, 2000, 2000],
    [5000, 2000, 3000],
  ];
  for (const [fare, discount, pays] of rows) {
    assert.equal(discountForFare(fare, campaign), discount);
    assert.equal(customerPays(fare, discount), pays);
  }
});

test("driver settlement uses the original fare", () => {
  const money = settlement(3000, 2000, 10);
  assert.equal(money.customerPaymentIqd, 1000);
  assert.equal(money.companyCompensationIqd, 2000);
  assert.equal(money.commissionIqd, 300);
  assert.equal(money.netEarningsIqd, 2700);
});

test("budget and ride cap stop together at 200000", () => {
  let state = { ...campaign };
  let accepted = 0;
  for (let i = 0; i < 120; i += 1) {
    const decision = reserveAllowance(state, 2000);
    if (!decision.accepted) break;
    state = {
      ...state,
      reservedRides: decision.reservedRides,
      reservedBudgetIqd: decision.reservedBudgetIqd,
    };
    accepted += 1;
  }
  assert.equal(accepted, 100);
  assert.equal(state.reservedBudgetIqd, 200000);
});

test("release does not create a negative balance", () => {
  const released = releaseAllowance({ reservedRides: 0, reservedBudgetIqd: 0, cancelledRides: 0 }, 2000);
  assert.equal(released.reservedRides, 0);
  assert.equal(released.reservedBudgetIqd, 0);
});

test("published builds and a disabled switch are not offered a campaign", () => {
  assert.equal(eligibility(campaign, {
    appBuild: 190,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "version");
  assert.equal(eligibility({ ...campaign, enabled: false }, {
    appBuild: 197,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "disabled");
  assert.equal(eligibility(campaign, {
    appBuild: 197,
    otherDiscount: true,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "stacking");
});

test("lookup failure is not a new customer and 07 matches +964", () => {
  assert.equal(classifyPhoneAccounts([], false, true), "unavailable");
  assert.equal(classifyPhoneAccounts(["driver"], true, false), "driver_only");
  assert.equal(classifyPhoneAccounts(["customer"], true, false), "customer");
  assert.equal(canonicalIraqiMobile("07801234567"), canonicalIraqiMobile("+9647801234567"));
  const first = lookupWindowAllows(0, 0, 1_000);
  assert.equal(first.allowed, true);
  const blocked = lookupWindowAllows(8, 1_000, 2_000);
  assert.equal(blocked.allowed, false);
  assert.equal(lookupWindowAllows(60, 1_000, 2_000, 60).allowed, false);
  assert.equal(lookupCallerAddress("203.0.113.5", "1.2.3.4, 198.51.100.9"), "203.0.113.5");
  assert.equal(lookupCallerAddress("", "1.2.3.4, 198.51.100.9"), "198.51.100.9");
  assert.equal(publicLookupStatus("customer"), "customer");
  assert.equal(publicLookupStatus("name"), "unavailable");
});

test("maximum eligible fare and required paid rides are configurable", () => {
  const gated = {
    ...campaign,
    maxEligibleFareIqd: 3000,
    minEligibleFareIqd: 1000,
    requiredCompletedPaidRides: 2,
  };
  assert.equal(fareIsEligible(3500, gated), false);
  assert.equal(discountForFare(3500, gated), 0);
  assert.equal(discountForFare(2500, gated), 2000);
  assert.equal(eligibility(gated, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    customerCompletedPaidRides: 1,
    originalFareIqd: 2500,
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "paid_rides");
  assert.equal(eligibility(gated, {
    appBuild: 221,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    customerCompletedPaidRides: 2,
    originalFareIqd: 3500,
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "fare");
  assert.equal(eligibility(gated, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    customerCompletedPaidRides: 2,
    originalFareIqd: 2500,
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "");
});

test("qualification period counts only completed paid rides inside the window", () => {
  const now = Date.parse("2026-01-10T00:00:00Z");
  const rides = [
    { status: "completed", fareAmountIqd: 3000, completedAt: now - 2 * 86400000 },
    { status: "completed", fareAmountIqd: 0, completedAt: now - 86400000 },
    { status: "cancelled", fareAmountIqd: 3000, completedAt: now - 86400000 },
    { status: "completed", fareAmountIqd: 2500, completedAt: now - 20 * 86400000 },
  ];
  assert.equal(countCompletedPaidRides(rides, { qualificationPeriodDays: 7 }, now), 1);
});

test("scheduled campaigns become eligible after the start time", () => {
  assert.equal(eligibility({ ...campaign, status: "scheduled" }, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "");
  assert.equal(eligibility({ ...campaign, status: "scheduled" }, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2025-12-31T00:00:00Z"),
  }), "not_started");
});

test("editing an active campaign keeps usage counters and reservations", () => {
  const existing = {
    ...campaign,
    reservedRides: 2,
    completedRides: 3,
    reservedBudgetIqd: 4000,
    spentBudgetIqd: 6000,
    cancelledRides: 1,
  };
  const edited = applyCampaignEdit(existing, {
    ...campaign,
    name: "updated",
    rideLimit: 100,
    budgetIqd: 200000,
    reservedRides: 0,
    completedRides: 0,
  });
  assert.equal(edited.ok, true);
  assert.equal(edited.data.reservedRides, 2);
  assert.equal(edited.data.completedRides, 3);
  assert.equal(edited.data.spentBudgetIqd, 6000);
  assert.equal(edited.data.name, "updated");
  assert.equal(applyCampaignEdit(existing, { ...campaign, rideLimit: 4 }).ok, false);
  assert.equal(applyCampaignEdit(existing, { ...campaign, budgetIqd: 9000 }).ok, false);
});

test("live stats report remaining rides and budget", () => {
  const stats = campaignStats({
    ...campaign,
    reservedRides: 1,
    completedRides: 2,
    reservedBudgetIqd: 2000,
    spentBudgetIqd: 4000,
  }, 9);
  assert.equal(stats.eligibleCustomers, 9);
  assert.equal(stats.reservedRides, 1);
  assert.equal(stats.completedRides, 2);
  assert.equal(stats.remainingRides, 97);
  assert.equal(stats.spentBudgetIqd, 4000);
  assert.equal(stats.remainingBudgetIqd, 194000);
});

test("expired and exhausted budgets block a new benefit", () => {
  assert.equal(eligibility(campaign, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-03T00:00:00Z"),
  }), "expired");
  assert.equal(eligibility({
    ...campaign,
    reservedBudgetIqd: 200000,
  }, {
    appBuild: 222,
    pickupAreaId: "shomali",
    destinationAreaId: "shomali",
    nowMs: Date.parse("2026-01-02T00:00:00Z"),
  }), "budget_exhausted");
});

test("eligible customer count uses audience and paid-ride criteria", () => {
  assert.equal(customerCriteriaReason(campaign, {
    customerCompletedRides: 0,
    customerCompletedPaidRides: 0,
    customerUses: 0,
  }), "");
  assert.equal(customerCriteriaReason({ ...campaign, audience: "existing" }, {
    customerCompletedRides: 0,
    customerUses: 0,
  }), "audience");
  assert.equal(customerCriteriaReason({ ...campaign, requiredCompletedPaidRides: 2 }, {
    customerCompletedPaidRides: 1,
    customerUses: 0,
  }), "paid_rides");
});

test("abuse flags do not include a ban", () => {
  const flags = abuseFlags({
    accountAgeMinutes: 5,
    customerCampaignRides: 3,
    pairCampaignRides: 1,
    cancelledCampaignRides: 3,
    rideDurationSeconds: 15,
  });
  assert.equal(flags.includes("ban"), false);
  assert.equal(flags.includes("new_account"), true);
  assert.equal(flags.includes("repeated_cancellation"), true);
});
