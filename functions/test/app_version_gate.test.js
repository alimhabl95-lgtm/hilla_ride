const { test, beforeEach } = require("node:test");
const assert = require("node:assert/strict");
const { assertClientVersionAllowed, clearAppVersionCache } = require("../app_version_gate");

beforeEach(() => clearAppVersionCache());

function dbWith(config) {
  return {
    collection() {
      return {
        doc() {
          return {
            async get() {
              return { exists: true, data: () => config };
            },
          };
        },
      };
    },
  };
}

test("an open update policy does not block a published app", async () => {
  await assertClientVersionAllowed(dbWith({
    androidUpdateMode: "off",
    iosUpdateMode: "off",
    minAndroidBuild: 0,
    minIosBuild: 0,
  }), {});
});

test("mandatory mode stays off until the store is confirmed", async () => {
  await assertClientVersionAllowed(dbWith({
    androidUpdateMode: "mandatory",
    iosUpdateMode: "mandatory",
    minAndroidBuild: 176,
    minIosBuild: 176,
    androidStoreConfirmed: false,
    iosStoreConfirmed: false,
  }), {});
});

test("a confirmed mandatory minimum blocks an older build", async () => {
  await assert.rejects(
    () => assertClientVersionAllowed(dbWith({
      androidUpdateMode: "mandatory",
      iosUpdateMode: "off",
      minAndroidBuild: 176,
      minIosBuild: 0,
      androidStoreConfirmed: true,
      iosStoreConfirmed: false,
    }), { appPlatform: "android", appBuild: 175 }),
    /update_required/,
  );
});

test("one store being mandatory does not block an app that omits its platform", async () => {
  await assertClientVersionAllowed(dbWith({
    androidUpdateMode: "mandatory",
    iosUpdateMode: "off",
    minAndroidBuild: 176,
    minIosBuild: 0,
    androidStoreConfirmed: true,
    iosStoreConfirmed: false,
  }), {});
});
