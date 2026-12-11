const test = require("node:test");
const assert = require("node:assert/strict");
const {
  DEFAULT_PLATFORM_PERCENT,
  normalizePlatformPercent,
  resolveStoredPlatformPercent,
} = require("../commission_config");

test("default platform commission is 10%", () => {
  assert.equal(DEFAULT_PLATFORM_PERCENT, 10);
  assert.equal(resolveStoredPlatformPercent({}), 10);
  assert.equal(resolveStoredPlatformPercent(null), 10);
  assert.equal(resolveStoredPlatformPercent({ platformPercent: 0 }), 0);
});

test("normalizes decimals to two places within 0-100", () => {
  assert.equal(normalizePlatformPercent(10), 10);
  assert.equal(normalizePlatformPercent(12.345), 12.35);
  assert.equal(normalizePlatformPercent("7.5"), 7.5);
  assert.throws(() => normalizePlatformPercent(-1), /0 and 100/);
  assert.throws(() => normalizePlatformPercent(101), /0 and 100/);
});

test("stored percent is preserved when present", () => {
  assert.equal(resolveStoredPlatformPercent({ platformPercent: 12.5 }), 12.5);
});
