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
