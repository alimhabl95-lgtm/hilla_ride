const test = require("node:test");
const assert = require("node:assert/strict");
const {
  SESSION_MS,
  resolvePrivateTestingMode,
  privateTestingStamp,
  restrictOfferCandidates,
  privateTestingAcceptAllowed,
  filterNotifyIds,
  skipsCommercialAccounting,
  isPrivateTestRide,
  normalizeTestingPhone,
} = require("../private_testing");

const NOW = 1_700_000_000_000;
const MODE = {
  enabled: true,
  customerUid: "customer",
  driverUid: "driver",
  sessionId: "pt_1",
  expiresAtMs: NOW + SESSION_MS,
  customerPhone: "+9647700000001",
  driverPhone: "+9647700000002",
};

function candidates() {
  return [
    { id: "near", km: 0.2 },
    { id: "driver", km: 1.4 },
    { id: "far", km: 3 },
  ];
}

test("session duration is two hours and the mode is inactive without a document", () => {
  assert.equal(SESSION_MS, 2 * 60 * 60 * 1000);
  const missing = resolvePrivateTestingMode(null, NOW);
  assert.equal(missing.active, false);
  assert.equal(missing.enabled, false);
  const disabled = resolvePrivateTestingMode({ ...MODE, enabled: false }, NOW);
  assert.equal(disabled.active, false);
});

test("an expired or incomplete session does not change ordinary dispatch", () => {
  const expired = resolvePrivateTestingMode({ ...MODE, expiresAtMs: NOW - 1 }, NOW);
  assert.equal(expired.active, false);
  const same = resolvePrivateTestingMode({ ...MODE, driverUid: "customer" }, NOW);
  assert.equal(same.active, false);
  const mode = resolvePrivateTestingMode(null, NOW);
  const offered = restrictOfferCandidates(candidates(), { customerId: "someone" }, mode);
  assert.deepEqual(offered.map((item) => item.id), ["near", "driver", "far"]);
});

test("a test booking is offered only to the designated driver", () => {
  const mode = resolvePrivateTestingMode(MODE, NOW);
  const stamp = privateTestingStamp(mode, "customer");
  assert.equal(stamp.privateTesting, true);
  assert.equal(stamp.privateTestingDriverUid, "driver");
  assert.equal(privateTestingStamp(mode, "other"), null);
  const offered = restrictOfferCandidates(candidates(), stamp, mode);
  assert.deepEqual(offered.map((item) => item.id), ["driver"]);
});

test("ordinary bookings exclude the designated driver while the session is active", () => {
  const mode = resolvePrivateTestingMode(MODE, NOW);
  const offered = restrictOfferCandidates(
    candidates(),
    { customerId: "other", privateTesting: false },
    mode,
  );
  assert.deepEqual(offered.map((item) => item.id), ["near", "far"]);
});

test("an unstamped request from the test customer is isolated only while the session is active", () => {
  const mode = resolvePrivateTestingMode(MODE, NOW);
  const ride = { customerId: "customer", status: "searching" };
  assert.deepEqual(
    restrictOfferCandidates(candidates(), ride, mode).map((item) => item.id),
    ["driver"],
  );
  assert.equal(privateTestingAcceptAllowed(ride, "near", mode).ok, false);
  const expired = resolvePrivateTestingMode({ ...MODE, expiresAtMs: NOW - 1 }, NOW);
  assert.deepEqual(
    restrictOfferCandidates(candidates(), ride, expired).map((item) => item.id),
    ["near", "driver", "far"],
  );
});

test("a stamped ride stays isolated after the session expires", () => {
  const expired = resolvePrivateTestingMode({ ...MODE, expiresAtMs: NOW - 1 }, NOW);
  const ride = {
    privateTesting: true,
    privateTestingDriverUid: "driver",
    customerId: "customer",
  };
  assert.equal(isPrivateTestRide(ride), true);
  const offered = restrictOfferCandidates(candidates(), ride, expired);
  assert.deepEqual(offered.map((item) => item.id), ["driver"]);
  assert.equal(privateTestingAcceptAllowed(ride, "near", expired).ok, false);
  assert.equal(privateTestingAcceptAllowed(ride, "driver", expired).ok, true);
  assert.deepEqual(filterNotifyIds(["near", "driver", "far"], ride, expired), ["driver"]);
});

test("acceptance rejects every driver except the stamped driver, including searching rides", () => {
  const mode = resolvePrivateTestingMode(MODE, NOW);
  const ride = { privateTesting: true, privateTestingDriverUid: "driver", status: "searching" };
  assert.equal(privateTestingAcceptAllowed(ride, "near", mode).ok, false);
  assert.equal(privateTestingAcceptAllowed(ride, "driver", mode).ok, true);
  const ordinary = { status: "searching", customerId: "other" };
  assert.equal(privateTestingAcceptAllowed(ordinary, "driver", mode).ok, false);
  assert.equal(privateTestingAcceptAllowed(ordinary, "near", mode).ok, true);
  const after = resolvePrivateTestingMode({ ...MODE, enabled: false }, NOW);
  assert.equal(privateTestingAcceptAllowed(ordinary, "driver", after).ok, true);
});

test("notifications follow the same isolation as offers", () => {
  const mode = resolvePrivateTestingMode(MODE, NOW);
  const ordinary = { customerId: "other" };
  assert.deepEqual(
    filterNotifyIds(["near", "driver"], ordinary, mode),
    ["near"],
  );
  const missing = resolvePrivateTestingMode(null, NOW);
  assert.deepEqual(
    filterNotifyIds(["near", "driver"], ordinary, missing),
    ["near", "driver"],
  );
});

test("stamped rides skip commercial accounting and ratings stay off the public average", () => {
  const ride = { privateTesting: true, privateTestingDriverUid: "driver" };
  assert.equal(skipsCommercialAccounting(ride), true);
  assert.equal(skipsCommercialAccounting({ status: "completed" }), false);
  assert.equal(skipsCommercialAccounting(null), false);
});

test("phone numbers are resolved from registered Iraqi mobiles", () => {
  assert.equal(normalizeTestingPhone("0770 000 0001").e164, "+9647700000001");
  assert.equal(normalizeTestingPhone("+9647700000001").authDigits, "9647700000001");
  assert.equal(normalizeTestingPhone("٠٧٧٠٠٠٠٠٠٠١").local, "7700000001");
  assert.equal(normalizeTestingPhone("12345"), null);
  assert.equal(normalizeTestingPhone(""), null);
});
