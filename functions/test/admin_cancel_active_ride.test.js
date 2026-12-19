const test = require("node:test");
const assert = require("node:assert/strict");
const { createRidesModule } = require("../rides");

function harness() {
  const store = new Map();
  const writes = [];
  let seq = 0;

  function remember(path, data, merge) {
    const prev = store.get(path) || {};
    const flattened = {};
    for (const [key, value] of Object.entries(data || {})) {
      if (value && typeof value === "object" && value.__delete) continue;
      flattened[key] = value;
    }
    const next = merge ? { ...prev, ...flattened } : flattened;
    store.set(path, next);
    writes.push({ path, data: next });
    return next;
  }

  function ref(path) {
    return {
      path,
      id: path.split("/").pop(),
      get: async () => ({
        exists: store.has(path),
        data: () => store.get(path),
      }),
      set: async (data, opts) => remember(path, data, Boolean(opts && opts.merge)),
      update: async (data) => remember(path, data, true),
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
        update: (target, data) => remember(target.path, data, true),
      });
    },
  };

  function firestore() {
    return db;
  }
  firestore.FieldValue = {
    serverTimestamp: () => "server-time",
    delete: () => ({ __delete: true }),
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
    firestore: { document: () => ({ onWrite: (handler) => handler }) },
    logger: { warn() {}, info() {} },
  };

  const referrals = {
    readTransition: async () => null,
  };

  const { adminCancelActiveRide } = createRidesModule({
    admin: { firestore },
    functions,
    assertAdminPermissionAny: async () => ({}),
    sendToToken: async () => {},
    promotionsRuntime: {},
    rewardsRuntime: {},
    referrals,
    referralWalletConfig: async () => ({}),
  });

  return { call: adminCancelActiveRide, store, writes };
}

const context = { auth: { uid: "admin-1" } };

test("admin cancel requires a reason", async () => {
  const { call } = harness();
  await assert.rejects(
    call({ rideId: "r1", reason: "ab" }, context),
    /cancellation reason/i,
  );
});

test("admin cancel is a noop for missing rides", async () => {
  const { call } = harness();
  const result = await call({ rideId: "missing", reason: "stuck orphan" }, context);
  assert.deepEqual(result, { ok: true, cancelled: false });
});

test("admin cancel refuses settled rides", async () => {
  const { call, store } = harness();
  store.set("rides/r1", {
    status: "inProgress",
    driverId: "d1",
    earningsApplied: true,
  });
  await assert.rejects(
    call({ rideId: "r1", reason: "stuck after settle" }, context),
    /settled earnings/i,
  );
});

test("admin cancel closes an active ride and frees the driver", async () => {
  const { call, store, writes } = harness();
  store.set("rides/r1", {
    status: "accepted",
    driverId: "d1",
    customerId: "c1",
  });
  store.set("drivers/d1", { hasActiveRide: true, operationalStatus: "busy" });

  const result = await call({ rideId: "r1", reason: "orphan driver deleted" }, context);
  assert.equal(result.cancelled, true);
  assert.equal(store.get("rides/r1").status, "cancelled");
  assert.equal(store.get("rides/r1").cancelledBy, "admin");
  assert.equal(store.get("drivers/d1").hasActiveRide, false);
  assert.ok(writes.some((row) => row.path.startsWith("adminAuditLogs/")));
});
