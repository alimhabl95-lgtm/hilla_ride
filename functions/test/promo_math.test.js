const test = require("node:test");
const assert = require("node:assert");
const { promoConfigFromDoc, promoDiscountFor } = require("../promo_math");

const customer = (overrides = {}) => ({
  promoCode: "FREE3",
  promoRidesUsed: 0,
  promoRidesLimit: 2,
  completedRidesCount: 0,
  ...overrides,
});

test("missing FREE3 document uses the app defaults (50%, max 1000)", () => {
  const config = promoConfigFromDoc(null);
  assert.strictEqual(promoDiscountFor({ user: customer(), config, baseFareIqd: 1500 }), 750);
  assert.strictEqual(promoDiscountFor({ user: customer(), config, baseFareIqd: 5000 }), 1000);
});

test("missing document for another code gives no discount", () => {
  const config = promoConfigFromDoc(null);
  assert.strictEqual(
    promoDiscountFor({ user: customer({ promoCode: "SUMMER" }), config, baseFareIqd: 3000 }),
    0,
  );
});

test("fixed amount is expressed as 100% capped at the amount", () => {
  const config = promoConfigFromDoc({ code: "FIX", discountPercent: 100, maxDiscountIqd: 1000, kind: "ride" });
  const user = customer({ promoCode: "FIX" });
  assert.strictEqual(promoDiscountFor({ user, config, baseFareIqd: 3000 }), 1000);
  assert.strictEqual(promoDiscountFor({ user, config, baseFareIqd: 750 }), 750);
});

test("used up, disabled, expired, wrong district, or not eligible gives no discount", () => {
  const base = { code: "P", discountPercent: 20, maxDiscountIqd: 2000, kind: "ride" };
  const user = customer({ promoCode: "P" });
  const none = (cfg, u = user, districtId = "") =>
    promoDiscountFor({ user: u, config: promoConfigFromDoc(cfg), baseFareIqd: 3000, districtId });
  assert.strictEqual(none(base), 600);
  assert.strictEqual(none(base, customer({ promoCode: "P", promoRidesUsed: 2 })), 0);
  assert.strictEqual(none({ ...base, enabled: false }), 0);
  assert.strictEqual(none({ ...base, expiresAt: new Date(Date.now() - 1000) }), 0);
  assert.strictEqual(none({ ...base, districtIds: ["hilla"] }, user, "kufa"), 0);
  assert.strictEqual(none({ ...base, districtIds: ["hilla"] }, user, "hilla"), 600);
  assert.strictEqual(none({ ...base, minCompletedRidesForEligibility: 3 }), 0);
  assert.strictEqual(none({ ...base, maxTotalRedemptions: 5, currentRedemptions: 5 }), 0);
  assert.strictEqual(none({ ...base, kind: "delivery" }), 0);
});

test("rounding matches Dart round() for halves", () => {
  const config = promoConfigFromDoc({ code: "P", discountPercent: 15, maxDiscountIqd: 99999 });
  assert.strictEqual(promoDiscountFor({ user: customer({ promoCode: "P" }), config, baseFareIqd: 1250 }), 188);
});
