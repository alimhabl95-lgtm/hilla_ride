/**
 * Temporary private production testing.
 *
 * Disabled unless an administrator starts a session. A session lasts two hours.
 * Rides booked by the designated customer while the session is active are
 * stamped. Dispatch, notification, and acceptance keep using that stamp after
 * the session expires or is turned off. Ordinary rides ignore a missing or
 * disabled document.
 *
 * Stamped rides still use the normal ride callables. They do not change
 * wallets, commissions, loyalty, campaigns, rewards, competitions, ratings,
 * or profile counters.
 */

const CONFIG_DOC = "privateTesting";
const SESSION_MS = 2 * 60 * 60 * 1000;
const LABEL = "اختبار خاص";
const ACTIVE_STATUSES = [
  "searching",
  "matched",
  "accepted",
  "inProgress",
  "awaitingCashPayment",
];

function inactiveMode() {
  return {
    active: false,
    enabled: false,
    customerUid: "",
    driverUid: "",
    sessionId: "",
    expiresAtMs: 0,
    remainingMs: 0,
    customerPhone: "",
    driverPhone: "",
    customerName: "",
    driverName: "",
  };
}

function expiresAtMsOf(data) {
  const raw = data && data.expiresAtMs;
  const numeric = Number(raw);
  if (Number.isFinite(numeric) && numeric > 0) return numeric;
  if (raw && typeof raw.toMillis === "function") return raw.toMillis();
  return 0;
}

function resolvePrivateTestingMode(data, nowMs = Date.now()) {
  if (!data || data.enabled !== true) return inactiveMode();
  const customerUid = String(data.customerUid || "").trim();
  const driverUid = String(data.driverUid || "").trim();
  const expiresAtMs = expiresAtMsOf(data);
  const base = {
    ...inactiveMode(),
    enabled: true,
    customerUid,
    driverUid,
    sessionId: String(data.sessionId || "").trim(),
    expiresAtMs,
    remainingMs: Math.max(0, expiresAtMs - nowMs),
    customerPhone: String(data.customerPhone || ""),
    driverPhone: String(data.driverPhone || ""),
    customerName: String(data.customerName || ""),
    driverName: String(data.driverName || ""),
  };
  if (!customerUid || !driverUid || customerUid === driverUid || expiresAtMs <= nowMs) {
    return { ...base, active: false };
  }
  return { ...base, active: true };
}

function isPrivateTestRide(ride) {
  return ride != null && ride.privateTesting === true &&
    String(ride.privateTestingDriverUid || "").trim().length > 0;
}

function designatedDriverForRide(ride, mode) {
  if (isPrivateTestRide(ride)) return String(ride.privateTestingDriverUid);
  if (
    mode &&
    mode.active === true &&
    ride &&
    String(ride.customerId || "") === mode.customerUid
  ) {
    return mode.driverUid;
  }
  return "";
}

function privateTestingStamp(mode, customerId) {
  if (!mode || mode.active !== true) return null;
  if (String(customerId || "") !== mode.customerUid) return null;
  return {
    privateTesting: true,
    privateTestingSessionId: mode.sessionId,
    privateTestingDriverUid: mode.driverUid,
    privateTestingCustomerUid: mode.customerUid,
    privateTestingLabel: LABEL,
    commercialAccountingExcluded: true,
  };
}

function restrictOfferCandidates(candidates, ride, mode) {
  const list = Array.isArray(candidates) ? candidates : [];
  const only = designatedDriverForRide(ride, mode);
  if (only) return list.filter((item) => String(item.id) === only);
  if (mode && mode.active === true) {
    return list.filter((item) => String(item.id) !== mode.driverUid);
  }
  return list.slice();
}

function privateTestingAcceptAllowed(ride, driverId, mode) {
  const uid = String(driverId || "");
  const only = designatedDriverForRide(ride, mode);
  if (only) {
    return {
      ok: uid === only,
      code: uid === only ? "" : "private_testing_driver_only",
    };
  }
  if (mode && mode.active === true && uid && uid === mode.driverUid) {
    return { ok: false, code: "private_testing_driver_held" };
  }
  return { ok: true, code: "" };
}

