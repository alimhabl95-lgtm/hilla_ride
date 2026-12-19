const { test } = require("node:test");
const assert = require("node:assert/strict");
const {
  isDriverBuildBlocked,
} = require("../driver_version_gate");

const base = {
  driverUpdateEnforcementEnabled: true,
  driverAndroidUpdateMode: "mandatory",
  driverIosUpdateMode: "off",
  driverMinAndroidBuild: 223,
  driverMinIosBuild: 0,
};

test("disabled enforcement never blocks", () => {
  assert.equal(
    isDriverBuildBlocked(
      { ...base, driverUpdateEnforcementEnabled: false },
      "android",
      200,
    ),
    false,
  );
});

test("mandatory driver android minimum blocks older build", () => {
  assert.equal(isDriverBuildBlocked(base, "android", 222), true);
  assert.equal(isDriverBuildBlocked(base, "android", 223), false);
});

test("driver ios gate is independent of android", () => {
  const cfg = {
    ...base,
    driverIosUpdateMode: "mandatory",
    driverMinIosBuild: 224,
  };
  assert.equal(isDriverBuildBlocked(cfg, "ios", 221), true);
  assert.equal(isDriverBuildBlocked(cfg, "android", 222), true);
});