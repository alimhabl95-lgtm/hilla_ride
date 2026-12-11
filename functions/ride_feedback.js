const CUSTOMER_REASONS = [
  { id: "price_high", labelAr: "سعر المشوار مرتفع", labelEn: "The fare is too high" },
  { id: "driver_late", labelAr: "تأخر السائق", labelEn: "The driver was late" },
  { id: "no_driver", labelAr: "لم يتم العثور على سائق", labelEn: "No driver was found" },
  { id: "changed_mind", labelAr: "غيرت رأيي", labelEn: "I changed my mind" },
  { id: "booked_by_mistake", labelAr: "حجزت بالغلط", labelEn: "I booked by mistake" },
  { id: "app_problem", labelAr: "واجهت مشكلة بالتطبيق", labelEn: "I had a problem with the app" },
  { id: "other_transport", labelAr: "وجدت وسيلة نقل أخرى", labelEn: "I found another way to travel" },
  { id: "other", labelAr: "سبب آخر", labelEn: "Another reason" },
];

const DRIVER_REASONS = [
  { id: "customer_far", labelAr: "الزبون بعيد", labelEn: "The customer is too far" },
  { id: "location_unclear", labelAr: "الموقع غير واضح", labelEn: "The location is unclear" },
  { id: "vehicle_unavailable", labelAr: "المركبة غير متاحة", labelEn: "The vehicle is not available" },
  { id: "changed_mind", labelAr: "غيرت رأيي", labelEn: "I changed my mind" },
  { id: "app_problem", labelAr: "واجهت مشكلة بالتطبيق", labelEn: "I had a problem with the app" },
  { id: "other", labelAr: "سبب آخر", labelEn: "Another reason" },
];

const DEFAULT_CAMPAIGNS = {
  postRide: {
    enabled: true,
    titleAr: "شكراً لاختيارك هلو تكتك",
    bodyAr:
      "شكراً لاختيارك هلو تكتك 💚 نتمنى كان مشوارك مريح. يهمنا رأيك حتى نطور خدمتنا ونقدم لك تجربة أفضل.",
    titleEn: "Thank you for choosing Hello TukTuk",
    bodyEn:
      "Thank you for choosing Hello TukTuk. We hope the ride was comfortable. Your opinion helps us improve.",
  },
  customerCancel: {
    enabled: true,
    titleAr: "لماذا ألغيت المشوار؟",
    bodyAr: "يمكنك إخبارنا بالسبب. المشاركة اختيارية.",
    titleEn: "Why did you cancel?",
    bodyEn: "You can tell us why. This is optional.",
    reasons: CUSTOMER_REASONS,
  },
  driverCancel: {
    enabled: true,
    titleAr: "لماذا رفضت أو ألغيت المشوار؟",
    bodyAr: "يمكنك إخبارنا بالسبب. المشاركة اختيارية.",
    titleEn: "Why did you reject or cancel?",
    bodyEn: "You can tell us why. This is optional.",
    reasons: DRIVER_REASONS,
  },
};

function idList(value) {
  return (Array.isArray(value) ? value : []).map((item) => String(item || ""));
}

function feedbackEvent(before, after) {
  const prev = String((before && before.status) || "");
  const next = String((after && after.status) || "");
  const by = String((after && after.cancelledBy) || "").trim().toLowerCase();
  const reason = String((after && after.cancelReason) || "").trim().toLowerCase();
  if (next === "expired" || by === "system" || reason === "no_driver_available") {
    return null;
  }
  if (next === "completed" && prev !== "completed") {
    const userId = String((after && after.customerId) || "").trim();
    if (!userId) return null;
    return { kind: "post_ride", userId, role: "customer" };
  }
  if (next === "cancelled" && prev !== "cancelled") {
    if (by === "customer") {
      const userId = String(after.customerId || "").trim();
      if (!userId) return null;
      return { kind: "customer_cancel", userId, role: "customer" };
    }
    if (by === "driver") {
      const userId = String(after.driverId || "").trim();
      if (!userId) return null;
      return { kind: "driver_cancel", userId, role: "driver" };
    }
    return null;
  }
  const previousCancel = String((before && before.lastDriverCancelId) || "");
  const nextCancel = String((after && after.lastDriverCancelId) || "");
  if (
    nextCancel &&
    nextCancel !== previousCancel &&
    next !== "cancelled" &&
    next !== "completed" &&
    next !== "expired"
  ) {
    return { kind: "driver_cancel", userId: nextCancel, role: "driver" };
  }
  const beforeRejected = new Set(idList(before && before.rejectedDriverIds));
  const added = idList(after && after.rejectedDriverIds).filter(
    (id) => id && !beforeRejected.has(id),
  );
  if (
    added.length > 0 &&
    next !== "cancelled" &&
    next !== "completed" &&
    next !== "expired"
  ) {
    return { kind: "driver_reject", userId: added[added.length - 1], role: "driver" };
  }
  return null;
}

