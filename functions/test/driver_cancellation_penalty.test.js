const test = require("node:test");
const assert = require("node:assert/strict");
const {
  normalizePenaltyConfig,
  isUnjustifiedDriverCancel,
  restrictionIsActive,
  refundableDeduction,
  DEFAULT_CONFIG,
} = require("../driver_cancellation_penalty");

test("penalty config stays disabled by default", () => {
  const config = normalizePenaltyConfig(null);
  assert.equal(config.enabled, false);
  assert.equal(config.autoRestrict, false);
  assert.equal(config.penaltyAmountIqd, DEFAULT_CONFIG.penaltyAmountIqd);
});

test("Build 211 cancellations are not penalized", () => {
  assert.equal(
    isUnjustifiedDriverCancel({
      appBuild: 211,
      reason: "changed_mind",
      previousStatus: "accepted",
    }),
    false,
  );
});

test("safety and no-show are justified", () => {
  assert.equal(
    isUnjustifiedDriverCancel({
      appBuild: 215,
      reason: "safety",
      previousStatus: "accepted",
    }),
    false,
  );
  assert.equal(
    isUnjustifiedDriverCancel({
      appBuild: 215,
      reason: "customer_no_show",
      previousStatus: "accepted",
    }),
    false,
  );
});

test("v1.1.5 unjustified accept-then-cancel is eligible", () => {
  assert.equal(
    isUnjustifiedDriverCancel({
      appBuild: 215,
      reason: "changed_mind",
      previousStatus: "accepted",
    }),
    true,
  );
});

test("temporary restriction expires and a refund is once only", () => {
  const now = Date.UTC(2026, 12, 16, 12, 0, 0);
  assert.equal(
    restrictionIsActive(
      {
        cancellationRestrictionEnforced: true,
        cancellationRestrictedUntil: { toMillis: () => now + 1000 },
      },
      now,
    ),
    true,
  );
  assert.equal(
    restrictionIsActive(
      {
        cancellationRestrictionEnforced: true,
        cancellationRestrictedUntil: { toMillis: () => now - 1000 },
      },
      now,
    ),
    false,
  );
  assert.equal(refundableDeduction({ status: "deducted", deductedIqd: 500 }), 500);
  assert.equal(refundableDeduction({ status: "refunded", deductedIqd: 500 }), 0);
  assert.equal(refundableDeduction({ status: "waived", deductedIqd: 500 }), 0);
});

test("rejection before acceptance is not a penalty", () => {
  assert.equal(
    isUnjustifiedDriverCancel({
      appBuild: 215,
      reason: "changed_mind",
      previousStatus: "matched",
    }),
    false,
  );
});
