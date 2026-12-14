const test = require("node:test");
const assert = require("node:assert/strict");
const {
  createPhoneAuthProfileBackfillModule,
  phoneFromAuthEmail,
  isBackfillEnabled,
} = require("../signup_auth_backfill");

test("phoneFromAuthEmail parses synthetic phone emails", () => {
  assert.equal(phoneFromAuthEmail("9647806081690@hello-tiktok.app"), "+9647806081690");
  assert.equal(phoneFromAuthEmail("not-an-email"), null);
  assert.equal(phoneFromAuthEmail("x@other.app"), null);
});

test("isBackfillEnabled respects env kill switch", () => {
  const prev = process.env.SIGNUP_AUTH_BACKFILL_ENABLED;
  process.env.SIGNUP_AUTH_BACKFILL_ENABLED = "false";
  assert.equal(isBackfillEnabled(), false);
  delete process.env.SIGNUP_AUTH_BACKFILL_ENABLED;
  assert.equal(isBackfillEnabled(), true);
  if (prev !== undefined) process.env.SIGNUP_AUTH_BACKFILL_ENABLED = prev;
});

function makeModule({ existing = false } = {}) {
  const writes = [];
  const userRef = {
    async get() {
      return existing
        ? { exists: true, data: () => ({ phone: "+9647000000000", role: "customer" }) }
        : { exists: false, data: () => null };
    },
    set(payload, options) {
      writes.push({ payload, options });
      return Promise.resolve();
    },
  };

  const admin = {
    firestore: Object.assign(
      () => ({
        collection: (name) => {
          if (name === "users") return { doc: () => userRef };
          if (name === "released_phones") {
            return { doc: () => ({ delete: () => Promise.resolve() }) };
          }
          throw new Error(`unexpected ${name}`);
        },
      }),
      { FieldValue: { serverTimestamp: () => "SERVER_TS" } },
    ),
    auth: () => ({
      getUser: async () => ({ displayName: "Rawan Ameer" }),
    }),
  };

  const mod = createPhoneAuthProfileBackfillModule({
    admin,
    functions: { logger: { info: () => {}, error: () => {} } },
    getSignupPromoFields: async () => ({}),
    phoneKeyFromPhone: (p) => p.replace(/\D/g, ""),
  });

  return { mod, writes };
}

test("backfill creates customer profile for phone auth email", async () => {
  process.env.SIGNUP_AUTH_BACKFILL_ENABLED = "true";
  const { mod, writes } = makeModule();
  const result = await mod.runPhoneAuthProfileBackfill({
    uid: "uid1",
    email: "9647806081690@hello-tiktok.app",
    displayName: "rawan ameer",
  });
  assert.equal(result.created, true);
  assert.ok(writes.length >= 1);
  assert.equal(writes[0].payload.role, "customer");
  assert.equal(writes[0].payload.phone, "+9647806081690");
});

test("backfill skips when profile already exists", async () => {
  const { mod, writes } = makeModule({ existing: true });
  const result = await mod.runPhoneAuthProfileBackfill({
    uid: "uid1",
    email: "9647806081690@hello-tiktok.app",
  });
  assert.equal(result.skipped, true);
  assert.equal(writes.length, 0);
});

test("backfill waits for displayName and skips write when never set", async () => {
  const writes = [];
  const userRef = {
    async get() {
      return { exists: false, data: () => null };
    },
    set(payload) {
      writes.push(payload);
      return Promise.resolve();
    },
  };
  const admin = {
    firestore: Object.assign(
      () => ({
        collection: (name) => {
          if (name === "users") return { doc: () => userRef };
          if (name === "released_phones") {
            return { doc: () => ({ delete: () => Promise.resolve() }) };
          }
          throw new Error(`unexpected ${name}`);
        },
      }),
      { FieldValue: { serverTimestamp: () => "SERVER_TS" } },
    ),
    auth: () => ({
      getUser: async () => ({ displayName: "" }),
    }),
  };
  const mod = createPhoneAuthProfileBackfillModule({
    admin,
    functions: { logger: { info: () => {}, error: () => {} } },
    getSignupPromoFields: async () => ({}),
    phoneKeyFromPhone: (p) => p.replace(/\D/g, ""),
    waitMs: 50,
    pollMs: 20,
  });
  const result = await mod.runPhoneAuthProfileBackfill({
    uid: "uid1",
    email: "9647806081690@hello-tiktok.app",
    displayName: "",
  });
  assert.equal(result.skipped, true);
  assert.equal(result.reason, "awaiting_display_name");
  assert.equal(writes.length, 0);
});