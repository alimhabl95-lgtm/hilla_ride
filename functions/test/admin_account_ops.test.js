const test = require("node:test");
const assert = require("node:assert/strict");
const {
  nationalDigitsFromNormalizedPhone,
  assertIraqiMobileNormalized,
  syntheticAuthEmailFromPhone,
  phoneConflictForUid,
  classifyAccountRole,
  isDriverTarget,
  resolveAdminPasswordReset,
  generateTemporaryAdminPassword,
} = require("../admin_account_ops");

test("nationalDigitsFromNormalizedPhone strips country code", () => {
  assert.equal(nationalDigitsFromNormalizedPhone("+9647501234567"), "7501234567");
  assert.equal(nationalDigitsFromNormalizedPhone("9647501234567"), "7501234567");
});

test("assertIraqiMobileNormalized accepts Iraqi mobiles", () => {
  assert.equal(assertIraqiMobileNormalized("+9647501234567"), "7501234567");
  assert.throws(() => assertIraqiMobileNormalized("+964123"), /valid Iraqi/);
});

test("syntheticAuthEmailFromPhone matches login email pattern", () => {
  assert.equal(
    syntheticAuthEmailFromPhone("+9647501234567"),
    "9647501234567@hello-tiktok.app",
  );
});

test("phoneConflictForUid detects other accounts only", () => {
  assert.equal(phoneConflictForUid("uid-a", "uid-a"), false);
  assert.equal(phoneConflictForUid("uid-a", "uid-b"), true);
  assert.equal(phoneConflictForUid("", "uid-b"), false);
});

test("classifyAccountRole and isDriverTarget", () => {
  assert.equal(
    classifyAccountRole({ userData: { role: "customer" }, driverDocExists: false }),
    "customer",
  );
  assert.equal(
    classifyAccountRole({ userData: { role: "driver" }, driverDocExists: false }),
    "driver",
  );
  assert.equal(
    classifyAccountRole({ userData: {}, driverDocExists: true }),
    "driver",
  );
  assert.equal(
    classifyAccountRole({ userData: { role: "manager" }, driverDocExists: false }),
    "admin",
  );
  assert.equal(isDriverTarget({ userData: { role: "customer" }, driverDocExists: false }), false);
  assert.equal(isDriverTarget({ userData: {}, driverDocExists: true }), true);
});

test("resolveAdminPasswordReset validates confirmation", () => {
  assert.throws(
    () =>
      resolveAdminPasswordReset({
        newPassword: "Hello123",
        confirmPassword: "Hello124",
      }),
    /confirmation/,
  );
  const set = resolveAdminPasswordReset({
    newPassword: "Hello123",
    confirmPassword: "Hello123",
    mustChangePassword: true,
  });
  assert.equal(set.password, "Hello123");
  assert.equal(set.mustChangePassword, true);
  assert.equal(set.wasGenerated, false);
});

test("resolveAdminPasswordReset can generate temporary passwords", () => {
  const temp = resolveAdminPasswordReset({ generateTemporaryPassword: true });
  assert.equal(temp.wasGenerated, true);
  assert.equal(temp.mustChangePassword, true);
  assert.match(temp.password, /[A-Za-z]/);
  assert.match(temp.password, /\d/);
  assert.ok(temp.password.length >= 8);
  const another = generateTemporaryAdminPassword();
  assert.match(another, /[A-Za-z]/);
  assert.match(another, /\d/);
});