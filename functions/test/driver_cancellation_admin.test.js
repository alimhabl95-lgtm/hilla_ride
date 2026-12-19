const test = require("node:test");
const assert = require("node:assert/strict");
const { createDriverCancellationAdmin } = require("../driver_cancellation_admin");

function harness() {
  const store = new Map();
  const writes = [];
  let seq = 0;
  function remember(path, data, merge) {
    const prev = store.get(path) || {};
    const next = merge ? { ...prev, ...data } : data;
    store.set(path, next);
    writes.push({ path, data: next });
    return next;
  }
  function ref(path) {
    return {
      path,
      get: async () => ({ exists: store.has(path), data: () => store.get(path) }),
      set: async (data, opts) => remember(path, data, Boolean(opts && opts.merge)),
    };
  }
  const db = {
    collection(name) {
      return {
        doc(id) {
          return ref(`${name}/${id || `auto${++seq}`}`);
        },
        add: async (data) => {
          const path = `${name}/auto${++seq}`;
          remember(path, data, false);
          return { id: path };
        },
      };
    },
    runTransaction: async (fn) => {
      await fn({
        get: async (target) => target.get(),
        set: (target, data, opts) => remember(target.path, data, Boolean(opts && opts.merge)),
      });
    },
  };
  function firestore() {
    return db;
  }
  firestore.FieldValue = {
    serverTimestamp: () => "server-time",
    increment: (amount) => ({ increment: amount }),
  };
  const functions = {
    https: {
      onCall: (handler) => handler,
      HttpsError: class HttpsError extends Error {
        constructor(code, message) {
          super(message);
          this.code = code;
        }
      },
    },
  };
  const { adminDriverCancellationAction } = createDriverCancellationAdmin({
    functions,
    admin: { firestore },
    assertAdminPermissionAny: async () => {},
  });
  return { call: adminDriverCancellationAction, store, writes };
}

const context = { auth: { uid: "admin-1" } };

test("a reason is required before any cancellation action", async () => {
  const { call } = harness();
  await assert.rejects(
    call({ action: "warn", driverId: "d1", reason: "  " }, context),
    /reason_required/,
  );
});

test("warning, temporary restriction, expiry clear, and suspension are recorded", async () => {
  const { call, store, writes } = harness();
  store.set("drivers/d1", { isOnline: true, isBlocked: false, hasActiveRide: false });

  await call({ action: "warn", driverId: "d1", reason: "repeated short cancels" }, context);
  assert.ok(writes.some((row) => row.path.startsWith("driverWarnings/")));

  await call({ action: "restrict", driverId: "d1", reason: "review", hours: 24 }, context);
  const restricted = store.get("drivers/d1");
  assert.equal(restricted.cancellationRestrictionEnforced, true);
  assert.ok(restricted.cancellationRestrictedUntil.getTime() > Date.now());

  await call({ action: "clearRestriction", driverId: "d1", reason: "expired" }, context);
  assert.equal(store.get("drivers/d1").cancellationRestrictionEnforced, false);

  await call({ action: "suspend", driverId: "d1", reason: "admin review" }, context);
  assert.equal(store.get("drivers/d1").isBlocked, true);
  assert.equal(store.get("drivers/d1").isOnline, false);

  await call({ action: "reactivate", driverId: "d1", reason: "review complete" }, context);
  assert.equal(store.get("drivers/d1").isBlocked, false);

  assert.ok(writes.some((row) => row.path.startsWith("adminAuditLogs/")));
});

test("suspend and restrict refuse drivers with an active ride", async () => {
  const { call, store } = harness();
  store.set("drivers/d1", { isOnline: true, isBlocked: false, hasActiveRide: true });

  await assert.rejects(
    call({ action: "suspend", driverId: "d1", reason: "policy" }, context),
    /driver_has_active_ride/,
  );
  await assert.rejects(
    call({ action: "restrict", driverId: "d1", reason: "policy", hours: 12 }, context),
    /driver_has_active_ride/,
  );
  assert.equal(store.get("drivers/d1").isBlocked, false);
});

test("explicit confirmed:false is rejected for sensitive actions", async () => {
  const { call, store } = harness();
  store.set("drivers/d1", { isOnline: true, isBlocked: false, hasActiveRide: false });
  await assert.rejects(
    call({
      action: "suspend",
      driverId: "d1",
      reason: "policy",
      confirmed: false,
    }, context),
    /confirmation_required/,
  );
});

test("a penalty refund is applied once", async () => {
  const { call, store, writes } = harness();
  store.set("drivers/d1", { walletBalanceIqd: 1000, penaltyOutstandingIqd: 500 });
  store.set("driverCancellationPenalties/ride1", {
    status: "deducted",
    deductedIqd: 500,
    outstandingIqd: 0,
  });

  await call({
    action: "refund",
    driverId: "d1",
    rideId: "ride1",
    reason: "customer was late",
  }, context);
  assert.equal(store.get("driverCancellationPenalties/ride1").status, "refunded");
  const refunds = writes.filter(
    (row) => row.path === "drivers/d1" && row.data.walletBalanceIqd && row.data.walletBalanceIqd.increment === 500,
  );
  assert.equal(refunds.length, 1);

  const before = writes.length;
  await call({
    action: "refund",
    driverId: "d1",
    rideId: "ride1",
    reason: "repeat",
  }, context);
  const added = writes.slice(before).filter(
    (row) => row.data.walletBalanceIqd && row.data.walletBalanceIqd.increment === 500,
  );
  assert.equal(added.length, 0);
});