function filterNotifyIds(ids, ride, mode) {
  const list = (Array.isArray(ids) ? ids : []).map((id) => String(id || "")).filter(Boolean);
  const only = designatedDriverForRide(ride, mode);
  if (only) return list.filter((id) => id === only);
  if (mode && mode.active === true) {
    return list.filter((id) => id !== mode.driverUid);
  }
  return list;
}

function skipsCommercialAccounting(ride) {
  return ride != null && ride.privateTesting === true;
}

function normalizeTestingPhone(raw) {
  const arabicIndic = "٠١٢٣٤٥٦٧٨٩";
  const easternArabic = "۰۱۲۳۴۵۶۷۸۹";
  let text = String(raw || "");
  for (let i = 0; i < 10; i += 1) {
    text = text.split(arabicIndic[i]).join(String(i));
    text = text.split(easternArabic[i]).join(String(i));
  }
  let digits = text.replace(/\D/g, "");
  if (digits.startsWith("964")) digits = digits.substring(3);
  if (digits.startsWith("0")) digits = digits.substring(1);
  if (!/^7\d{9}$/.test(digits)) return null;
  return {
    local: digits,
    e164: `+964${digits}`,
    authDigits: `964${digits}`,
  };
}

function publicView(mode, nowMs = Date.now()) {
  const resolved = mode && Object.prototype.hasOwnProperty.call(mode, "active")
    ? mode
    : resolvePrivateTestingMode(mode, nowMs);
  return {
    ok: true,
    enabled: resolved.enabled === true,
    active: resolved.active === true,
    expiresAtMs: resolved.expiresAtMs || 0,
    remainingMs: resolved.active ? Math.max(0, (resolved.expiresAtMs || 0) - nowMs) : 0,
    durationMs: SESSION_MS,
    customerPhone: resolved.customerPhone || "",
    driverPhone: resolved.driverPhone || "",
    customerName: resolved.customerName || "",
    driverName: resolved.driverName || "",
    customerUid: resolved.customerUid || "",
    driverUid: resolved.driverUid || "",
    sessionId: resolved.sessionId || "",
    label: LABEL,
  };
}

async function readMode(db, nowMs = Date.now()) {
  try {
    const snap = await db.collection("config").doc(CONFIG_DOC).get();
    return resolvePrivateTestingMode(snap.exists ? snap.data() : null, nowMs);
  } catch (_) {
    return inactiveMode();
  }
}

