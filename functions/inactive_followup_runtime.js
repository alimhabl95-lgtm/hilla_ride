const {
  normalizeInactiveFollowupConfig,
  withinSendWindow,
  baghdadParts,
  renderFollowupMessage,
  planInactiveFollowup,
  nextStatusAfterRide,
  isOptOutReply,
  chooseTemplate,
  toDate,
} = require("./inactive_followup");

async function noteCustomerRideRequested(admin, customerId, extra = {}) {
  const id = String(customerId || "").trim();
  if (!id) return;
  const db = admin.firestore();
  const FieldValue = admin.firestore.FieldValue;
  const ref = db.collection("inactiveFollowupState").doc(id);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const previous = snap.exists ? snap.data() || {} : {};
    const status = nextStatusAfterRide(previous);
    const patch = {
      userId: id,
      lastRideRequestedAt: FieldValue.serverTimestamp(),
      noRidesFound: false,
      activityCheckedAt: FieldValue.serverTimestamp(),
      status,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (extra.districtId) patch.districtId = String(extra.districtId);
    if (extra.subDistrictId) patch.subDistrictId = String(extra.subDistrictId);
    if (status === "returned") patch.returnedAt = FieldValue.serverTimestamp();
    tx.set(ref, patch, { merge: true });
  });
}