function feedbackDocId(rideId, event) {
  if (event.kind === "post_ride") return `${rideId}_post_ride`;
  if (event.kind === "customer_cancel") return `${rideId}_customer_cancel`;
  return `${rideId}_${event.kind}_${event.userId}`;
}

function campaignKey(kind) {
  if (kind === "post_ride") return "postRide";
  if (kind === "customer_cancel") return "customerCancel";
  return "driverCancel";
}

function mergeCampaigns(stored) {
  const source = stored && typeof stored === "object" ? stored : {};
  const merged = {};
  for (const key of Object.keys(DEFAULT_CAMPAIGNS)) {
    const base = DEFAULT_CAMPAIGNS[key];
    const remote = source[key] && typeof source[key] === "object" ? source[key] : {};
    merged[key] = {
      ...base,
      ...remote,
      enabled: remote.enabled !== false && base.enabled !== false
        ? remote.enabled !== false
        : false,
      reasons: Array.isArray(remote.reasons) && remote.reasons.length
        ? remote.reasons
        : base.reasons,
    };
    if (remote.enabled === false) merged[key].enabled = false;
  }
  return merged;
}

function createRideFeedback({ functions, admin, sendToToken, assertAdminPermissionAny }) {
  const db = () => admin.firestore();

  async function campaigns() {
    const snap = await db().collection("config").doc("feedbackCampaigns").get();
    return mergeCampaigns(snap.exists ? snap.data() : null);
  }

  const onRideFeedback = functions.firestore
    .document("rides/{rideId}")
    .onUpdate(async (change, context) => {
      const before = change.before.data() || {};
      const after = change.after.data() || {};
      const event = feedbackEvent(before, after);
      if (!event) return null;
      const rideId = String(context.params.rideId || "");
      const docId = feedbackDocId(rideId, event);
      const config = await campaigns();
      const campaign = config[campaignKey(event.kind)];
      if (!campaign || campaign.enabled === false) return null;
      const ref = db().collection("ride_feedback").doc(docId);
      const invite = {
        rideId,
        userId: event.userId,
        role: event.role,
        kind: event.kind,
        customerId: String(after.customerId || ""),
        driverId: String(after.driverId || event.userId || ""),
        districtId: String(after.districtId || ""),
        subDistrictId: String(after.subDistrictId || ""),
        status: "pending",
        needsFollowUp: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      try {
        await ref.create(invite);
      } catch (error) {
        const code = error && error.code;
        if (code === 6 || code === "already-exists") return null;
        throw error;
      }
      await db()
        .collection("users")
        .doc(event.userId)
        .collection("feedback_invites")
        .doc(docId)
        .set(invite, { merge: true });
      try {
        const user = await db().collection("users").doc(event.userId).get();
        let token = String((user.data() && user.data().fcmToken) || "");
        if (event.role === "driver") {
          const driver = await db().collection("drivers").doc(event.userId).get();
          token = String((driver.data() && driver.data().fcmToken) || token);
        }
        const locale = String((user.data() && user.data().appLocale) || "ar");
        const arabic = !locale.startsWith("en");
        await sendToToken(
          token,
          arabic ? campaign.titleAr : campaign.titleEn,
          arabic ? campaign.bodyAr : campaign.bodyEn,
          {
            type: "feedback_invite",
            rideId,
            feedbackId: docId,
            kind: event.kind,
          },
          "customer_ride_accepted",
        );
      } catch (error) {
        functions.logger.warn("feedback push failed", {
          rideId,
          message: error && error.message ? error.message : String(error),
        });
      }
      return null;
    });

  const submitRideFeedback = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const feedbackId = String(data.feedbackId || "").trim();
    const rating = Math.trunc(Number(data.rating) || 0);
    const comment = String(data.comment || "").trim().slice(0, 500);
    const reasonId = String(data.reasonId || "").trim().slice(0, 40);
    if (!feedbackId) {
      throw new functions.https.HttpsError("invalid-argument", "feedback_required");
    }
    const ref = db().collection("ride_feedback").doc(feedbackId);
    await db().runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) {
        throw new functions.https.HttpsError("not-found", "feedback_not_found");
      }
      const row = snap.data() || {};
      if (String(row.userId || "") !== context.auth.uid) {
        throw new functions.https.HttpsError("permission-denied", "Not your feedback.");
      }
      if (String(row.status || "") === "submitted") return;
      const kind = String(row.kind || "");
      if (kind === "post_ride" && (rating < 1 || rating > 5)) {
        throw new functions.https.HttpsError("invalid-argument", "rating_required");
      }
      const needsFollowUp =
        (rating > 0 && rating <= 2) || reasonId === "app_problem";
      tx.set(
        ref,
        {
          status: "submitted",
          rating: rating >= 1 && rating <= 5 ? rating : admin.firestore.FieldValue.delete(),
          reasonId,
          comment,
          needsFollowUp,
          submittedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      tx.set(
        db().collection("users").doc(context.auth.uid).collection("feedback_invites").doc(feedbackId),
        { status: "submitted", needsFollowUp },
        { merge: true },
      );
      if (kind === "post_ride" && rating >= 1) {
        const rideRef = db().collection("rides").doc(String(row.rideId || ""));
        const rideSnap = await tx.get(rideRef);
        const ride = rideSnap.data() || {};
        if (rideSnap.exists && ride.driverRating == null && String(ride.customerId || "") === context.auth.uid) {
          tx.update(rideRef, {
            driverRating: rating,
            driverFeedback: comment,
            ratedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          const driverId = String(ride.driverId || "");
          if (driverId) {
            const driverRef = db().collection("drivers").doc(driverId);
            const driverSnap = await tx.get(driverRef);
            const driverData = driverSnap.data() || {};
            const oldCount = Number(driverData.ratingCount) || 0;
            const oldRating = Number(driverData.rating);
            const base = Number.isFinite(oldRating) ? oldRating : 5;
            const newCount = oldCount + 1;
            tx.update(driverRef, {
              rating: (base * oldCount + rating) / newCount,
              ratingCount: newCount,
            });
          }
        }
      }
    });
    return { ok: true };
  });

  const dismissRideFeedback = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const feedbackId = String(data.feedbackId || "").trim();
    if (!feedbackId) return { ok: true };
    const ref = db().collection("ride_feedback").doc(feedbackId);
    const snap = await ref.get();
    if (!snap.exists || String(snap.get("userId") || "") !== context.auth.uid) {
      return { ok: true };
    }
    if (String(snap.get("status") || "") === "submitted") return { ok: true };
    const patch = {
      status: "dismissed",
      dismissedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    await ref.set(patch, { merge: true });
    await db()
      .collection("users")
      .doc(context.auth.uid)
      .collection("feedback_invites")
      .doc(feedbackId)
      .set(patch, { merge: true });
    return { ok: true };
  });

  const adminSaveFeedbackCampaigns = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["notifications", "supportInbox", "appSettings"]);
    const current = await campaigns();
    const next = mergeCampaigns({ ...current, ...(data && data.campaigns) });
    await db().collection("config").doc("feedbackCampaigns").set({
      ...next,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ok: true };
  });

  return {
    onRideFeedback,
    submitRideFeedback,
    dismissRideFeedback,
    adminSaveFeedbackCampaigns,
  };
}

module.exports = {
  CUSTOMER_REASONS,
  DRIVER_REASONS,
  DEFAULT_CAMPAIGNS,
  feedbackEvent,
  feedbackDocId,
  mergeCampaigns,
  createRideFeedback,
};