function createPrivateTestingAdmin({
  admin,
  functions,
  assertAdminPermissionAny,
  writeAdminAuditLog,
}) {
  const db = () => admin.firestore();

  async function resolveByPhone(phone) {
    const parsed = normalizeTestingPhone(phone);
    if (!parsed) {
      throw new functions.https.HttpsError("invalid-argument", "invalid_phone");
    }
    let uid = "";
    try {
      const record = await admin.auth().getUserByEmail(`${parsed.authDigits}@hello-tiktok.app`);
      uid = record.uid;
    } catch (error) {
      if (!error || error.code !== "auth/user-not-found") {
        functions.logger.warn("private testing auth lookup failed", {
          message: error && error.message ? error.message : String(error),
        });
      }
    }
    if (!uid) {
      const snap = await db().collection("users").where("phone", "==", parsed.e164).limit(1).get();
      if (!snap.empty) uid = snap.docs[0].id;
    }
    if (!uid) {
      const snap = await db().collection("users").where("phone", "==", parsed.local).limit(1).get();
      if (!snap.empty) uid = snap.docs[0].id;
    }
    if (!uid) return null;
    const profileSnap = await db().collection("users").doc(uid).get();
    const profile = profileSnap.data() || {};
    return {
      uid,
      role: String(profile.role || ""),
      name: String(profile.fullName || profile.name || profile.displayName || "").trim(),
      phone: parsed.e164,
    };
  }

  async function hasOpenRide(field, uid) {
    const snap = await db()
      .collection("rides")
      .where(field, "==", uid)
      .where("status", "in", ACTIVE_STATUSES)
      .orderBy("createdAt", "desc")
      .limit(1)
      .get();
    return !snap.empty;
  }

  const getPrivateTestingMode = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["appSettings", "overview"]);
    const mode = await readMode(db());
    return publicView(mode);
  });

  const setPrivateTestingMode = functions.https.onCall(async (data, context) => {
    const adminUser = await assertAdminPermissionAny(context, ["appSettings", "overview"]);
    const enabled = data && data.enabled === true;
    const ref = db().collection("config").doc(CONFIG_DOC);
    if (!enabled) {
      await ref.set({
        enabled: false,
        disabledAtMs: Date.now(),
        disabledBy: context.auth.uid,
      }, { merge: true });
      if (typeof writeAdminAuditLog === "function") {
        await writeAdminAuditLog({
          adminId: context.auth.uid,
          action: "private_testing_disabled",
          entityType: "config",
          entityId: CONFIG_DOC,
        });
      }
      return publicView(await readMode(db()));
    }

    const customer = await resolveByPhone(data && data.customerPhone);
    const driverAccount = await resolveByPhone(data && data.driverPhone);
    if (!customer) {
      throw new functions.https.HttpsError("not-found", "customer_not_found");
    }
    if (!driverAccount) {
      throw new functions.https.HttpsError("not-found", "driver_not_found");
    }
    if (customer.role !== "customer") {
      throw new functions.https.HttpsError("failed-precondition", "customer_not_customer");
    }
    if (customer.uid === driverAccount.uid) {
      throw new functions.https.HttpsError("failed-precondition", "same_account");
    }
    const driverSnap = await db().collection("drivers").doc(driverAccount.uid).get();
    const driver = driverSnap.data() || {};
    if (
      !driverSnap.exists ||
      driverAccount.role !== "driver" ||
      driver.approvalStatus !== "approved" ||
      driver.isBlocked === true ||
      driver.isRemoved === true
    ) {
      throw new functions.https.HttpsError("failed-precondition", "driver_not_approved");
    }
    if (await hasOpenRide("customerId", customer.uid) || await hasOpenRide("driverId", customer.uid)) {
      throw new functions.https.HttpsError("failed-precondition", "customer_active_ride");
    }
    if (driver.hasActiveRide === true || await hasOpenRide("driverId", driverAccount.uid)) {
      throw new functions.https.HttpsError("failed-precondition", "driver_active_ride");
    }

    const now = Date.now();
    const sessionId = `pt_${now}`;
    await ref.set({
      enabled: true,
      customerUid: customer.uid,
      driverUid: driverAccount.uid,
      customerPhone: customer.phone,
      driverPhone: driverAccount.phone,
      customerName: customer.name,
      driverName: driverAccount.name || String(driver.name || driver.displayName || ""),
      sessionId,
      expiresAtMs: now + SESSION_MS,
      durationMs: SESSION_MS,
      enabledAtMs: now,
      enabledBy: context.auth.uid,
      enabledByName: String(
        (adminUser.data && (adminUser.data().fullName || adminUser.data().name)) || "",
      ),
    });
    if (typeof writeAdminAuditLog === "function") {
      await writeAdminAuditLog({
        adminId: context.auth.uid,
        action: "private_testing_enabled",
        entityType: "config",
        entityId: CONFIG_DOC,
        details: {
          customerUid: customer.uid,
          driverUid: driverAccount.uid,
          sessionId,
          durationMs: SESSION_MS,
        },
      });
    }
    return publicView(await readMode(db(), now));
  });

  const expirePrivateTesting = functions.pubsub
    .schedule("every 5 minutes")
    .onRun(async () => {
      const snap = await db().collection("config").doc(CONFIG_DOC).get();
      if (!snap.exists) return null;
      const mode = resolvePrivateTestingMode(snap.data(), Date.now());
      if (snap.data().enabled === true && mode.active !== true) {
        await snap.ref.set({
          enabled: false,
          disabledAtMs: Date.now(),
          disabledBy: "expiry",
        }, { merge: true });
      }
      return null;
    });

  return { getPrivateTestingMode, setPrivateTestingMode, expirePrivateTesting };
}

module.exports = {
  CONFIG_DOC,
  SESSION_MS,
  LABEL,
  ACTIVE_STATUSES,
  resolvePrivateTestingMode,
  isPrivateTestRide,
  designatedDriverForRide,
  privateTestingStamp,
  restrictOfferCandidates,
  privateTestingAcceptAllowed,
  filterNotifyIds,
  skipsCommercialAccounting,
  normalizeTestingPhone,
  publicView,
  readMode,
  createPrivateTestingAdmin,
};
