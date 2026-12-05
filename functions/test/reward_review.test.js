const test = require("node:test");
const assert = require("node:assert/strict");
const { nextRewardReview } = require("../rewards");

test("wallet rewards are paid only from a pending or retrying claim", () => {
  assert.strictEqual(nextRewardReview("pending", "approve"), "pay");
  assert.strictEqual(nextRewardReview("paying", "approve"), "pay");
  assert.strictEqual(nextRewardReview("posted", "approve"), "duplicate");
  assert.strictEqual(nextRewardReview("rejected", "approve"), "blocked");
  assert.strictEqual(nextRewardReview("processing", "approve"), "blocked");
});

test("a pending reward can be rejected once and a paid reward cannot", () => {
  assert.strictEqual(nextRewardReview("pending", "reject"), "reject");
  assert.strictEqual(nextRewardReview("posted", "reject"), "blocked");
  assert.strictEqual(nextRewardReview("paying", "reject"), "blocked");
  assert.strictEqual(nextRewardReview("rejected", "reject"), "blocked");
});