function createInactiveFollowupModule({
  admin,
  functions,
  sendToToken,
  assertAdminPermissionAny,
  writeAdminAuditLog,
}) {
  const db = () => admin.firestore();
  const FieldValue = admin.firestore.FieldValue;

  async function cacheActivity(customer, state) {
    const rideSnap = await db()
      .collection("rides")
      .where("customerId", "==", customer.uid)
      .orderBy("createdAt", "desc")
      .limit(1)
      .get();
    const lastRide = rideSnap.empty ? null : rideSnap.docs[0].get("createdAt");
    const ride = rideSnap.empty ? {} : rideSnap.docs[0].data() || {};
    const patch = {
      userId: customer.uid,
      name: String(customer.name || state.name || ""),
      phone: String(customer.phone || state.phone || ""),
      districtId: String(ride.districtId || customer.lastBookedDistrictId || state.districtId || ""),
      registeredAt: customer.createdAt || state.registeredAt || null,
      activityCheckedAt: FieldValue.serverTimestamp(),
      noRidesFound: !lastRide,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (lastRide) patch.lastRideRequestedAt = lastRide;
    await db().collection("inactiveFollowupState").doc(customer.uid).set(patch, { merge: true });
    return { ...state, ...patch, lastRideRequestedAt: lastRide || state.lastRideRequestedAt || null };
  }

  async function deliver({ customer, state, config, decision, now }) {
    const template = chooseTemplate(config, customer);
    const message = renderFollowupMessage(template, customer.name);
    const messageRef = db().collection("support_messages").doc(decision.messageId);
    const stateRef = db().collection("inactiveFollowupState").doc(customer.uid);
    const created = await db().runTransaction(async (tx) => {
      const existing = await tx.get(messageRef);
      if (existing.exists) return false;
      const latest = await tx.get(stateRef);
      const latestState = latest.exists ? latest.data() || {} : {};
      const again = planInactiveFollowup({
        now,
        config,
        customer,
        state: { ...state, ...latestState },
        mode: "manual",
      });
      if (again.action !== "send") return false;
      tx.set(messageRef, {
        userId: customer.uid,
        userRole: "customer",
        userName: String(customer.name || ""),
        phone: String(customer.phone || ""),
        message,
        isFromManager: true,
        status: "open",
        autoKind: "inactive_followup",
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.set(stateRef, {
        userId: customer.uid,
        name: String(customer.name || ""),
        phone: String(customer.phone || ""),
        districtId: String(state.districtId || customer.lastBookedDistrictId || ""),
        registeredAt: customer.createdAt || state.registeredAt || null,
        lastFollowupAt: FieldValue.serverTimestamp(),
        lastFollowupMessageId: decision.messageId,
        followupCount: FieldValue.increment(1),
        status: "sent",
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return true;
    });
    if (!created) return { action: "skip", reason: "duplicate" };
    const locale = String(customer.appLocale || "").toLowerCase();
    const title = locale.startsWith("en")
      ? "We miss you at Hello Tuk-Tuk"
      : "نفتقدك في Hello Tuk-Tuk";
    await sendToToken(
      customer.fcmToken,
      title,
      message.slice(0, 180),
      { type: "inactive_followup", userId: customer.uid },
      "default",
      { collapseKey: `inactive_${customer.uid}`, ttlMs: 24 * 60 * 60 * 1000 },
    );
    return { action: "sent", messageId: decision.messageId };
  }

  async function rememberListStatus(customer, state, decision) {
    const stateRef = db().collection("inactiveFollowupState").doc(customer.uid);
    const lastSent = toDate(state.lastFollowupAt);
    const cameBack = decision.anchor && lastSent && decision.anchor > lastSent
      && (state.status === "sent" || state.status === "replied" || state.status === "due");
    let status = state.status || "";
    if (cameBack) status = "returned";
    else if (decision.action === "send") status = state.status === "sent" ? "sent" : "due";
    else if (decision.reason === "opted_out") status = "opted_out";
    else if (!status) return;
    if (status === state.status) return;
    await stateRef.set({
      userId: customer.uid,
      name: String(customer.name || state.name || ""),
      phone: String(customer.phone || state.phone || ""),
      districtId: String(state.districtId || customer.lastBookedDistrictId || ""),
      status,
      ...(cameBack ? { returnedAt: FieldValue.serverTimestamp() } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }

  async function loadCustomers(userIds) {
    if (Array.isArray(userIds) && userIds.length > 0) {
      const ids = userIds.map((id) => String(id || "").trim()).filter(Boolean).slice(0, 50);
      const refs = ids.map((id) => db().collection("users").doc(id));
      const snaps = refs.length ? await db().getAll(...refs) : [];
      return snaps.filter((snap) => snap.exists).map((snap) => ({ uid: snap.id, ...snap.data() }));
    }
    const snap = await db().collection("users").where("role", "==", "customer").limit(500).get();
    return snap.docs.map((doc) => ({ uid: doc.id, ...doc.data() }));
  }

  async function runInactiveFollowup({ now = new Date(), mode = "automatic", userIds = null }) {
    const configSnap = await db().collection("config").doc("inactiveFollowup").get();
    const config = normalizeInactiveFollowupConfig(configSnap.data() || {});
    if (mode === "automatic" && (!config.enabled || !config.automatic || !withinSendWindow(now, config))) {
      return {
        ok: true,
        skipped: !config.enabled ? "disabled" : (!config.automatic ? "manual_only" : "outside_send_window"),
      };
    }
    if (mode === "manual" && !config.enabled) return { ok: true, skipped: "disabled" };

    const customers = await loadCustomers(userIds);
    const refs = customers.map((customer) => db().collection("inactiveFollowupState").doc(customer.uid));
    const states = refs.length ? await db().getAll(...refs) : [];
    const stateById = new Map(states.map((snap) => [snap.id, snap.exists ? snap.data() || {} : {}]));
    const summary = { considered: customers.length, sent: 0, skipped: 0, lookedUp: 0 };
    for (const customer of customers) {
      let state = stateById.get(customer.uid) || {};
      let decision = planInactiveFollowup({ now, config, customer, state, mode });
      if (decision.action === "lookup") {
        state = await cacheActivity(customer, state);
        stateById.set(customer.uid, state);
        summary.lookedUp += 1;
        decision = planInactiveFollowup({ now, config, customer, state, mode });
      }
      if (decision.action === "send" && mode !== "preview") {
        const result = await deliver({ customer, state, config, decision, now });
        if (result.action === "sent") summary.sent += 1;
        else summary.skipped += 1;
        continue;
      }
      if (mode === "preview" || decision.reason === "recent_activity") {
        await rememberListStatus(customer, state, decision);
      }
      summary.skipped += 1;
    }
    if (mode === "automatic") {
      await db().collection("inactiveFollowupRuns").doc(baghdadParts(now).dateKey).set({
        ...summary,
        finishedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    return { ok: true, ...summary };
  }

  const inactiveFollowupSweep = functions
    .runWith({ timeoutSeconds: 300 })
    .pubsub.schedule("every 15 minutes")
    .timeZone("Asia/Baghdad")
    .onRun(async () => {
      const result = await runInactiveFollowup({ mode: "automatic" });
      functions.logger.info("inactiveFollowupSweep", result);
      return null;
    });

  const saveInactiveFollowupConfig = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["supportInbox"]);
    const config = normalizeInactiveFollowupConfig(data || {});
    await db().collection("config").doc("inactiveFollowup").set({
      ...config,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
    });
    await writeAdminAuditLog({
      adminId: context.auth.uid,
      action: "inactive_followup_config",
      entityType: "config",
      entityId: "inactiveFollowup",
      details: {
        enabled: config.enabled,
        automatic: config.automatic,
        inactiveDays: config.inactiveDays,
        frequencyDays: config.frequencyDays,
      },
    });
    return { ok: true, config };
  });

  const sendInactiveFollowups = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["supportInbox"]);
    const userIds = Array.isArray(data?.userIds) ? data.userIds : null;
    const result = await runInactiveFollowup({ mode: "manual", userIds });
    await writeAdminAuditLog({
      adminId: context.auth.uid,
      action: "inactive_followup_manual_send",
      entityType: "inactiveFollowup",
      entityId: userIds ? userIds.join(",").slice(0, 200) : "due",
      details: result,
    });
    return result;
  });

  const previewInactiveFollowups = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["supportInbox"]);
    return runInactiveFollowup({
      mode: "preview",
      userIds: Array.isArray(data?.userIds) ? data.userIds : null,
    });
  });

  const setInactiveFollowupOptOut = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const requestedId = String(data?.userId || context.auth.uid);
    const optedOut = data?.optedOut !== false;
    if (requestedId !== context.auth.uid) {
      await assertAdminPermissionAny(context, ["supportInbox"]);
    }
    await db().collection("inactiveFollowupState").doc(requestedId).set({
      userId: requestedId,
      optedOut,
      status: optedOut ? "opted_out" : "watching",
      updatedAt: FieldValue.serverTimestamp(),
      ...(optedOut ? { optedOutAt: FieldValue.serverTimestamp() } : {}),
    }, { merge: true });
    return { ok: true, optedOut };
  });

  const onSupportReplyForInactiveFollowup = functions.firestore
    .document("support_messages/{messageId}")
    .onCreate(async (snap) => {
      const message = snap.data() || {};
      if (message.isFromManager === true || message.autoKind === "inactive_followup") return null;
      const userId = String(message.userId || "");
      if (!userId) return null;
      const ref = db().collection("inactiveFollowupState").doc(userId);
      const state = await ref.get();
      if (!state.exists) return null;
      const patch = {
        lastReplyAt: FieldValue.serverTimestamp(),
        lastReplyMessageId: snap.id,
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (isOptOutReply(message.message)) {
        patch.optedOut = true;
        patch.status = "opted_out";
        patch.optedOutAt = FieldValue.serverTimestamp();
      } else if (state.data()?.status === "sent") {
        patch.status = "replied";
      }
      await ref.set(patch, { merge: true });
      return null;
    });

  return {
    noteCustomerRideRequested,
    inactiveFollowupSweep,
    saveInactiveFollowupConfig,
    sendInactiveFollowups,
    previewInactiveFollowups,
    setInactiveFollowupOptOut,
    onSupportReplyForInactiveFollowup,
  };
}

module.exports = { createInactiveFollowupModule, noteCustomerRideRequested };
