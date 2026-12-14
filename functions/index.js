const { readOptionalDriverPhoto } = require("./driver_photo");
const functions = require("firebase-functions");
const { onCall } = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

require("dotenv").config();

if (!admin.apps.length) {
  admin.initializeApp();
}

/** Late-bound rewards module (created after applyWalletDelta). */
const rewardsRuntime = { mod: null };
const promotionsRuntime = { mod: null };

const AUTH_ADMIN_SERVICE_ACCOUNT =
  "firebase-adminsdk-fbsvc@hello-tiktok-57dc5.iam.gserviceaccount.com";

function authAdminCallable(handler) {
  return functions
    .runWith({ serviceAccount: AUTH_ADMIN_SERVICE_ACCOUNT })
    .https.onCall(handler);
}

(function hydrateTwilioEnvironment() {
  try {
    const cfg = functions.config().twilio || {};
    if (!process.env.TWILIO_ACCOUNT_SID && cfg.account_sid) {
      process.env.TWILIO_ACCOUNT_SID = cfg.account_sid;
    }
    if (!process.env.TWILIO_AUTH_TOKEN && cfg.auth_token) {
      process.env.TWILIO_AUTH_TOKEN = cfg.auth_token;
    }
    if (!process.env.TWILIO_VERIFY_SERVICE_SID && cfg.verify_service_sid) {
      process.env.TWILIO_VERIFY_SERVICE_SID = cfg.verify_service_sid;
    }
  } catch (_) {
    // Runtime config may be unavailable locally.
  }
})();

const { normalizeAppLocale, ridePushCopy, chatPushCopy } = require("./notification_copy");
const {
  evaluateLowBalanceAlert,
  walletLowBalanceCopy,
  utcDayKey,
} = require("./wallet_low_balance");
const {
  isWalletRideSuspended,
  evaluateRideSuspendTransition,
  walletRideSuspendCopy,
} = require("./wallet_ride_suspend");
const { assertAdminCustomerPassword } = require("./admin_customer_password");
const {
  assertIraqiMobileNormalized,
  syntheticAuthEmailFromPhone,
  phoneConflictForUid,
  classifyAccountRole,
  isDriverTarget,
  resolveAdminPasswordReset,
} = require("./admin_account_ops");
const { createReferralProgramme, VERSION: REFERRAL_VERSION } = require("./referrals");
const { createReferralRewardNotifier } = require("./referral_notifications");
const {
  normalizePlatformPercent,
  resolveStoredPlatformPercent,
} = require("./commission_config");
const {
  UNACCEPTED_RIDE_MAX_AGE_MS,
  shouldExpireUnacceptedRide,
  expireRideUpdateFields,
  isNoDriverExpiry,
} = require("./ride_request_expiry");
const { driverFreeRideCompensationIqd } = require("./promotions");
const { createCampaignOps, settlement: campaignSettlement } = require("./promotional_campaigns");
const { classifyPhoneAccounts, iraqiPhoneVariants, lookupWindowAllows, canonicalIraqiMobile } = require("./customer_account_lookup");

const {
  createSendWhatsAppOtp,
  createVerifyWhatsAppOtp,
  createSignUpWithVerifiedPhone,
  runSignUpWithVerifiedPhone,
  getSignupPromoFields,
  authEmailFromPhoneKey,
} = require("./whatsapp_otp");

const sendWhatsAppOtpV1 = createSendWhatsAppOtp(normalizePhone);
const verifyWhatsAppOtpV1 = createVerifyWhatsAppOtp(normalizePhone);
const signUpWithVerifiedPhoneV1 = createSignUpWithVerifiedPhone(normalizePhone);

async function sendToToken(token, title, body, data = {}, soundName, options = {}) {
  if (!token) return false;
  try {
    const isBroadcast = data.type === "admin_broadcast";
    const dataOnly = options.dataOnly === true;
    const isDriverAlert =
      soundName === "driver_alert" ||
      soundName === "driver_ride_request" ||
      soundName === "ride_alert_chord" ||
      soundName === "ride_alert_loud";
    const isChat = soundName === "chat_message";
    const isCustomerAlert = soundName === "customer_ride_accepted";
    const channelId = isBroadcast
      ? "admin_announcements_v3"
      : isDriverAlert
        ? "driver_ride_requests_v18_default"
        : isChat
          ? "ride_chat_messages_v7_alert"
          : isCustomerAlert
            ? "customer_ride_updates_v9_default"
            : "general_updates_v3";
    // Every alert uses the phone's own sound. A custom filename would keep
    // playing on iOS even after the file is removed from a newer build.
    const apnsSound = "default";
    const payloadData = Object.fromEntries(
      Object.entries({ ...data, title, body }).map(([key, value]) => [
        key,
        String(value),
      ]),
    );

    const collapseKey = options.collapseKey ? String(options.collapseKey) : "";
    const ttlMs = Number(options.ttlMs) > 0 ? Number(options.ttlMs) : 0;
    const message = {
      token,
      data: payloadData,
      android: {
        priority: "high",
        ...(ttlMs ? { ttl: ttlMs } : {}),
        ...(collapseKey ? { collapseKey } : {}),
      },
      apns: {
        headers: {
          "apns-priority": dataOnly ? "5" : "10",
          "apns-push-type": dataOnly ? "background" : "alert",
          ...(collapseKey ? { "apns-collapse-id": collapseKey } : {}),
          ...(ttlMs
            ? {
                "apns-expiration": String(
                  Math.floor(Date.now() / 1000) + Math.ceil(ttlMs / 1000),
                ),
              }
            : {}),
        },
        payload: {
          aps: dataOnly
            ? { "content-available": 1 }
            : {
                alert: { title, body },
                sound: apnsSound,
                badge: 1,
                "interruption-level": "active",
              },
        },
      },
    };

    // Android shows a system banner only when the named channel already
    // exists. Ride and chat alerts were disappearing behind other apps
    // because that banner never appeared, and the app then skipped its own.
    // A data message lets the installed app post one local notification with
    // the phone's default sound. iOS still receives a normal alert.
    const androidData = !dataOnly && (isDriverAlert || isChat);
    if (!dataOnly && !androidData) {
      message.notification = { title, body };
      message.android.notification = {
        channelId,
        defaultSound: true,
        defaultVibrateTimings: true,
        priority: "max",
        visibility: "public",
        ticker: title,
        clickAction: "FLUTTER_NOTIFICATION_CLICK",
        ...(collapseKey ? { tag: collapseKey } : {}),
      };
    }

    await admin.messaging().send(message);
    return true;
  } catch (error) {
    const messageText = String(error && error.message ? error.message : error);
    functions.logger.error("FCM send failed", { token, soundName, error: messageText });
    if (/not.?registered|registration-token-not-registered/i.test(messageText)) {
      await forgetPushToken(token);
    }
    return false;
  }
}

async function forgetPushToken(token) {
  const db = admin.firestore();
  for (const name of ["users", "drivers"]) {
    const snap = await db.collection(name).where("fcmToken", "==", token).limit(5).get();
    for (const doc of snap.docs) {
      await doc.ref.set(
        { fcmToken: admin.firestore.FieldValue.delete(), fcmTokenInvalidAt: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true },
      );
    }
  }
}

const RIDE_OFFER_TTL_MS = 120 * 1000;
const { pointInsideSub } = require("./driver_work_area");
const assignedAreaCache = new Map();

async function assignedAreaDoc(subId) {
  const id = String(subId || "").trim();
  if (!id) return null;
  const cached = assignedAreaCache.get(id);
  if (cached && Date.now() - cached.at < 10 * 60 * 1000) return cached.sub;
  const snap = await admin.firestore().collection("serviceSubDistricts").doc(id).get();
  const sub = snap.exists ? snap.data() : null;
  assignedAreaCache.set(id, { sub, at: Date.now() });
  return sub;
}

async function driverEligibleForRideOffer(driverData, ride) {
  if (!driverData || driverData.isOnline !== true) return false;
  if (driverData.hasActiveRide === true) return false;
  if (driverData.isBlocked === true || driverData.isRemoved === true) return false;
  if (String(driverData.approvalStatus || "") !== "approved") return false;
  if (driverData.isFakeDriver === true && driverData.autoAcceptRides === true) {
    return false;
  }
  const rideSub = String(ride.subDistrictId || "").trim();
  const driverSub = String(driverData.assignedSubDistrictId || "").trim();
  if (!rideSub || driverSub !== rideSub) return false;
  const area = await assignedAreaDoc(driverSub);
  return pointInsideSub(area, Number(driverData.latitude), Number(driverData.longitude));
}

async function resolveDriverPushToken(driverId, driverData) {
  const direct = String((driverData && driverData.fcmToken) || "").trim();
  if (direct) return direct;
  const userDoc = await admin.firestore().collection("users").doc(String(driverId)).get();
  return String(userDoc.data()?.fcmToken || "").trim();
}

async function claimRideOfferNotification(rideId, driverId) {
  const rideRef = admin.firestore().collection("rides").doc(String(rideId));
  const driverKey = String(driverId);
  try {
    return await admin.firestore().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) return false;
      const data = snap.data() || {};
      if (String(data.status || "") !== "matched") return false;
      if (String(data.driverId || "").trim()) return false;
      const offered = (Array.isArray(data.offeredDriverIds) ? data.offeredDriverIds : []).map(String);
      if (!offered.includes(driverKey)) return false;
      const rejected = (Array.isArray(data.rejectedDriverIds) ? data.rejectedDriverIds : []).map(String);
      if (rejected.includes(driverKey)) return false;
      const notified = (Array.isArray(data.notifiedDriverIds) ? data.notifiedDriverIds : []).map(String);
      if (notified.includes(driverKey)) return false;
      const matchedAt = data.matchedAt;
      if (matchedAt && typeof matchedAt.toMillis === "function") {
        if (Date.now() - matchedAt.toMillis() > 3 * 60 * 1000) return false;
      }
      tx.set(
        rideRef,
        { notifiedDriverIds: admin.firestore.FieldValue.arrayUnion(driverKey) },
        { merge: true },
      );
      return true;
    });
  } catch (error) {
    functions.logger.error("claimRideOfferNotification failed", { rideId, driverId, error: String(error) });
    return false;
  }
}

async function claimCustomerAcceptPush(rideId) {
  const rideRef = admin.firestore().collection("rides").doc(String(rideId));
  try {
    return await admin.firestore().runTransaction(async (tx) => {
      const snap = await tx.get(rideRef);
      if (!snap.exists) return false;
      const data = snap.data() || {};
      if (data.customerAcceptPushSent === true) return false;
      if (String(data.status || "") !== "accepted") return false;
      if (!String(data.driverId || "").trim()) return false;
      tx.set(
        rideRef,
        {
          customerAcceptPushSent: true,
          customerAcceptPushAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      return true;
    });
  } catch (error) {
    functions.logger.error("claimCustomerAcceptPush failed", { rideId, error: String(error) });
    return false;
  }
}

async function sendDriverRideOffer(driverId, driverData, rideId, ride) {
  if (!(await driverEligibleForRideOffer(driverData, ride))) return false;
  const token = await resolveDriverPushToken(driverId, driverData);
  if (!token) {
    functions.logger.warn("ride offer skipped, missing FCM token", { driverId, rideId });
    return false;
  }
  const claimed = await claimRideOfferNotification(rideId, driverId);
  if (!claimed) return false;
  const offerExpiresAt = Date.now() + RIDE_OFFER_TTL_MS;
  let locale = driverData && driverData.appLocale;
  if (!locale) {
    const userDoc = await admin.firestore().collection("users").doc(String(driverId)).get();
    locale = userDoc.data() && userDoc.data().appLocale;
  }
  const coveredByCompany =
    ride?.loyaltyFreeRide === true ||
    String(ride?.promoCode || "").toUpperCase() === "LOYALTY";
  const copy = ridePushCopy(locale, coveredByCompany ? "driver_offer_covered" : "driver_offer");
  const sent = await sendToToken(
    token,
    copy.title,
    copy.body,
    {
      rideId,
      type: "ride_matched",
      offerExpiresAt,
      title: copy.title,
      body: copy.body,
    },
    "driver_alert",
    {
      ttlMs: RIDE_OFFER_TTL_MS,
      collapseKey: `ride_${rideId}_${driverId}`,
    },
  );
  if (!sent) {
    await admin.firestore().collection("rides").doc(String(rideId)).set(
      {
        notifiedDriverIds: admin.firestore.FieldValue.arrayRemove(String(driverId)),
      },
      { merge: true },
    );
  }
  return sent;
}

exports.onRideChatMessage = functions.firestore
  .document("rides/{rideId}/messages/{messageId}")
  .onCreate(async (snap, context) => {
    const data = snap.data() || {};
    const rideId = String(context.params.rideId || "");
    const messageId = String(context.params.messageId || "");
    if (!rideId || !messageId) return null;

    const rideSnap = await admin.firestore().collection("rides").doc(rideId).get();
    if (!rideSnap.exists) return null;
    const ride = rideSnap.data() || {};
    const status = String(ride.status || "");
    if (["cancelled", "completed", "rejected", "expired"].includes(status)) {
      return null;
    }

    const senderId = String(data.senderId || "").trim();
    const senderRole = String(data.senderRole || "").trim();
    const customerId = String(ride.customerId || "").trim();
    const driverId = String(ride.driverId || "").trim();
    let recipientId = "";
    let recipientRole = "";
    if (senderRole === "customer" || (customerId && senderId === customerId)) {
      recipientId = driverId;
      recipientRole = "driver";
    } else if (senderRole === "driver" || (driverId && senderId === driverId)) {
      recipientId = customerId;
      recipientRole = "customer";
    }
    if (!recipientId || recipientId === senderId) return null;

    const userSnap = await admin.firestore().collection("users").doc(recipientId).get();
    const userData = userSnap.data() || {};
    let token = String(userData.fcmToken || "").trim();
    let locale = userData.appLocale;
    if (recipientRole === "driver") {
      const driverSnap = await admin.firestore().collection("drivers").doc(recipientId).get();
      const driverData = driverSnap.data() || {};
      token = String(driverData.fcmToken || token).trim();
      locale = driverData.appLocale || locale;
      if (driverData.isRemoved === true) return null;
    }
    if (!token) {
      functions.logger.warn("chat push skipped, missing FCM token", {
        rideId,
        recipientId,
      });
      return null;
    }

    const isVoice =
      String(data.type || "") === "voice" || String(data.voiceUrl || "").trim().length > 0;
    const copy = chatPushCopy(locale, data.senderName, data.text, isVoice);
    await sendToToken(
      token,
      copy.title,
      copy.body,
      {
        type: "chat_message",
        rideId,
        messageId,
        recipientRole,
        title: copy.title,
        body: copy.body,
      },
      "chat_message",
      {
        ttlMs: 60 * 60 * 1000,
        collapseKey: `chat_${rideId}_${messageId}`,
      },
    );
    return null;
  });

function encodeGeohash(latitude, longitude, precision = 6) {
  const base32 = "0123456789bcdefghjkmnpqrstuvwxyz";
  let latMin = -90;
  let latMax = 90;
  let lngMin = -180;
  let lngMax = 180;
  let hash = "";
  let bit = 0;
  let ch = 0;
  let isLng = true;
  while (hash.length < precision) {
    if (isLng) {
      const mid = (lngMin + lngMax) / 2;
      if (longitude >= mid) {
        ch = (ch << 1) + 1;
        lngMin = mid;
      } else {
        ch <<= 1;
        lngMax = mid;
      }
    } else {
      const mid = (latMin + latMax) / 2;
      if (latitude >= mid) {
        ch = (ch << 1) + 1;
        latMin = mid;
      } else {
        ch <<= 1;
        latMax = mid;
      }
    }
    isLng = !isLng;
    bit += 1;
    if (bit === 5) {
      hash += base32[ch];
      bit = 0;
      ch = 0;
    }
  }
  return hash;
}

function deriveOperationalStatus(driverData, rideStatus) {
  const isOnline = driverData.isOnline === true;
  const hasActiveRide = driverData.hasActiveRide === true;
  if (!isOnline) return "offline";
  if (!hasActiveRide) return "available";
  switch (String(rideStatus || "")) {
    case "matched":
      return "rideOffered";
    case "accepted":
      return "arrivingPickup";
    case "inProgress":
    case "awaitingCashPayment":
      return "onTrip";
    case "completed":
      return "completed";
    default:
      return "rideAccepted";
  }
}

async function syncMapPresenceFromDriver(driverId, driverData, rideStatus) {
  const db = admin.firestore();
  const presenceRef = db.collection("mapPresence").doc(driverId);
  if (!driverData) {
    await presenceRef.delete().catch(() => null);
    return;
  }

  const lat = Number(driverData.latitude);
  const lng = Number(driverData.longitude);
  const isOnline = driverData.isOnline === true;
  const approved = String(driverData.approvalStatus || "") === "approved";
  const blocked = driverData.isBlocked === true || driverData.isRemoved === true;
  const walletSuspended = isWalletRideSuspended({
    balanceIqd: driverData.walletBalanceIqd,
    minBalanceIqd: 1,
    walletStatus: driverData.walletStatus,
  });
  const explicitStatus = String(driverData.operationalStatus || "").trim();
  const status =
    explicitStatus ||
    deriveOperationalStatus(driverData, rideStatus);

  // Empty/blocked wallet: hide from customer available map. Ongoing trips use
  // ride docs, not available presence, so accepted rides stay intact.
  const assignedSub = String(driverData.assignedSubDistrictId || "").trim();
  const assignedArea = assignedSub ? await assignedAreaDoc(assignedSub) : null;
  const insideAssignedArea = pointInsideSub(assignedArea, lat, lng);
  const shouldPublish =
    isOnline &&
    approved &&
    !blocked &&
    !walletSuspended &&
    Number.isFinite(lat) &&
    Number.isFinite(lng) &&
    insideAssignedArea &&
    status === "available";

  if (!shouldPublish) {
    // Keep a tombstone offline/busy doc out of available queries by deleting.
    await presenceRef.delete().catch(() => null);
    if (explicitStatus !== status && driverData) {
      await db
        .collection("drivers")
        .doc(driverId)
        .set({ operationalStatus: status }, { merge: true })
        .catch(() => null);
    }
    return;
  }

  const geohash =
    String(driverData.geohash || "").trim() || encodeGeohash(lat, lng);

  await presenceRef.set(
    {
      providerId: driverId,
      role: "driver",
      serviceType: "ride",
      status: "available",
      latitude: lat,
      longitude: lng,
      heading: Number(driverData.heading) || 0,
      geohash,
      vehicleType: String(driverData.vehicleType || "tukTuk"),
      displayName: String(driverData.name || ""),
      photoUrl: String(driverData.profilePhotoUrl || ""),
      rating: Number(driverData.rating) || 5,
      phone: String(driverData.phone || ""),
      locationUpdatedAt:
        driverData.locationUpdatedAt ||
        admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
}

exports.onDriverWritten = functions.firestore
  .document("drivers/{driverId}")
  .onWrite(async (change, context) => {
    const driverId = context.params.driverId;
    if (!change.after.exists) {
      await admin
        .firestore()
        .collection("mapPresence")
        .doc(driverId)
        .delete()
        .catch(() => null);
      return null;
    }
    await syncMapPresenceFromDriver(driverId, change.after.data() || {});
    return null;
  });

exports.cleanupStaleMapPresence = functions.pubsub
  .schedule("every 15 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const cutoff = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() - 60 * 1000),
    );
    const snapshot = await db
      .collection("mapPresence")
      .where("locationUpdatedAt", "<", cutoff)
      .limit(200)
      .get();
    if (snapshot.empty) return null;
    const batch = db.batch();
    snapshot.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
    functions.logger.info("cleanupStaleMapPresence", {
      deleted: snapshot.size,
    });
    return null;
  });

exports.privacyMaintenance = functions.pubsub
  .schedule("every 60 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const bucket = admin.storage().bucket();

    let secretsDeleted = 0;
    const secrets = await db.collection("walletWithdrawalSecrets").limit(300).get();
    for (const secret of secrets.docs) {
      const request = await db.collection("walletWithdrawalRequests").doc(secret.id).get();
      const status = String(request.data()?.status || "");
      if (!request.exists || CLOSED_WITHDRAWAL_STATUSES.has(status)) {
        await deleteWithdrawalSecret(secret.id);
        secretsDeleted += 1;
      }
    }

    let idLinksRemoved = 0;
    const drivers = await db
      .collection("drivers")
      .where("idPhotoUrl", ">", "")
      .limit(100)
      .get();
    for (const driver of drivers.docs) {
      try {
        const file = bucket.file(`driver_applications/${driver.id}/id_photo.jpg`);
        const [exists] = await file.exists();
        if (exists) {
          await file.setMetadata({ metadata: { firebaseStorageDownloadTokens: null } });
        }
        await driver.ref.update({ idPhotoUrl: admin.firestore.FieldValue.delete() });
        idLinksRemoved += 1;
      } catch (error) {
        functions.logger.warn("privacyMaintenance id link skipped", {
          driverId: driver.id,
          message: error.message,
        });
      }
    }

    functions.logger.info("privacyMaintenance", { secretsDeleted, idLinksRemoved });
    return null;
  });

const { supportTemplateBody } = require("./support_templates");
let supportTemplateCache = { at: 0, data: {} };

async function supportTemplates() {
  if (Date.now() - supportTemplateCache.at < 5 * 60 * 1000) return supportTemplateCache.data;
  try {
    const snap = await admin.firestore().collection("config").doc("supportTemplates").get();
    supportTemplateCache = { at: Date.now(), data: snap.data() || {} };
  } catch (error) {
    functions.logger.warn("support templates unread", { message: error.message });
    supportTemplateCache = { at: Date.now(), data: supportTemplateCache.data || {} };
  }
  return supportTemplateCache.data;
}

async function postRideSupportNotice({ rideId, userId, kind, message, userName, phone }) {
  const rendered = supportTemplateBody(await supportTemplates(), kind, {
    rideId,
    name: userName,
    phone,
  });
  message = rendered || message;
  if (!rideId || !userId || !kind || !message) return;
  const ref = admin.firestore().collection("support_messages").doc(`auto_${rideId}_${kind}`);
  try {
    await ref.create({
      userId,
      userRole: "customer",
      userName: userName || "",
      phone: phone || "",
      message,
      isFromManager: true,
      status: "open",
      rideId,
      autoKind: kind,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (error) {
    if (error.code !== 6) {
      functions.logger.warn("support notice skipped", { rideId, kind, message: error.message });
    }
  }
}

exports.onRideUpdated = functions.firestore
  .document("rides/{rideId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();
    const rideId = context.params.rideId;

    const becameMatched =
      before.status !== "matched" && after.status === "matched";
    const notifyDriversFlag =
      after.notifyDrivers === true && before.notifyDrivers !== true;
    const shouldNotifyDrivers =
      (becameMatched || notifyDriversFlag) &&
      Array.isArray(after.offeredDriverIds) &&
      after.offeredDriverIds.length > 0 &&
      !after.driverId;

    if (shouldNotifyDrivers) {
      const newlyOffered = (after.offeredDriverIds || []).filter((id) => {
        const beforeIds = Array.isArray(before.offeredDriverIds)
          ? before.offeredDriverIds.map(String)
          : [];
        return !beforeIds.includes(String(id));
      });
      const rejectedSet = new Set(
        (Array.isArray(after.rejectedDriverIds) ? after.rejectedDriverIds : []).map(
          String,
        ),
      );
      const notifyTargets = newlyOffered.filter((id) => !rejectedSet.has(String(id)));
      if (rewardsRuntime.mod && notifyTargets.length > 0) {
        try {
          await rewardsRuntime.mod.bumpOfferStats(
            notifyTargets,
            "statsOffersReceived",
          );
        } catch (_) {}
      }
      for (const offeredDriverId of notifyTargets) {
        const driverRef = admin
          .firestore()
          .collection("drivers")
          .doc(String(offeredDriverId));
        const driverDoc = await driverRef.get();
        const driverData = driverDoc.data() || {};
        const rideSub = String(after.subDistrictId || "").trim();
        const driverSub = String(driverData.assignedSubDistrictId || "").trim();
        if (!rideSub || !driverSub || driverSub !== rideSub) {
          continue;
        }
        if (driverData.isFakeDriver && driverData.autoAcceptRides) {
          continue;
        }
        if (!(await driverEligibleForRideOffer(driverData, after))) {
          continue;
        }
        await driverRef.set(
          { operationalStatus: "rideOffered" },
          { merge: true },
        );
        await sendDriverRideOffer(
          offeredDriverId,
          driverData,
          rideId,
          after,
        );
      }
    }

    // Assigned / started / completed status → update driver operationalStatus.
    if (after.driverId && before.status !== after.status) {
      const driverRef = admin
        .firestore()
        .collection("drivers")
        .doc(String(after.driverId));
      const driverDoc = await driverRef.get();
      const driverData = driverDoc.data() || {};
      let nextStatus = null;
      if (after.status === "accepted") nextStatus = "arrivingPickup";
      if (after.status === "inProgress" || after.status === "awaitingCashPayment") {
        nextStatus = "onTrip";
      }
      if (after.status === "completed" || after.status === "cancelled") {
        nextStatus = driverData.isOnline ? "available" : "offline";
      }
      if (nextStatus) {
        await driverRef.set({ operationalStatus: nextStatus }, { merge: true });
      }
    }

    // Offered drivers who were not selected return to available when ride leaves matched.
    if (
      before.status === "matched" &&
      after.status !== "matched" &&
      Array.isArray(before.offeredDriverIds)
    ) {
      const assigned = String(after.driverId || "");
      for (const offeredId of before.offeredDriverIds) {
        if (String(offeredId) === assigned) continue;
        const driverRef = admin
          .firestore()
          .collection("drivers")
          .doc(String(offeredId));
        const driverDoc = await driverRef.get();
        const driverData = driverDoc.data() || {};
        if (
          driverData.isOnline === true &&
          driverData.hasActiveRide !== true &&
          String(driverData.operationalStatus || "") === "rideOffered"
        ) {
          await driverRef.set(
            { operationalStatus: "available" },
            { merge: true },
          );
        }
      }
    }

    if (becameMatched && after.driverId) {
      const driverDoc = await admin.firestore().collection("drivers").doc(after.driverId).get();
      const driverData = driverDoc.data() || {};
      if (driverData.isFakeDriver && driverData.autoAcceptRides) {
        await change.after.ref.update({
          status: "accepted",
          acceptedAt: admin.firestore.FieldValue.serverTimestamp(),
          notifyCustomer: true,
        });
      } else if (await driverEligibleForRideOffer(driverData, after)) {
        await sendDriverRideOffer(after.driverId, driverData, rideId, after);
      }
    }

    const becameAccepted =
      before.status !== "accepted" && after.status === "accepted";
    const notifyCustomerFlag =
      after.notifyCustomer === true && before.notifyCustomer !== true;

    if ((becameAccepted || notifyCustomerFlag) && after.customerId) {
      const customerDoc = await admin.firestore().collection("users").doc(after.customerId).get();
      const customer = customerDoc.data() || {};
      const token = String(customer.fcmToken || "").trim();
      if (!token) {
        functions.logger.warn("customer accept push skipped, missing FCM token", {
          rideId,
          customerId: after.customerId,
        });
      } else {
        const claimed = await claimCustomerAcceptPush(rideId);
        if (claimed) {
          const copy = ridePushCopy(
            normalizeAppLocale(customer.appLocale),
            "customer_accepted",
          );
          const sent = await sendToToken(
            token,
            copy.title,
            copy.body,
            {
              rideId,
              type: "ride_accepted",
              title: copy.title,
              body: copy.body,
            },
            "customer_ride_accepted",
            {
              ttlMs: 60 * 60 * 1000,
              collapseKey: `ride_accepted_${rideId}`,
            },
          );
          if (!sent) {
            await admin.firestore().collection("rides").doc(String(rideId)).set(
              { customerAcceptPushSent: false },
              { merge: true },
            );
          }
        }
      }
    }

    if (before.status !== after.status) {
      const statusChanged = after.status;
      const customerId = String(after.customerId || "");
      const driverId = String(after.driverId || "");
      const cancelledBy = String(after.cancelledBy || "").trim().toLowerCase();

      if (statusChanged === "inProgress" && customerId) {
        const customerDoc = await admin
          .firestore()
          .collection("users")
          .doc(customerId)
          .get();
        await sendToToken(
          customerDoc.data()?.fcmToken,
          "بدأت الرحلة",
          "بدأت رحلتك",
          { rideId, type: "ride_in_progress" },
          "customer_ride_accepted",
        );
      }

      if (statusChanged === "completed") {
        if (customerId) {
          const customerDoc = await admin
            .firestore()
            .collection("users")
            .doc(customerId)
            .get();
          const customer = customerDoc.data() || {};
          await sendToToken(
            customer.fcmToken,
            "اكتملت الرحلة",
            "اكتملت رحلتك. شكراً لاستخدامك Hello Tuk-Tuk.",
            { rideId, type: "ride_completed" },
            "customer_ride_accepted",
          );
          await postRideSupportNotice({
            rideId,
            userId: customerId,
            kind: "completed",
            message: `اكتملت الرحلة ${rideId}. إذا احتجت مساعدة، رد على هذه الرسالة.`,
            userName: customer.fullName || customer.name || "",
            phone: customer.phone || "",
          });
        }
        if (driverId) {
          const driverDoc = await admin
            .firestore()
            .collection("drivers")
            .doc(driverId)
            .get();
          const driverUser = await admin
            .firestore()
            .collection("users")
            .doc(driverId)
            .get();
          const driverToken =
            driverDoc.data()?.fcmToken || driverUser.data()?.fcmToken;
          await sendToToken(
            driverToken,
            "اكتملت الرحلة",
            "اكتملت الرحلة بنجاح",
            { rideId, type: "ride_completed_driver" },
            "default",
          );
        }
      }

      if (
        (before.status === "accepted" || before.status === "matched") &&
        statusChanged === "searching" &&
        after.redistributionReason === "driver_cancelled_before_start" &&
        customerId
      ) {
        const customerDoc = await admin
          .firestore()
          .collection("users")
          .doc(customerId)
          .get();
        const customer = customerDoc.data() || {};
        const copy = ridePushCopy(
          normalizeAppLocale(customer.appLocale),
          "customer_searching_again",
        );
        await sendToToken(
          customer.fcmToken,
          copy.title,
          copy.body,
          { rideId, type: "ride_searching_again" },
          "customer_ride_accepted",
        );
        await postRideSupportNotice({
          rideId,
          userId: customerId,
          kind: "driver_cancelled",
          message: "ألغى السائق قبل بدء الرحلة. نبحث لك عن سائق آخر الآن. يمكنك الرد على هذه الرسالة إذا احتجت مساعدة.",
          userName: customer.fullName || customer.name || "",
          phone: customer.phone || "",
        });
      }

      if (statusChanged === "cancelled") {
        const reservedIqd = Math.trunc(Number(after.loyaltyReservedIqd) || 0);
        const reservedPromoId = String(after.loyaltyPromotionId || "").trim();
        if (
          reservedIqd > 0 &&
          reservedPromoId &&
          after.loyaltyReserveReleased !== true &&
          after.loyaltyCompApplied !== true
        ) {
          await admin.firestore().collection("promotions").doc(reservedPromoId).set(
            { stats: { reservedIqd: admin.firestore.FieldValue.increment(-reservedIqd) } },
            { merge: true },
          );
          await change.after.ref.set({ loyaltyReserveReleased: true }, { merge: true });
        }
        if (customerId) {
          const customerDoc = await admin
            .firestore()
            .collection("users")
            .doc(customerId)
            .get();
          const customer = customerDoc.data() || {};
          if (isNoDriverExpiry(after)) {
            const copy = ridePushCopy(
              normalizeAppLocale(customer.appLocale),
              "customer_no_driver",
            );
            await sendToToken(
              customer.fcmToken,
              copy.title,
              copy.body,
              {
                rideId,
                type: "ride_cancelled",
                cancelReason: String(after.cancelReason || ""),
                title: copy.title,
                body: copy.body,
              },
              "customer_ride_accepted",
            );
            await postRideSupportNotice({
              rideId,
              userId: customerId,
              kind: "no_driver",
              message: "لا يوجد سائق متاح حالياً، يرجى المحاولة مرة أخرى.",
              userName: customer.fullName || customer.name || "",
              phone: customer.phone || "",
            });
          } else {
            await sendToToken(
              customer.fcmToken,
              "أُلغيت الرحلة",
              "تم إلغاء رحلتك",
              { rideId, type: "ride_cancelled" },
              "customer_ride_accepted",
            );
            await postRideSupportNotice({
              rideId,
              userId: customerId,
              kind: "cancelled",
              message: `أُلغيت الرحلة ${rideId}. يمكنك الرد على هذه الرسالة إذا احتجت مساعدة.`,
              userName: customer.fullName || customer.name || "",
              phone: customer.phone || "",
            });
          }
        }
        if (!isNoDriverExpiry(after)) {
          const offeredBefore = Array.isArray(before.offeredDriverIds)
            ? before.offeredDriverIds.map((id) => String(id || "").trim())
            : [];
          const notifyIds = new Set(
            offeredBefore.filter((id) => id.length > 0),
          );
          const previousDriverId = String(before.driverId || "").trim();
          if (previousDriverId) notifyIds.add(previousDriverId);
          if (driverId) notifyIds.add(driverId);
          const driverBody =
            cancelledBy === "customer"
              ? "ألغى الزبون هذه الرحلة"
              : "تم إلغاء هذه الرحلة";
          for (const notifyId of notifyIds) {
            const driverDoc = await admin
              .firestore()
              .collection("drivers")
              .doc(notifyId)
              .get();
            const driverUser = await admin
              .firestore()
              .collection("users")
              .doc(notifyId)
              .get();
            const driverToken =
              driverDoc.data()?.fcmToken || driverUser.data()?.fcmToken;
            await sendToToken(
              driverToken,
              "أُلغيت الرحلة",
              driverBody,
              { rideId, type: "ride_cancelled_driver", cancelledBy },
              "default",
            );
          }
        }
      }
    }

    if (becameAccepted && after.driverId && rewardsRuntime.mod) {
      try {
        await rewardsRuntime.mod.bumpOfferStats(
          [String(after.driverId)],
          "statsOffersAccepted",
        );
      } catch (_) {}
    }

    // Track offer rejections for acceptance-rate rewards.
    const beforeRejected = new Set(
      (Array.isArray(before.rejectedDriverIds)
        ? before.rejectedDriverIds
        : []
      ).map(String),
    );
    const afterRejected = (
      Array.isArray(after.rejectedDriverIds) ? after.rejectedDriverIds : []
    ).map(String);
    const newlyRejected = afterRejected.filter((id) => !beforeRejected.has(id));
    if (newlyRejected.length > 0 && rewardsRuntime.mod) {
      try {
        await rewardsRuntime.mod.bumpOfferStats(
          newlyRejected,
          "statsOffersRejected",
        );
      } catch (_) {}
    }

    // Debit prepaid wallet commission when earnings are first applied.
    const referralRide = after.referralVersion === REFERRAL_VERSION;
    const earningsJustApplied =
      before.earningsApplied !== true &&
      after.earningsApplied === true &&
      (referralRide ? after.referralSettlement === "redeemed" : after.walletCommissionApplied !== true);
    if (earningsJustApplied && after.driverId) {
      const baseCommission = Math.trunc(Number(after.platformCommissionIqd) || 0);
      let commission = referralRide ? after.walletCommissionChargedIqd : baseCommission;
      let rewardMeta = referralRide ? {
        freeTripUsed: after.rewardFreeTripUsed === true,
        discountPercent: after.rewardCommissionDiscountPercent || 0,
        activeRewardId: after.rewardActiveId || null,
        promotionId: after.referralCommissionPromotionId || null,
      } : {
        freeTripUsed: false,
        discountPercent: 0,
        activeRewardId: null,
      };
      // Referral ride money is already posted atomically by the cash callable.
      // The usual promotions/campaign bookkeeping still runs for both paths.
      let loyaltyCompIqd = null;
      if (!referralRide && rewardsRuntime.mod && baseCommission > 0) {
        try {
          rewardMeta = await rewardsRuntime.mod.resolveEffectiveCommission(
            String(after.driverId),
            baseCommission,
          );
          commission = Math.trunc(Number(rewardMeta.commissionIqd) || 0);
        } catch (error) {
          functions.logger.warn("reward commission resolve failed", {
            rideId,
            message: error.message,
          });
        }
      }
      if (!referralRide && commission > 0) {
        try {
          await applyWalletDelta({
            driverId: String(after.driverId),
            amountIqd: -commission,
            type: "commission",
            createdBy: "system",
            note: rewardMeta.discountPercent > 0
              ? `Trip commission for ride ${rideId} (${rewardMeta.discountPercent}% reward discount)`
              : `Trip commission for ride ${rideId}`,
            rideId,
          });
          await change.after.ref.set(
            {
              walletCommissionApplied: true,
              walletCommissionChargedIqd: commission,
              rewardCommissionDiscountPercent: rewardMeta.discountPercent || 0,
              rewardFreeTripUsed: rewardMeta.freeTripUsed === true,
              rewardActiveId: rewardMeta.activeRewardId || null,
            },
            { merge: true },
          );
          // Prepaid wallet is the settlement path — clear cash "profits received" debt.
          const driverEarnings = Math.trunc(Number(after.driverEarningsIqd) || 0);
          await admin
            .firestore()
            .collection("drivers")
            .doc(String(after.driverId))
            .set(
              {
                outstandingPlatformCommissionIqd: 0,
                outstandingDriverEarningsIqd: 0,
                lastProfitReceivedAt: admin.firestore.FieldValue.serverTimestamp(),
                lastWalletCommissionRideId: rideId,
                lastWalletCommissionIqd: commission,
              },
              { merge: true },
            );
          functions.logger.info("wallet commission settled outstanding", {
            rideId,
            driverId: after.driverId,
            commission,
            driverEarnings,
          });
        } catch (error) {
          functions.logger.error("wallet commission debit failed", {
            rideId,
            driverId: after.driverId,
            commission,
            message: error.message,
          });
          // Fall back: record cash debt and block wallet until recharged.
          const config = await getWalletConfig();
          const failedCommission = Math.trunc(
            Number(after.platformCommissionIqd) || commission || 0,
          );
          const failedEarnings = Math.trunc(
            Number(after.driverEarningsIqd) || 0,
          );
          await admin
            .firestore()
            .collection("drivers")
            .doc(String(after.driverId))
            .set(
              {
                walletStatus: "blocked",
                walletUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
                ...(failedCommission > 0
                  ? {
                      outstandingPlatformCommissionIqd:
                        admin.firestore.FieldValue.increment(failedCommission),
                    }
                  : {}),
                ...(failedEarnings > 0
                  ? {
                      outstandingDriverEarningsIqd:
                        admin.firestore.FieldValue.increment(failedEarnings),
                    }
                  : {}),
              },
              { merge: true },
            );
          functions.logger.warn("driver wallet blocked after failed commission", {
            minBalanceIqd: config.minBalanceIqd,
            failedCommission,
          });
        }
      } else if (!referralRide) {
        await change.after.ref.set(
          {
            walletCommissionApplied: true,
            walletCommissionChargedIqd: 0,
            rewardCommissionDiscountPercent: rewardMeta.discountPercent || 0,
            rewardFreeTripUsed: rewardMeta.freeTripUsed === true,
            rewardActiveId: rewardMeta.activeRewardId || null,
          },
          { merge: true },
        );
        // Zero commission (e.g. reward free trip) still settles cash outstanding.
        await admin
          .firestore()
          .collection("drivers")
          .doc(String(after.driverId))
          .set(
            {
              outstandingPlatformCommissionIqd: 0,
              outstandingDriverEarningsIqd: 0,
              lastProfitReceivedAt: admin.firestore.FieldValue.serverTimestamp(),
              lastWalletCommissionRideId: rideId,
              lastWalletCommissionIqd: 0,
            },
            { merge: true },
          );
      }

      // Hello Tuk-Tuk pays the quoted fare into the withdrawable balance.
      // The credit is not promotional lock, and the idempotency key blocks a second payment.
      const isLoyaltyFree =
        after.loyaltyFreeRide === true ||
        String(after.promoCode || "").toUpperCase() === "LOYALTY";
      if (
        !referralRide && after.status === "completed" &&
        isLoyaltyFree &&
        after.loyaltyCompApplied !== true &&
        after.driverId
      ) {
        const creditIqd = driverFreeRideCompensationIqd(after);
        if (creditIqd > 0) {
          try {
            const credit = await applyWalletDelta({
              driverId: String(after.driverId),
              amountIqd: creditIqd,
              type: "bonus",
              createdBy: "system",
              note: "Free Ride Compensation",
              description: "Hello Tuk-Tuk free ride compensation",
              rideId,
              referenceId: `LOYALTY-COMP-${rideId}`,
              idempotencyKey: `LOYALTY-COMP-${rideId}`,
              lockPromotional: false,
            });
            loyaltyCompIqd = creditIqd;
            await change.after.ref.set(
              {
                loyaltyCompApplied: true,
                loyaltyCompIqd: creditIqd,
              },
              { merge: true },
            );
            try {
              const compRef = admin
                .firestore()
                .collection("freeRideCompensations")
                .doc(rideId);
              const existingComp = await compRef.get();
              const userSnap = await admin
                .firestore()
                .collection("users")
                .doc(String(after.driverId))
                .get();
              const driverSnap = await admin
                .firestore()
                .collection("drivers")
                .doc(String(after.driverId))
                .get();
              if (!existingComp.exists) {
                const profile = userSnap.data() || {};
                const driverName = String(
                  profile.fullName || profile.name || profile.displayName || "",
                ).trim();
                const pickup = String(after.pickupLabel || "").trim();
                const area = String(
                  after.subDistrictId || after.districtId || "",
                ).trim();
                await compRef.set({
                  driverId: String(after.driverId),
                  driverName,
                  rideId,
                  rideNumber: String(after.rideNumber || ""),
                  amountIqd: creditIqd,
                  districtId: String(after.districtId || ""),
                  subDistrictId: String(after.subDistrictId || ""),
                  serviceArea: pickup || area,
                  createdAt: admin.firestore.FieldValue.serverTimestamp(),
                });
              }
              if (credit?.duplicate !== true) {
                const token =
                  userSnap.data()?.fcmToken ||
                  driverSnap.data()?.fcmToken ||
                  null;
                await sendToToken(
                  token,
                  "تعويض المشوار المجاني",
                  `أضافت Hello Tuk-Tuk ${creditIqd} د.ع إلى رصيدك القابل للسحب`,
                  {
                    type: "driver_loyalty_comp",
                    rideId,
                    amountIqd: String(creditIqd),
                    titleAr: "تعويض المشوار المجاني",
                    bodyAr: `أضافت Hello Tuk-Tuk ${creditIqd} د.ع إلى رصيدك القابل للسحب`,
                  },
                  "default",
                );
              }
            } catch (_) {}
          } catch (error) {
            functions.logger.error("loyalty compensation failed", {
              rideId,
              driverId: after.driverId,
              creditIqd,
              message: error.message,
            });
          }
        } else {
          await change.after.ref.set(
            { loyaltyCompApplied: true, loyaltyCompIqd: 0 },
            { merge: true },
          );
        }
      }

      const campaignDiscount = Math.trunc(Number(after.campaignDiscountIqd) || 0);
      if (
        !referralRide &&
        after.status === "completed" &&
        campaignDiscount > 0 &&
        after.campaignCompApplied !== true &&
        after.driverId
      ) {
        const money = campaignSettlement(
          after.originalFareIqd,
          campaignDiscount,
          after.commissionPercent,
        );
        if (money.companyCompensationIqd > 0) {
          try {
            await applyWalletDelta({
              driverId: String(after.driverId),
              amountIqd: money.companyCompensationIqd,
              type: "bonus",
              createdBy: "system",
              note: "تعويض خصم من الشركة",
              description: "تعويض خصم من الشركة",
              rideId,
              referenceId: `CAMPAIGN-COMP-${rideId}`,
              idempotencyKey: `CAMPAIGN-COMP-${rideId}`,
              source: "promotional_campaign",
              campaignCompensation: {
                originalFareIqd: money.originalFareIqd,
                customerPaymentIqd: money.customerPaymentIqd,
                discountIqd: money.companyCompensationIqd,
                compensationIqd: money.companyCompensationIqd,
                commissionIqd: money.commissionIqd,
                netDriverEarningsIqd: money.netEarningsIqd,
              },
              lockPromotional: false,
            });
            await change.after.ref.set(
              {
                campaignCompApplied: true,
                campaignCompIqd: money.companyCompensationIqd,
              },
              { merge: true },
            );
          } catch (error) {
            functions.logger.error("campaign compensation failed", {
              rideId,
              message: error.message,
            });
          }
        }
      }

      let tripQualifies = true;
      if (promotionsRuntime.mod) {
        try {
          const verdict = await promotionsRuntime.mod.onRideCompleted(rideId, after, {
            commissionDiscountIqd: rewardMeta.activeRewardId
              ? Math.max(0, baseCommission - commission)
              : 0,
            commissionPromotionId: rewardMeta.promotionId || null,
            loyaltyCompIqd,
          });
          tripQualifies = verdict.qualified !== false;
        } catch (error) {
          functions.logger.error("promotions after trip failed", {
            rideId,
            message: error.message,
          });
        }
      }

      // Evaluate reward campaigns after a completed (earnings-applied) trip.
      if (rewardsRuntime.mod) {
        const tripEarnings = Math.trunc(
          Number(after.driverEarningsIqd) ||
            Number(after.driverEarningIqd) ||
            0,
        );
        try {
          await rewardsRuntime.mod.evaluateDriverCampaigns(
            String(after.driverId),
            {
              tripIncrement:
                tripQualifies &&
                String(after.status || "") === "completed" &&
                require("./reward_eligibility").rideAdminRewardApproved(after),
              tripEarningsIqd: tripEarnings,
              trigger: "trip_completed",
            },
          );
        } catch (error) {
          functions.logger.warn("reward evaluate after trip failed", {
            rideId,
            driverId: after.driverId,
            message: error.message,
          });
        }
      }
    }
  });

const allowedAssistantPermissions = new Set([
  "overview",
  "pendingDrivers",
  "activeRides",
  "liveMap",
  "allDrivers",
  "customers",
  "rideHistory",
  "pricing",
  "earnings",
  "driverReviews",
  "supportInbox",
  "promoCodes",
  "monthlyLeaderboard",
  "wallet",
  "serviceAreas",
  "rewards",
  "businessPartners",
]);

function normalizePhone(raw) {
  const arabicIndic = "٠١٢٣٤٥٦٧٨٩";
  const easternArabic = "۰۱۲۳۴۵۶۷۸۹";
  let text = String(raw || "");
  for (let i = 0; i < 10; i += 1) {
    text = text.split(arabicIndic[i]).join(String(i));
    text = text.split(easternArabic[i]).join(String(i));
  }
  let digits = text.replace(/\D/g, "");
  if (digits.startsWith("964")) {
    digits = digits.substring(3);
  }
  if (digits.startsWith("0")) {
    digits = digits.substring(1);
  }
  return `+964${digits}`;
}

async function writeAdminAuditLog({
  adminId,
  action,
  entityType = "",
  entityId = "",
  details = {},
  ipAddress = "",
}) {
  try {
    let adminName = adminId || "";
    if (adminId) {
      const userDoc = await admin
        .firestore()
        .collection("users")
        .doc(adminId)
        .get();
      if (userDoc.exists) {
        const d = userDoc.data() || {};
        adminName = d.fullName || d.name || d.email || adminId;
      }
    }
    await admin.firestore().collection("adminAuditLogs").add({
      adminId: adminId || "",
      adminName,
      action,
      entityType,
      entityId,
      details: details && typeof details === "object" ? details : {},
      ipAddress: ipAddress || "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (error) {
    functions.logger.warn("writeAdminAuditLog failed", {
      action,
      error: String(error),
    });
  }
}

async function assertAdminPermission(context, permission) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const userDoc = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "User profile not found.");
  }

  const role = userDoc.data()?.role;
  const permissions = Array.isArray(userDoc.data()?.permissions)
    ? userDoc.data().permissions
    : [];
  const allowed =
    role === "manager" ||
    (role === "assistant" && permissions.includes(permission));

  if (!allowed) {
    throw new functions.https.HttpsError(
      "permission-denied",
      `${permission} permission required.`,
    );
  }

  return userDoc;
}

async function assertAdminPermissionAny(context, permissions) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const userDoc = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "User profile not found.");
  }

  const role = userDoc.data()?.role;
  const granted = Array.isArray(userDoc.data()?.permissions)
    ? userDoc.data().permissions
    : [];

  const allowed =
    role === "manager" ||
    (role === "assistant" &&
      permissions.some((permission) => granted.includes(permission)));

  if (!allowed) {
    throw new functions.https.HttpsError(
      "permission-denied",
      `${permissions.join(" or ")} permission required.`,
    );
  }

  return userDoc;
}

exports.createAssistant = functions.https.onCall(async (data, context) => {
  functions.logger.info("createAssistant started", {
    callerUid: context.auth?.uid || null,
  });

  try {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }

    const managerDoc = await admin
      .firestore()
      .collection("users")
      .doc(context.auth.uid)
      .get();
    if (!managerDoc.exists || managerDoc.data()?.role !== "manager") {
      throw new functions.https.HttpsError("permission-denied", "Managers only.");
    }

    const payload = parseCallableData(data);
    const name = String(payload.name || "").trim();
    const email = String(payload.email || "").trim().toLowerCase();
    const password = String(payload.password || "");
    const permissions = Array.isArray(payload.permissions) ? payload.permissions : [];
    const roleTemplate = String(payload.roleTemplate || "").trim();

    const emailIsValid = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
    if (!name || !emailIsValid || password.length < 6) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Enter a valid name, email, and password (6+ characters).",
      );
    }

    const sanitizedPermissions = permissions.filter((permission) =>
      allowedAssistantPermissions.has(permission),
    );

    try {
      const existing = await admin.auth().getUserByEmail(email);
      functions.logger.warn("createAssistant blocked duplicate auth user", {
        email,
        uid: existing.uid,
      });
      throw new functions.https.HttpsError(
        "already-exists",
        "This email is already registered.",
      );
    } catch (error) {
      if (error instanceof functions.https.HttpsError) {
        throw error;
      }
      if (error.code !== "auth/user-not-found") {
        functions.logger.error("createAssistant auth lookup failed", {
          email,
          code: error.code,
          message: error.message,
        });
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Could not verify email. Try again.",
        );
      }
    }

    let userRecord;
    try {
      userRecord = await admin.auth().createUser({
        email,
        password,
        displayName: name,
      });
    } catch (error) {
      if (error.code === "auth/email-already-exists") {
        throw new functions.https.HttpsError(
          "already-exists",
          "This email is already registered.",
        );
      }
      functions.logger.error("createAssistant createUser failed", {
        email,
        code: error.code,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Could not create assistant login. Try again.",
      );
    }

    try {
      await admin.firestore().collection("users").doc(userRecord.uid).set({
        name,
        phone: "",
        email,
        role: "assistant",
        age: 18,
        permissions: sanitizedPermissions,
        createdBy: context.auth.uid,
        isBlocked: false,
        cancelledRidesCount: 0,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(roleTemplate ? { roleTemplate } : {}),
      });
    } catch (error) {
      try {
        await admin.auth().deleteUser(userRecord.uid);
      } catch (cleanupError) {
        functions.logger.warn("createAssistant rollback auth delete failed", {
          uid: userRecord.uid,
          code: cleanupError.code,
          message: cleanupError.message,
        });
      }
      functions.logger.error("createAssistant firestore write failed", {
        uid: userRecord.uid,
        code: error.code,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Could not save assistant profile. Try again.",
      );
    }

    functions.logger.info("createAssistant completed", {
      assistantUid: userRecord.uid,
      email,
      createdBy: context.auth.uid,
    });
    return { uid: userRecord.uid, email };
  } catch (error) {
    if (error instanceof functions.https.HttpsError) {
      throw error;
    }
    functions.logger.error("createAssistant unhandled", {
      message: error.message,
      code: error.code,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Could not create assistant. Try again.",
    );
  }
});

exports.savePricingConfig = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const userDoc = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "User profile not found.");
  }

  const role = userDoc.data()?.role;
  const permissions = Array.isArray(userDoc.data()?.permissions)
    ? userDoc.data().permissions
    : [];
  const canSave =
    role === "manager" ||
    (role === "assistant" && permissions.includes("pricing"));

  if (!canSave) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Pricing permission required.",
    );
  }

  const districtId = String(data.districtId || "").trim();
  const subDistrictId = String(data.subDistrictId || "").trim();
  const maxDistanceKm = Number(data.maxDistanceKm);
  const brackets = Array.isArray(data.brackets) ? data.brackets : [];

  if (!districtId || !Number.isFinite(maxDistanceKm) || maxDistanceKm <= 0) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid pricing data.");
  }
  if (brackets.length === 0) {
    throw new functions.https.HttpsError("invalid-argument", "Add at least one bracket.");
  }

  const sanitizedBrackets = brackets.map((bracket) => ({
    minKm: Number(bracket.minKm),
    maxKm: Number(bracket.maxKm),
    priceIqd: Math.trunc(Number(bracket.priceIqd)),
  }));

  for (const bracket of sanitizedBrackets) {
    if (
      !Number.isFinite(bracket.minKm) ||
      !Number.isFinite(bracket.maxKm) ||
      !Number.isFinite(bracket.priceIqd) ||
      bracket.priceIqd < 0
    ) {
      throw new functions.https.HttpsError("invalid-argument", "Invalid bracket values.");
    }
  }

  const docId = subDistrictId
    ? `pricing_${districtId}_${subDistrictId}`
    : `pricing_${districtId}`;

  await admin.firestore().collection("config").doc(docId).set({
    maxDistanceKm,
    maxTripDistanceKm: maxDistanceKm,
    brackets: sanitizedBrackets,
    districtId,
    ...(subDistrictId ? { subDistrictId } : {}),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await persistMaxTripDistanceKm(maxDistanceKm);

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "pricing.changed",
    entityType: "pricing",
    entityId: docId,
    details: { districtId, subDistrictId, maxDistanceKm },
  });

  return { ok: true, docId };
});

async function persistMaxTripDistanceKm(maxTripDistanceKm) {
  const value = Number(maxTripDistanceKm);
  if (!Number.isFinite(value) || value <= 0) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Invalid maximum trip distance.",
    );
  }
  const { uncoveredPricingTables } = require("./fare_quote");
  const db = admin.firestore();
  const existing = await db.collection("config").get();
  const tables = {};
  for (const doc of existing.docs) {
    const isLocal = doc.id === "pricing" || doc.id.startsWith("pricing_");
    const isCrossArea =
      doc.id === "cross_area_pricing" ||
      doc.id.startsWith("cross_area_pricing_");
    if (!isLocal && !isCrossArea) continue;
    const brackets = (doc.data() || {}).brackets;
    if (!Array.isArray(brackets) || brackets.length === 0) continue;
    tables[doc.id] = brackets;
  }
  const gaps = uncoveredPricingTables({
    maxTripDistanceKm: value,
    tables,
  });
  if (gaps.length > 0) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "max_trip_distance_not_covered",
    );
  }
  await db.collection("config").doc("pricing").set(
    {
      maxTripDistanceKm: value,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
  const snap = await db.collection("config").get();
  let batch = db.batch();
  let ops = 0;
  for (const doc of snap.docs) {
    if (!doc.id.startsWith("pricing_")) continue;
    const data = doc.data() || {};
    if (!Array.isArray(data.brackets) || data.brackets.length === 0) continue;
    batch.set(
      doc.ref,
      {
        maxDistanceKm: value,
        maxTripDistanceKm: value,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    ops += 1;
    if (ops >= 400) {
      await batch.commit();
      batch = db.batch();
      ops = 0;
    }
  }
  if (ops > 0) await batch.commit();
  return value;
}

exports.saveMaxTripDistanceKm = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const userDoc = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "User profile not found.");
  }

  const role = userDoc.data()?.role;
  const permissions = Array.isArray(userDoc.data()?.permissions)
    ? userDoc.data().permissions
    : [];
  const canSave =
    role === "manager" ||
    (role === "assistant" && permissions.includes("pricing"));

  if (!canSave) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Pricing permission required.",
    );
  }

  const maxTripDistanceKm = await persistMaxTripDistanceKm(data.maxTripDistanceKm);
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "pricing.max_trip_distance_changed",
    entityType: "pricing",
    entityId: "pricing",
    details: { maxTripDistanceKm },
  });
  return { ok: true, maxTripDistanceKm };
});

exports.saveAppConfig = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["appSettings"]);

  const readBool = (value, fallback = false) => {
    if (typeof value === "boolean") return value;
    if (value === 1 || value === "1" || value === "true") return true;
    if (value === 0 || value === "0" || value === "false") return false;
    return fallback;
  };
  const readInt = (value, fallback = 0) => {
    const n = Number(value);
    return Number.isFinite(n) ? Math.trunc(n) : fallback;
  };
  const readString = (value) => String(value ?? "").trim();

  const payload = {
    maintenanceMode: readBool(data.maintenanceMode, false),
    maintenanceMessageEn: readString(data.maintenanceMessageEn),
    maintenanceMessageAr: readString(data.maintenanceMessageAr),
    minAndroidBuild: readInt(data.minAndroidBuild, 0),
    minIosBuild: readInt(data.minIosBuild, 0),
    forceUpdateMessageEn: readString(data.forceUpdateMessageEn),
    forceUpdateMessageAr: readString(data.forceUpdateMessageAr),
    androidStoreUrl: readString(data.androidStoreUrl),
    iosStoreUrl: readString(data.iosStoreUrl),
    androidUpdateMode: ["optional", "mandatory"].includes(readString(data.androidUpdateMode))
      ? readString(data.androidUpdateMode)
      : "off",
    iosUpdateMode: ["optional", "mandatory"].includes(readString(data.iosUpdateMode))
      ? readString(data.iosUpdateMode)
      : "off",
    androidLatestVersion: readString(data.androidLatestVersion),
    iosLatestVersion: readString(data.iosLatestVersion),
    androidLatestBuild: readInt(data.androidLatestBuild, 0),
    iosLatestBuild: readInt(data.iosLatestBuild, 0),
    androidStoreConfirmed: readBool(data.androidStoreConfirmed, false),
    iosStoreConfirmed: readBool(data.iosStoreConfirmed, false),
    androidOptionalMessageEn: readString(data.androidOptionalMessageEn),
    androidOptionalMessageAr: readString(data.androidOptionalMessageAr),
    iosOptionalMessageEn: readString(data.iosOptionalMessageEn),
    iosOptionalMessageAr: readString(data.iosOptionalMessageAr),
    androidMandatoryMessageEn: readString(data.androidMandatoryMessageEn),
    androidMandatoryMessageAr: readString(data.androidMandatoryMessageAr),
    iosMandatoryMessageEn: readString(data.iosMandatoryMessageEn),
    iosMandatoryMessageAr: readString(data.iosMandatoryMessageAr),
    aboutEn: readString(data.aboutEn),
    aboutAr: readString(data.aboutAr),
    contactEn: readString(data.contactEn),
    contactAr: readString(data.contactAr),
    privacyEn: readString(data.privacyEn),
    privacyAr: readString(data.privacyAr),
    termsEn: readString(data.termsEn),
    termsAr: readString(data.termsAr),
    referralEnabled: readBool(data.referralEnabled, false),
    referralRewardReferrerIqd: readInt(data.referralRewardReferrerIqd, 0),
    referralRewardNewUserIqd: readInt(data.referralRewardNewUserIqd, 0),
    complaintFlagThreshold: readInt(data.complaintFlagThreshold, 3),
    customerGpsAccuracyMeters: Math.min(
      1000,
      Math.max(30, readInt(data.customerGpsAccuracyMeters, 150)),
    ),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedBy: context.auth.uid,
  };

  await admin.firestore().collection("config").doc("app").set(payload, { merge: true });

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "app.config.updated",
    entityType: "appConfig",
    entityId: "app",
    details: {
      maintenanceMode: payload.maintenanceMode,
      minAndroidBuild: payload.minAndroidBuild,
      minIosBuild: payload.minIosBuild,
      referralEnabled: payload.referralEnabled,
      complaintFlagThreshold: payload.complaintFlagThreshold,
    },
  });

  return { ok: true };
});

exports.savePromoConfig = functions.https.onCall(async (data, context) => {
  await assertAdminPermission(context, "promoCodes");

  const code = String(data.code || "FREE3")
    .trim()
    .toUpperCase();
  if (!code) {
    throw new functions.https.HttpsError("invalid-argument", "Promo code required.");
  }

  const discountPercent = Math.trunc(Number(data.discountPercent));
  const maxDiscountIqd = Math.trunc(Number(data.maxDiscountIqd));
  const maxRides = Math.trunc(Number(data.maxRides));

  if (
    !Number.isFinite(discountPercent) ||
    discountPercent <= 0 ||
    !Number.isFinite(maxDiscountIqd) ||
    maxDiscountIqd <= 0 ||
    !Number.isFinite(maxRides) ||
    maxRides <= 0
  ) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid promo values.");
  }

  await admin
    .firestore()
    .collection("config")
    .doc(`promo_${code}`)
    .set({
      code,
      enabled: data.enabled !== false,
      autoAssignOnSignup: data.autoAssignOnSignup !== false,
      discountPercent,
      maxDiscountIqd,
      maxRides,
      description: String(data.description || "").trim(),
      kind: String(data.kind || "both"),
      districtIds: Array.isArray(data.districtIds) ? data.districtIds.map(String) : [],
      minCompletedRidesForEligibility: Math.max(
        0,
        Math.trunc(Number(data.minCompletedRidesForEligibility) || 0),
      ),
      currentRedemptions: Math.max(
        0,
        Math.trunc(Number(data.currentRedemptions) || 0),
      ),
      maxTotalRedemptions:
        data.maxTotalRedemptions == null || data.maxTotalRedemptions === ""
          ? null
          : Math.max(0, Math.trunc(Number(data.maxTotalRedemptions))),
      expiresAt: data.expiresAt
        ? admin.firestore.Timestamp.fromDate(new Date(data.expiresAt))
        : null,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

  return { ok: true, code };
});

exports.adminMonthlyPrize = functions.https.onCall(async (data, context) => {
  await assertAdminPermission(context, "monthlyLeaderboard");

  const action = String(data.action || "").trim();
  const configRef = admin.firestore().collection("config").doc("monthly_prize");

  if (action === "markWinner") {
    const driverId = String(data.driverId || "").trim();
    if (!driverId) {
      throw new functions.https.HttpsError("invalid-argument", "Driver id required.");
    }
    await configRef.set(
      {
        winnerDriverId: driverId,
        winnerPaid: false,
        winnerMarkedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    return { ok: true };
  }

  if (action === "markPaid") {
    await configRef.set(
      {
        winnerPaid: true,
        winnerPaidAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    return { ok: true };
  }

  if (action === "reset") {
    const now = new Date();
    const month = String(now.getMonth() + 1).padStart(2, "0");
    const monthKey = `${now.getFullYear()}-${month}`;

    const driversSnapshot = await admin.firestore().collection("drivers").get();
    let batch = admin.firestore().batch();
    let ops = 0;

    for (const doc of driversSnapshot.docs) {
      batch.update(doc.ref, {
        monthlyRideCount: 0,
        monthlyMonthKey: monthKey,
      });
      ops += 1;
      if (ops >= 450) {
        await batch.commit();
        batch = admin.firestore().batch();
        ops = 0;
      }
    }

    if (ops > 0) {
      await batch.commit();
    }

    await configRef.set(
      {
        monthKey,
        winnerDriverId: "",
        winnerPaid: false,
        resetAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );

    return { ok: true, monthKey };
  }

  throw new functions.https.HttpsError("invalid-argument", "Unknown monthly prize action.");
});

const GOOGLE_DIRECTIONS_KEY =
  process.env.GOOGLE_PLACES_WEB_API_KEY ||
  "AIzaSyAsgktwgQMXi9i5majam_z3Yion1_0qqLY";

function parseCoord(value, name) {
  const num = Number(value);
  if (!Number.isFinite(num) || Math.abs(num) > 180) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `${name} must be a valid coordinate.`,
    );
  }
  return num;
}

exports.getDrivingRoute = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const originLat = parseCoord(data?.originLat, "originLat");
  const originLng = parseCoord(data?.originLng, "originLng");
  const destLat = parseCoord(data?.destLat, "destLat");
  const destLng = parseCoord(data?.destLng, "destLng");
  const { assertFareRouteAllowed } = require("./service_area_gate");
  const { assertClientVersionAllowed } = require("./app_version_gate");
  if (String(data?.purpose || "") === "fare") {
    await assertClientVersionAllowed(admin.firestore(), data || {});
  }
  await assertFareRouteAllowed({
    db: admin.firestore(),
    data: data || {},
    origin: { lat: originLat, lng: originLng },
    destination: { lat: destLat, lng: destLng },
  });

  const language = String(data?.language || "ar").trim() || "ar";
  const params = new URLSearchParams({
    origin: `${originLat},${originLng}`,
    destination: `${destLat},${destLng}`,
    mode: "driving",
    region: "iq",
    language,
    key: GOOGLE_DIRECTIONS_KEY,
  });

  const response = await fetch(
    `https://maps.googleapis.com/maps/api/directions/json?${params.toString()}`,
  );
  const body = await response.json();

  if (body.status !== "OK" || !Array.isArray(body.routes) || !body.routes.length) {
    throw new functions.https.HttpsError(
      "not-found",
      body.error_message || body.status || "no_route",
    );
  }

  const leg = body.routes[0].legs?.[0];
  if (!leg?.distance?.value || !leg?.duration?.value) {
    throw new functions.https.HttpsError("not-found", "Route leg missing distance.");
  }

  const encodedPolyline = body.routes[0].overview_polyline?.points || "";
  const steps = (Array.isArray(leg.steps) ? leg.steps : []).map((step) => ({
    instruction: String(step.html_instructions || "").replace(/<[^>]*>/g, "").trim(),
    maneuver: String(step.maneuver || ""),
    distanceMeters: Number(step.distance?.value) || 0,
    durationSeconds: Number(step.duration?.value) || 0,
    start: {
      lat: step.start_location?.lat,
      lng: step.start_location?.lng,
    },
    end: {
      lat: step.end_location?.lat,
      lng: step.end_location?.lng,
    },
  })).filter((step) => Number.isFinite(step.start.lat) && Number.isFinite(step.end.lat));

  return {
    distanceKm: Math.round((leg.distance.value / 1000) * 100) / 100,
    durationMinutes: Math.max(1, Math.ceil(leg.duration.value / 60)),
    encodedPolyline,
    steps,
  };
});

exports.sendBroadcast = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["notifications", "overview"]);

  const payload = parseCallableData(data);
  const audience = String(payload.audience || "").trim();
  const title = String(payload.title || "").trim();
  const body = String(payload.message || payload.body || "").trim();
  const provinceId = String(payload.provinceId || "").trim();
  const districtId = String(payload.districtId || "").trim();
  const subDistrictId = String(payload.subDistrictId || "").trim();
  const targetUserId = String(payload.targetUserId || "").trim();

  if (!title || !body) {
    throw new functions.https.HttpsError("invalid-argument", "Title and message required.");
  }

  const allowedAudiences = new Set([
    "drivers",
    "allDrivers",
    "customers",
    "allCustomers",
    "businesses",
    "province",
    "district",
    "subDistrict",
    "individual",
  ]);
  if (!allowedAudiences.has(audience)) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Unsupported audience.",
    );
  }

  const tokens = new Set();
  const normalizedAudience =
    audience === "allDrivers"
      ? "drivers"
      : audience === "allCustomers"
        ? "customers"
        : audience;

  const matchesGeo = (docData) => {
    if (provinceId && String(docData.provinceId || "") !== provinceId) return false;
    if (districtId && String(docData.assignedDistrictId || docData.districtId || "") !== districtId) {
      return false;
    }
    if (
      subDistrictId &&
      String(docData.assignedSubDistrictId || docData.subDistrictId || "") !==
        subDistrictId
    ) {
      return false;
    }
    return true;
  };

  if (normalizedAudience === "individual" && targetUserId) {
    const driverDoc = await admin.firestore().collection("drivers").doc(targetUserId).get();
    if (driverDoc.exists && driverDoc.data()?.fcmToken) {
      tokens.add(driverDoc.data().fcmToken);
    }
    const userDoc = await admin.firestore().collection("users").doc(targetUserId).get();
    if (userDoc.exists && userDoc.data()?.fcmToken) {
      tokens.add(userDoc.data().fcmToken);
    }
  } else if (normalizedAudience === "businesses") {
    const snapshot = await admin.firestore().collection("businesses").get();
    for (const doc of snapshot.docs) {
      const biz = doc.data() || {};
      if (!matchesGeo(biz)) continue;
      const ownerId = String(biz.ownerUserId || biz.ownerId || "").trim();
      if (!ownerId) continue;
      const userDoc = await admin.firestore().collection("users").doc(ownerId).get();
      if (userDoc.exists && userDoc.data()?.fcmToken) {
        tokens.add(userDoc.data().fcmToken);
      }
    }
  } else if (
    normalizedAudience === "drivers" ||
    normalizedAudience === "province" ||
    normalizedAudience === "district" ||
    normalizedAudience === "subDistrict"
  ) {
    const snapshot = await admin.firestore().collection("drivers").get();
    for (const doc of snapshot.docs) {
      const driver = doc.data() || {};
      if (driver.isBlocked || driver.isRemoved || driver.isFakeDriver) continue;
      if (driver.approvalStatus !== "approved") continue;
      if (!matchesGeo(driver)) continue;
      if (driver.fcmToken) tokens.add(driver.fcmToken);
    }
    if (normalizedAudience === "province" || normalizedAudience === "district" || normalizedAudience === "subDistrict") {
      const customers = await admin
        .firestore()
        .collection("users")
        .where("role", "==", "customer")
        .get();
      for (const doc of customers.docs) {
        const user = doc.data() || {};
        if (user.isBlocked) continue;
        if (!matchesGeo(user)) continue;
        if (user.fcmToken) tokens.add(user.fcmToken);
      }
    }
  } else if (normalizedAudience === "customers") {
    const snapshot = await admin
      .firestore()
      .collection("users")
      .where("role", "==", "customer")
      .get();
    for (const doc of snapshot.docs) {
      const user = doc.data() || {};
      if (user.isBlocked) continue;
      if (!matchesGeo(user)) continue;
      if (user.fcmToken) tokens.add(user.fcmToken);
    }
  }

  let sent = 0;
  for (const token of tokens) {
    const ok = await sendToToken(
      token,
      title,
      body,
      { type: "admin_broadcast", audience },
      "default",
    );
    if (ok) sent += 1;
  }

  await admin.firestore().collection("announcements").add({
    audience,
    title,
    body,
    sentCount: sent,
    totalTokens: tokens.size,
    createdBy: context.auth.uid,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    ...(provinceId ? { provinceId } : {}),
    ...(districtId ? { districtId } : {}),
    ...(subDistrictId ? { subDistrictId } : {}),
    ...(targetUserId ? { targetUserId } : {}),
  });

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "notification.broadcast",
    entityType: "announcement",
    details: { audience, title, sent, total: tokens.size },
  });

  return { sent, total: tokens.size, audience };
});

async function getComplaintFlagThreshold() {
  try {
    const snap = await admin.firestore().collection("config").doc("app").get();
    const val = Number(snap.data()?.complaintFlagThreshold);
    return Number.isFinite(val) && val > 0 ? Math.trunc(val) : 3;
  } catch (_) {
    return 3;
  }
}

async function evaluateComplaintTargetFlag(complaintData, actorUid = "system") {
  const data = complaintData || {};
  const targetUserId = String(data.targetUserId || "").trim();
  if (!targetUserId) return;

  const threshold = await getComplaintFlagThreshold();
  const cutoff = new Date();
  cutoff.setDate(cutoff.getDate() - 90);

  const snap = await admin
    .firestore()
    .collection("complaints")
    .where("targetUserId", "==", targetUserId)
    .where("createdAt", ">=", admin.firestore.Timestamp.fromDate(cutoff))
    .get();

  const count = snap.docs.filter((doc) => {
    const status = String(doc.data().status || "");
    return status === "open" || status === "inProgress" || status === "resolved";
  }).length;

  if (count < threshold) return;

  const targetRole = String(data.targetRole || "").trim().toLowerCase();
  let collection = targetRole === "driver" ? "drivers" : "users";
  let targetRef = admin.firestore().collection(collection).doc(targetUserId);
  let targetSnap = await targetRef.get();
  if (!targetSnap.exists) {
    collection = collection === "drivers" ? "users" : "drivers";
    targetRef = admin.firestore().collection(collection).doc(targetUserId);
    targetSnap = await targetRef.get();
    if (!targetSnap.exists) return;
  }
  if (targetSnap.data()?.reviewFlagged === true) return;

  await targetRef.set(
    {
      reviewFlagged: true,
      reviewFlagReason: "multiple_complaints",
      reviewFlaggedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true },
  );

  await writeAdminAuditLog({
    adminId: actorUid,
    action: "complaint.auto_flag",
    entityType: targetRole === "driver" ? "driver" : "user",
    entityId: targetUserId,
    details: {
      complaintCount: count,
      threshold,
      targetName: String(data.targetName || ""),
      targetRole,
    },
  });
}

exports.createComplaint = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const payload = parseCallableData(data);
  const subject = String(payload.subject || "").trim();
  const body = String(payload.body || "").trim();
  if (!subject || !body) {
    throw new functions.https.HttpsError("invalid-argument", "Subject and body required.");
  }
  const ref = admin.firestore().collection("complaints").doc();
  const doc = {
    userId: String(payload.userId || context.auth.uid).trim(),
    userRole: String(payload.userRole || "customer").trim(),
    userName: String(payload.userName || "").trim(),
    subject,
    body,
    status: "open",
    adminReply: "",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    createdBy: context.auth.uid,
  };
  for (const key of [
    "provinceId",
    "districtId",
    "subDistrictId",
    "relatedRideId",
    "targetUserId",
    "targetRole",
    "targetName",
    "category",
  ]) {
    const value = String(payload[key] || "").trim();
    if (value) doc[key] = value;
  }
  await ref.set(doc);
  try {
    const saved = await ref.get();
    await evaluateComplaintTargetFlag(saved.data(), context.auth.uid);
  } catch (error) {
    functions.logger.warn("complaint auto-flag failed", {
      complaintId: ref.id,
      message: error.message,
    });
  }
  return { ok: true, complaintId: ref.id };
});

exports.onComplaintCreated = functions.firestore
  .document("complaints/{complaintId}")
  .onCreate(async (snap) => {
    try {
      await evaluateComplaintTargetFlag(snap.data(), "system");
    } catch (error) {
      functions.logger.warn("complaint auto-flag trigger failed", {
        complaintId: snap.id,
        message: error.message,
      });
    }
    return null;
  });

exports.logAdminLogin = onCall({ region: "us-central1" }, async (request) => {
  const context = { auth: request.auth };
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const userDoc = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  if (!userDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "User profile not found.");
  }
  const role = userDoc.data()?.role;
  if (role !== "manager" && role !== "assistant") {
    throw new functions.https.HttpsError("permission-denied", "Admin access required.");
  }
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "admin.login",
    entityType: "admin",
    entityId: context.auth.uid,
    details: { role },
  });
  return { ok: true };
});

exports.sendWhatsAppOtp = onCall(
  { region: "us-central1", invoker: "public" },
  async (request) => sendWhatsAppOtpV1.run(request.data),
);
exports.verifyWhatsAppOtp = onCall(
  { region: "us-central1", invoker: "public" },
  async (request) => verifyWhatsAppOtpV1.run(request.data),
);
exports.signUpWithVerifiedPhone = onCall(
  { region: "us-central1", invoker: "public" },
  async (request) => runSignUpWithVerifiedPhone(normalizePhone, request.data, request.auth),
);
// Self-service password reset is disabled: callers must not learn whether a
// phone number has an account, and no password may change without a verified owner.
async function passwordResetDisabled() {
  throw new functions.https.HttpsError(
    "failed-precondition",
    "Password reset is currently unavailable. Please contact Hello Tuk-Tuk support.",
  );
}
exports.resetPasswordByPhoneVerified = functions.https.onCall(passwordResetDisabled);

exports.registerWithPhonePassword = functions.https.onCall(async (data) => {
  try {
    return await runRegisterWithPhonePassword(data);
  } catch (error) {
    if (error instanceof functions.https.HttpsError) {
      throw error;
    }
    functions.logger.error("registerWithPhonePassword unhandled", {
      message: error.message,
      code: error.code,
    });
    throw new functions.https.HttpsError(
      "internal",
      "Registration failed. Try again.",
    );
  }
});

exports.setDriverApprovalStatus = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);

  const payload = parseCallableData(data);
  const driverId = String(payload.driverId || "").trim();
  const status = String(payload.status || "").trim();

  if (!driverId) {
    throw new functions.https.HttpsError("invalid-argument", "Driver id required.");
  }
  if (!["approved", "rejected", "pending"].includes(status)) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid approval status.");
  }

  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(driverId);
  const existing = await driverRef.get();
  if (!existing.exists) {
    throw new functions.https.HttpsError("not-found", "Driver not found.");
  }

  const existingData = existing.data() || {};
  const previousStatus = String(existingData.approvalStatus || "").trim();
  const update = {
    approvalStatus: status,
    reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (status === "approved") {
    update.isBlocked = false;

    const chosenDistrict = String(payload.districtId || "").trim();
    const chosenSub = String(payload.subDistrictId || "").trim();
    const chosenProvince = String(payload.provinceId || "").trim();
    if (chosenDistrict && chosenSub) {
      update.assignedDistrictId = chosenDistrict;
      update.assignedSubDistrictId = chosenSub;
      if (chosenProvince) update.assignedProvinceId = chosenProvince;
    } else {
      let districtId = String(existingData.assignedDistrictId || "").trim();
      let subDistrictId = String(existingData.assignedSubDistrictId || "").trim();
      if (!districtId || !subDistrictId) {
        const requestedDistrict = String(existingData.requestedDistrictId || "").trim();
        const requestedSub = String(existingData.requestedSubDistrictId || "").trim();
        if (requestedDistrict && requestedSub) {
          update.assignedDistrictId = requestedDistrict;
          update.assignedSubDistrictId = requestedSub;
        }
      }
    }

    if (existingData.latitude == null || existingData.longitude == null) {
      const subId = String(
        update.assignedSubDistrictId || existingData.assignedSubDistrictId || "",
      ).trim();
      if (subId) {
        const subSnap = await db.collection("serviceSubDistricts").doc(subId).get();
        const sub = subSnap.data() || {};
        const lat = Number(sub.latitude);
        const lng = Number(sub.longitude);
        if (existingData.latitude == null && Number.isFinite(lat)) update.latitude = lat;
        if (existingData.longitude == null && Number.isFinite(lng)) update.longitude = lng;
      }
    }
    if (
      (update.latitude != null || existingData.latitude != null) &&
      !existingData.locationUpdatedAt
    ) {
      update.locationUpdatedAt = admin.firestore.FieldValue.serverTimestamp();
    }
  }

  // Ensure every approved/pending driver has wallet fields for the driver apps.
  if (existingData.walletBalanceIqd == null) {
    update.walletBalanceIqd = 0;
  }
  if (!existingData.walletStatus) {
    const balance =
      existingData.walletBalanceIqd == null
        ? 0
        : Number(existingData.walletBalanceIqd) || 0;
    update.walletStatus = balance > 0 ? "active" : "blocked";
  }
  if (!existingData.walletUpdatedAt && update.walletBalanceIqd != null) {
    update.walletUpdatedAt = admin.firestore.FieldValue.serverTimestamp();
  }

  await driverRef.set(update, { merge: true });

  let registrationBonusIqd = 0;
  if (status === "approved" && previousStatus !== "approved") {
    try {
      const walletConfig = await getWalletConfig();
      const alreadyGranted = Boolean(existingData.registrationBonusGrantedAt);
      const welcomeOn = walletConfig.welcomeCreditEnabled !== false;
      const rawPromo = payload.promotionalBalanceIqd;
      const hasPromoAmount = rawPromo != null && String(rawPromo).trim() !== "";
      if (hasPromoAmount) {
        registrationBonusIqd = Math.max(0, Math.trunc(Number(rawPromo) || 0));
      } else if (welcomeOn) {
        registrationBonusIqd = Math.max(
          0,
          Math.trunc(Number(walletConfig.registrationBonusIqd) || 0),
        );
      }
      if (registrationBonusIqd > 0 && !alreadyGranted) {
        const credit = await applyWalletDelta({
          driverId,
          amountIqd: registrationBonusIqd,
          type: "bonus",
          createdBy: context.auth.uid,
          note: "Promotional balance",
          description: "Non-withdrawable promotional balance for commissions",
          referenceId: `REG-BONUS-${driverId}`,
          idempotencyKey: `REG-BONUS-${driverId}`,
          lockPromotional: true,
        });
        if (promotionsRuntime.mod && credit?.duplicate !== true) {
          await promotionsRuntime.mod
            .recordExpense("welcomeCreditIqd", registrationBonusIqd)
            .catch(() => {});
        }
        await driverRef.set(
          {
            registrationBonusGrantedAt: admin.firestore.FieldValue.serverTimestamp(),
            ...(credit?.duplicate === true ? {} : { registrationBonusIqd }),
          },
          { merge: true },
        );

        if (credit?.duplicate !== true) {
          try {
            const userSnap = await db.collection("users").doc(driverId).get();
            const token =
              userSnap.data()?.fcmToken || existingData.fcmToken || null;
            await sendToToken(
              token,
              "رصيد ترويجي",
              `أُضيف ${registrationBonusIqd} د.ع إلى رصيدك الترويجي. يُستخدم للعمولة فقط وغير قابل للسحب.`,
              {
                type: "driver_registration_bonus",
                amountIqd: String(registrationBonusIqd),
                titleAr: "رصيد ترويجي",
                bodyAr: `أُضيف ${registrationBonusIqd} د.ع إلى رصيدك الترويجي. يُستخدم للعمولة فقط وغير قابل للسحب.`,
              },
              "default",
            );
          } catch (notifyError) {
            functions.logger.warn("registration bonus notify failed", {
              driverId,
              message: notifyError.message,
            });
          }
        }
      }
    } catch (bonusError) {
      functions.logger.error("registration bonus failed", {
        driverId,
        message: bonusError.message,
      });
    }
  }

  functions.logger.info("setDriverApprovalStatus", {
    driverId,
    status,
    registrationBonusIqd,
    reviewedBy: context.auth.uid,
  });

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: status === "approved" ? "driver.approved" : `driver.${status}`,
    entityType: "driver",
    entityId: driverId,
    details: { status, registrationBonusIqd },
  });

  return { ok: true, approvalStatus: status, registrationBonusIqd };
});

exports.resetPasswordByPhone = functions.https.onCall(passwordResetDisabled);

exports.testPing = functions.https.onCall(async () => {
  return { ok: true, ts: Date.now() };
});

exports.requestPasswordReset = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["customers", "allDrivers"]);
  const phone = normalizePhone(String(data.phone || "").trim());
  if (!phone) {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }

  const snapshot = await admin
    .firestore()
    .collection("users")
    .where("phone", "==", phone)
    .limit(1)
    .get();

  if (snapshot.empty) {
    throw new functions.https.HttpsError("not-found", "No account found for this phone number.");
  }

  const uid = snapshot.docs[0].id;
  let userRecord;
  try {
    userRecord = await admin.auth().getUser(uid);
  } catch (error) {
    throw new functions.https.HttpsError("not-found", "Account not found.");
  }

  if (!userRecord.email) {
    throw new functions.https.HttpsError("failed-precondition", "Account has no email identity.");
  }

  const resetLink = await admin.auth().generatePasswordResetLink(userRecord.email, {
    url: "https://hello-tiktok-57dc5.web.app",
  });
  return { resetLink };
});

exports.updateAccountPhone = authAdminCallable(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const newPhone = normalizePhone(String(data.newPhone || "").trim());
  if (!newPhone) {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }

  const uid = context.auth.uid;
  const digits = newPhone.replace(/\D/g, "");
  const newEmail = `${digits}@hello-tiktok.app`;

  await admin.auth().updateUser(uid, { email: newEmail });
  await admin.firestore().collection("users").doc(uid).set(
    { phone: newPhone },
    { merge: true },
  );

  const driverDoc = await admin.firestore().collection("drivers").doc(uid).get();
  if (driverDoc.exists) {
    await admin.firestore().collection("drivers").doc(uid).set(
      { phone: newPhone },
      { merge: true },
    );
  }

  return { ok: true, phone: newPhone };
});

async function deleteQueryBatch(query, batchSize = 100) {
  const snapshot = await query.limit(batchSize).get();
  if (snapshot.empty) {
    return;
  }

  const batch = admin.firestore().batch();
  snapshot.docs.forEach((doc) => batch.delete(doc.ref));
  await batch.commit();

  if (snapshot.size >= batchSize) {
    await deleteQueryBatch(query, batchSize);
  }
}

async function deleteCollection(ref) {
  await deleteQueryBatch(ref);
}

async function deleteAllSubcollections(docRef) {
  const subcollections = await docRef.listCollections();
  for (const collectionRef of subcollections) {
    await deleteCollection(collectionRef);
  }
}

async function deleteWhere(collectionName, field, value) {
  await deleteQueryBatch(
    admin.firestore().collection(collectionName).where(field, "==", value),
  );
}

async function deleteDriverFirestoreData(driverId) {
  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(driverId);
  // Remove the profile first so the admin list updates even if old
  // subcollections are slow to clean up.
  try {
    await driverRef.delete();
  } catch (error) {
    if (error.code !== 5 && error.code !== "not-found") {
      throw error;
    }
  }
  try {
    await deleteAllSubcollections(driverRef);
  } catch (error) {
    functions.logger.warn("deleteDriverFirestoreData subcollections skipped", {
      driverId,
      message: error.message,
    });
  }
}

const CLOSED_WITHDRAWAL_STATUSES = new Set(["completed", "rejected", "cancelled"]);

async function deleteWithdrawalSecret(requestId) {
  if (!requestId) return;
  try {
    await admin.firestore().collection("walletWithdrawalSecrets").doc(requestId).delete();
  } catch (error) {
    functions.logger.warn("deleteWithdrawalSecret failed", {
      requestId,
      message: error.message,
    });
  }
}

// Pending withdrawals are cancelled (the driver could cancel them anyway) and
// card numbers are erased. Approved/processing payouts keep the card number
// until an admin completes or rejects them; the secret is erased then.
async function closeWithdrawalsForDeletedDriver(driverId) {
  const db = admin.firestore();
  const snapshot = await db
    .collection("walletWithdrawalRequests")
    .where("driverId", "==", driverId)
    .get();
  for (const doc of snapshot.docs) {
    const status = String(doc.data()?.status || "");
    if (status === "pending") {
      await doc.ref.update({
        status: "cancelled",
        cancelReason: "account_deleted",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await deleteWithdrawalSecret(doc.id);
    } else if (CLOSED_WITHDRAWAL_STATUSES.has(status)) {
      await deleteWithdrawalSecret(doc.id);
    }
  }
}

async function deleteRideChatMedia(rideId) {
  try {
    await admin.storage().bucket().deleteFiles({ prefix: `ride_chat/${rideId}/` });
  } catch (error) {
    functions.logger.warn("deleteRideChatMedia skipped", {
      rideId,
      message: error.message,
    });
  }
}

// Deletes every ride that references this user (as customer or driver) plus each
// ride's chat messages subcollection, so no account data is left behind.
async function deleteRidesForUser(userId) {
  const db = admin.firestore();
  for (const field of ["customerId", "driverId"]) {
    // eslint-disable-next-line no-constant-condition
    while (true) {
      const snapshot = await db
        .collection("rides")
        .where(field, "==", userId)
        .limit(50)
        .get();
      if (snapshot.empty) {
        break;
      }
      for (const doc of snapshot.docs) {
        try {
          await deleteAllSubcollections(doc.ref);
        } catch (error) {
          functions.logger.warn("deleteRidesForUser messages skipped", {
            rideId: doc.id,
            message: error.message,
          });
        }
        await deleteRideChatMedia(doc.id);
        await doc.ref.delete();
      }
    }
  }
}

async function deleteSupportMessagesForUser(userId) {
  const db = admin.firestore();
  // eslint-disable-next-line no-constant-condition
  while (true) {
    const snapshot = await db
      .collection("support_messages")
      .where("userId", "==", userId)
      .limit(100)
      .get();
    if (snapshot.empty) {
      break;
    }
    const batch = db.batch();
    snapshot.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
  }
}

async function deleteUserFirestoreData(userId, role) {
  const db = admin.firestore();
  const userRef = db.collection("users").doc(userId);

  try {
    await deleteAllSubcollections(userRef);
  } catch (error) {
    functions.logger.warn("deleteUserFirestoreData subcollections skipped", {
      userId,
      message: error.message,
    });
  }

  if (role === "driver") {
    const driverDoc = await db.collection("drivers").doc(userId).get();
    if (driverDoc.exists) {
      await deleteDriverFirestoreData(userId);
    }
  }

  const relatedRecords = [
    ["driverRideRejections", "driverId"],
    ["rewardProgress", "driverId"],
    ["complaints", "userId"],
  ];
  for (const [collectionName, field] of relatedRecords) {
    try {
      await deleteWhere(collectionName, field, userId);
    } catch (error) {
      functions.logger.warn("deleteUserFirestoreData related records skipped", {
        userId,
        collectionName,
        message: error.message,
      });
    }
  }

  try {
    await closeWithdrawalsForDeletedDriver(userId);
  } catch (error) {
    functions.logger.warn("deleteUserFirestoreData withdrawals skipped", {
      userId,
      message: error.message,
    });
  }

  try {
    await deleteRidesForUser(userId);
  } catch (error) {
    functions.logger.warn("deleteUserFirestoreData rides skipped", {
      userId,
      message: error.message,
    });
  }

  try {
    await deleteSupportMessagesForUser(userId);
  } catch (error) {
    functions.logger.warn("deleteUserFirestoreData support skipped", {
      userId,
      message: error.message,
    });
  }

  try {
    await userRef.delete();
  } catch (error) {
    if (error.code !== 5 && error.code !== "not-found") {
      throw error;
    }
  }
}

async function markReleasedPhone(phone, userId) {
  const phoneKey = phoneKeyFromPhone(phone);
  if (!phoneKey) {
    return;
  }

  await admin.firestore().collection("released_phones").doc(phoneKey).set({
    phone,
    releasedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

function driverPhotoDownloadUrl(bucketName, objectPath, token) {
  return `https://firebasestorage.googleapis.com/v0/b/${bucketName}/o/${encodeURIComponent(objectPath)}?alt=media&token=${token}`;
}

exports.uploadDriverApplicationPhoto = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const payload = parseCallableData(data);
  const uid = context.auth.uid;
  const fileName = String(payload.fileName || "").trim();
  const base64 = String(payload.base64 || "").trim();

  if (!["id_photo.jpg", "profile_photo.jpg", "vehicle_photo.jpg"].includes(fileName)) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid photo file name.");
  }
  if (!base64) {
    throw new functions.https.HttpsError("invalid-argument", "Photo data required.");
  }

  let buffer;
  try {
    buffer = Buffer.from(base64, "base64");
  } catch (error) {
    throw new functions.https.HttpsError("invalid-argument", "Photo data is invalid.");
  }

  if (!buffer.length) {
    throw new functions.https.HttpsError("invalid-argument", "Photo file is empty.");
  }
  if (buffer.length > 15 * 1024 * 1024) {
    throw new functions.https.HttpsError("invalid-argument", "Photo is too large.");
  }

  const bucket = admin.storage().bucket();
  const objectPath = `driver_applications/${uid}/${fileName}`;
  const file = bucket.file(objectPath);
  const token = require("crypto").randomUUID();

  try {
    await file.save(buffer, {
      metadata: {
        contentType: "image/jpeg",
        metadata: {
          firebaseStorageDownloadTokens: token,
        },
      },
    });
  } catch (error) {
    functions.logger.error("uploadDriverApplicationPhoto save failed", {
      uid,
      fileName,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "unavailable",
      "Could not upload photo. Try again.",
    );
  }

  return {
    ok: true,
    url: driverPhotoDownloadUrl(bucket.name, objectPath, token),
  };
});

exports.submitDriverRegistration = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const payload = parseCallableData(data);
  const uid = context.auth.uid;
  const phone = normalizePhone(String(payload.phone || "").trim());
  const name = String(payload.name || "").trim();
  const vehicleType = String(payload.vehicleType || "Tuk-Tuk").trim() || "Tuk-Tuk";
  const vehiclePlate = String(payload.vehiclePlate || "").trim();
  const vehicleColor = String(payload.vehicleColor || "").trim();
  const vehicleColorNote = String(payload.vehicleColorNote || "").trim();
  const vehiclePhotoUrl = String(payload.vehiclePhotoUrl || "").trim();
  const licenseNumber = String(payload.licenseNumber || "").trim();
  const idPhotoUrl = String(payload.idPhotoUrl || "").trim();
  const profilePhotoUrl = String(payload.profilePhotoUrl || "").trim();
  const requestedDistrictId = String(payload.requestedDistrictId || "").trim();
  const requestedSubDistrictId = String(payload.requestedSubDistrictId || "").trim();

  if (!phone || phone === "+964") {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }
  if (!name) {
    throw new functions.https.HttpsError("invalid-argument", "Name is required.");
  }
  if (!vehiclePlate) {
    throw new functions.https.HttpsError("invalid-argument", "Plate number is required.");
  }
  if (!vehicleColor) {
    throw new functions.https.HttpsError("invalid-argument", "Vehicle color is required.");
  }
  if (!idPhotoUrl || !profilePhotoUrl) {
    throw new functions.https.HttpsError("invalid-argument", "Both photos are required.");
  }
  if (!requestedDistrictId || !requestedSubDistrictId) {
    throw new functions.https.HttpsError("invalid-argument", "Service area is required.");
  }

  const driverRef = admin.firestore().collection("drivers").doc(uid);
  const existing = await driverRef.get();
  const existingData = existing.exists ? existing.data() || {} : {};

  const walletPatch = {};
  if (existingData.walletBalanceIqd == null) {
    walletPatch.walletBalanceIqd = 0;
  }
  if (!existingData.walletStatus) {
    walletPatch.walletStatus = "blocked";
  }
  if (!existingData.walletUpdatedAt) {
    walletPatch.walletUpdatedAt = admin.firestore.FieldValue.serverTimestamp();
  }

  await driverRef.set(
    {
      phone,
      name,
      vehicleType,
      vehiclePlate,
      vehicleColor,
      ...(vehicleColorNote ? { vehicleColorNote } : {}),
      ...(vehiclePhotoUrl ? { vehiclePhotoUrl } : {}),
      licenseNumber,
      profilePhotoUrl,
      requestedDistrictId,
      requestedSubDistrictId,
      termsAcceptedAt: admin.firestore.FieldValue.serverTimestamp(),
      approvalStatus: "pending",
      isOnline: false,
      isBlocked: false,
      hasActiveRide: false,
      cancelledRidesCount: existingData.cancelledRidesCount || 0,
      createdAt: existingData.createdAt || admin.firestore.FieldValue.serverTimestamp(),
      ...walletPatch,
    },
    { merge: true },
  );

  await admin.firestore().collection("users").doc(uid).set(
    {
      phone,
      name,
      role: "driver",
      profilePhotoUrl,
    },
    { merge: true },
  );

  // Notify managers about the new pending driver (best effort).
  try {
    const managers = await admin
      .firestore()
      .collection("users")
      .where("role", "==", "manager")
      .limit(20)
      .get();
    for (const doc of managers.docs) {
      const token = doc.data()?.fcmToken;
      await sendToToken(
        token,
        "New driver pending",
        `${name || "Driver"} submitted registration`,
        {
          type: "driver_pending_approval",
          driverId: uid,
          titleAr: "سائق بانتظار الموافقة",
          bodyAr: `${name || "سائق"} قدّم طلب تسجيل`,
        },
        "default",
      );
    }
  } catch (error) {
    functions.logger.warn("pending driver manager notify failed", {
      message: error.message,
    });
  }

  return { ok: true };
});

function decodeDriverPhoto(raw) {
  let text = String(raw || "").trim();
  const comma = text.indexOf(",");
  if (text.startsWith("data:") && comma >= 0) {
    text = text.substring(comma + 1);
  }
  const buffer = Buffer.from(text, "base64");
  if (!buffer.length || buffer.length > 5 * 1024 * 1024) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Each photo must be a non-empty image under 5 MB.",
    );
  }
  let contentType = "image/jpeg";
  if (buffer[0] === 0x89 && buffer[1] === 0x50) contentType = "image/png";
  else if (buffer[0] === 0x52 && buffer[1] === 0x49) contentType = "image/webp";
  return { buffer, contentType };
}

async function saveCreatedDriverPhoto(uid, fileName, photo) {
  const bucket = admin.storage().bucket();
  const objectPath = `driver_applications/${uid}/${fileName}`;
  const token = require("crypto").randomUUID();
  await bucket.file(objectPath).save(photo.buffer, {
    metadata: {
      contentType: photo.contentType,
      metadata: { firebaseStorageDownloadTokens: token },
    },
  });
  return driverPhotoDownloadUrl(bucket.name, objectPath, token);
}

async function assertActiveDriverWorkArea(provinceId, districtId, subDistrictId) {
  const db = admin.firestore();
  const [provinceSnap, districtSnap, subSnap] = await Promise.all([
    db.collection("serviceProvinces").doc(provinceId).get(),
    db.collection("serviceDistricts").doc(districtId).get(),
    db.collection("serviceSubDistricts").doc(subDistrictId).get(),
  ]);
  if (!provinceSnap.exists || !districtSnap.exists || !subSnap.exists) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Choose an active work area.",
    );
  }
  const province = provinceSnap.data() || {};
  const district = districtSnap.data() || {};
  const sub = subSnap.data() || {};
  if (String(district.provinceId || "") !== provinceId) {
    throw new functions.https.HttpsError("invalid-argument", "District does not match the governorate.");
  }
  if (
    String(sub.districtId || "") !== districtId ||
    (sub.provinceId && String(sub.provinceId) !== provinceId)
  ) {
    throw new functions.https.HttpsError("invalid-argument", "Subdistrict does not match the district.");
  }
  if (
    province.status !== "active" ||
    district.status !== "active" ||
    sub.status !== "active"
  ) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "That work area is not active.",
    );
  }
  const countryId = String(province.countryId || district.countryId || "");
  if (countryId) {
    const countrySnap = await db.collection("serviceCountries").doc(countryId).get();
    if (countrySnap.exists && countrySnap.data()?.status !== "active") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "That work area is not active.",
      );
    }
  }
  const lat = Number(sub.latitude);
  const lng = Number(sub.longitude);
  return {
    latitude: Number.isFinite(lat) ? lat : null,
    longitude: Number.isFinite(lng) ? lng : null,
  };
}

async function deleteCreatedDriverArtifacts(uid) {
  const db = admin.firestore();
  await admin.auth().deleteUser(uid).catch(() => {});
  await db.collection("users").doc(uid).delete().catch(() => {});
  await db.collection("drivers").doc(uid).delete().catch(() => {});
  const bucket = admin.storage().bucket();
  await bucket.file(`driver_applications/${uid}/id_photo.jpg`).delete({ ignoreNotFound: true }).catch(() => {});
  await bucket.file(`driver_applications/${uid}/profile_photo.jpg`).delete({ ignoreNotFound: true }).catch(() => {});
}

exports.createApprovedDriver = functions
  .runWith({ timeoutSeconds: 120, memory: "512MB" })
  .https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["allDrivers"]);

    const payload = parseCallableData(data);
    const name = String(payload.name || "").trim();
    const phone = normalizePhone(String(payload.phone || "").trim());
    const password = String(payload.password || "");
    const age = Math.trunc(Number(payload.age));
    const vehiclePlate = String(payload.vehiclePlate || "").trim();
    const vehicleColor = String(payload.vehicleColor || "").trim();
    const vehicleColorNote = String(payload.vehicleColorNote || "").trim();
    const provinceId = String(payload.provinceId || "").trim();
    const districtId = String(payload.districtId || "").trim();
    const subDistrictId = String(payload.subDistrictId || "").trim();
    const promotionalBalanceIqd = Math.max(
      0,
      Math.trunc(Number(payload.promotionalBalanceIqd) || 0),
    );
    const national = phone.replace(/\D/g, "").replace(/^964/, "");

    if (!name) {
      throw new functions.https.HttpsError("invalid-argument", "Name is required.");
    }
    if (!/^7\d{9}$/.test(national)) {
      throw new functions.https.HttpsError("invalid-argument", "Enter a valid Iraqi mobile number.");
    }
    if (password.length < 6) {
      throw new functions.https.HttpsError("invalid-argument", "Password must be at least 6 characters.");
    }
    if (!Number.isFinite(age) || age < 18 || age > 100) {
      throw new functions.https.HttpsError("invalid-argument", "Driver must be 18 or older.");
    }
    if (!vehiclePlate || !vehicleColor) {
      throw new functions.https.HttpsError("invalid-argument", "Plate number and tuk-tuk colour are required.");
    }
    if (vehicleColor === "other" && !vehicleColorNote) {
      throw new functions.https.HttpsError("invalid-argument", "Enter the tuk-tuk colour.");
    }
    if (!provinceId || !districtId || !subDistrictId) {
      throw new functions.https.HttpsError("invalid-argument", "Choose an active work area.");
    }
    if (promotionalBalanceIqd > 100000000) {
      throw new functions.https.HttpsError("invalid-argument", "Promotional balance is too large.");
    }

    const idPhoto = readOptionalDriverPhoto(payload.idPhotoBase64, decodeDriverPhoto);
    const profilePhoto = readOptionalDriverPhoto(
      payload.profilePhotoBase64,
      decodeDriverPhoto,
    );
    const area = await assertActiveDriverWorkArea(provinceId, districtId, subDistrictId);

    const authEmail = `${phone.replace(/\D/g, "")}@hello-tiktok.app`;
    try {
      await admin.auth().getUserByEmail(authEmail);
      throw new functions.https.HttpsError(
        "already-exists",
        "This phone number is already registered.",
      );
    } catch (error) {
      if (error instanceof functions.https.HttpsError) throw error;
      if (error.code !== "auth/user-not-found") {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Could not verify the phone number. Try again.",
        );
      }
    }

    const phoneTaken = await admin
      .firestore()
      .collection("users")
      .where("phone", "==", phone)
      .limit(1)
      .get();
    if (!phoneTaken.empty) {
      throw new functions.https.HttpsError(
        "already-exists",
        "This phone number is already registered.",
      );
    }

    let userRecord;
    try {
      userRecord = await admin.auth().createUser({
        email: authEmail,
        password,
        displayName: name,
      });
    } catch (error) {
      if (error.code === "auth/email-already-exists") {
        throw new functions.https.HttpsError(
          "already-exists",
          "This phone number is already registered.",
        );
      }
      functions.logger.error("createApprovedDriver auth failed", {
        code: error.code,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Could not create the driver login. Try again.",
      );
    }

    const uid = userRecord.uid;
    try {
      let profilePhotoUrl = "";
      if (profilePhoto) {
        profilePhotoUrl = await saveCreatedDriverPhoto(uid, "profile_photo.jpg", profilePhoto);
      }
      if (idPhoto) {
        await saveCreatedDriverPhoto(uid, "id_photo.jpg", idPhoto);
      }

      const db = admin.firestore();
      const driverRef = db.collection("drivers").doc(uid);
      const lat = area.latitude;
      const lng = area.longitude;
      const hasCenter = lat != null && lng != null && !(lat === 0 && lng === 0);
      await db.collection("users").doc(uid).set({
        phone,
        name,
        role: "driver",
        age,
        profilePhotoUrl,
        isBlocked: false,
        isRemoved: false,
        cancelledRidesCount: 0,
        mustChangePassword: true,
        createdBy: context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      await driverRef.set({
        phone,
        name,
        vehicleType: "Tuk-Tuk",
        vehiclePlate,
        vehicleColor,
        ...(vehicleColorNote ? { vehicleColorNote } : {}),
        licenseNumber: "",
        profilePhotoUrl,
        requestedDistrictId: districtId,
        requestedSubDistrictId: subDistrictId,
        assignedProvinceId: provinceId,
        assignedDistrictId: districtId,
        assignedSubDistrictId: subDistrictId,
        approvalStatus: "approved",
        reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
        isOnline: false,
        isBlocked: false,
        isRemoved: false,
        hasActiveRide: false,
        cancelledRidesCount: 0,
        createdBy: context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        walletBalanceIqd: 0,
        walletWelcomeLockedIqd: 0,
        walletWithdrawalReservedIqd: 0,
        walletStatus: "blocked",
        walletUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...(hasCenter
          ? {
              latitude: lat,
              longitude: lng,
              geohash: encodeGeohash(lat, lng),
              locationUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }
          : {}),
      });

      const phoneKey = phone.replace(/\D/g, "");
      if (phoneKey) {
        await db.collection("released_phones").doc(phoneKey).delete().catch(() => {});
      }

      let registrationBonusIqd = 0;
      if (promotionalBalanceIqd > 0) {
        const credit = await applyWalletDelta({
          driverId: uid,
          amountIqd: promotionalBalanceIqd,
          type: "bonus",
          createdBy: context.auth.uid,
          note: "Promotional balance",
          description: "Non-withdrawable promotional balance for commissions",
          referenceId: `REG-BONUS-${uid}`,
          idempotencyKey: `REG-BONUS-${uid}`,
          lockPromotional: true,
        });
        registrationBonusIqd = promotionalBalanceIqd;
        if (promotionsRuntime.mod && credit?.duplicate !== true) {
          await promotionsRuntime.mod
            .recordExpense("welcomeCreditIqd", promotionalBalanceIqd)
            .catch(() => {});
        }
        await driverRef
          .set(
            {
              registrationBonusGrantedAt: admin.firestore.FieldValue.serverTimestamp(),
              ...(credit?.duplicate === true ? {} : { registrationBonusIqd }),
            },
            { merge: true },
          )
          .catch((stampError) => {
            functions.logger.warn("createApprovedDriver bonus stamp failed", {
              uid,
              message: stampError.message,
            });
          });
      }

      await writeAdminAuditLog({
        adminId: context.auth.uid,
        action: "driver.created",
        entityType: "driver",
        entityId: uid,
        details: {
          approvalStatus: "approved",
          registrationBonusIqd,
          provinceId,
          districtId,
          subDistrictId,
        },
      });

      return { ok: true, uid, registrationBonusIqd };
    } catch (error) {
      await deleteCreatedDriverArtifacts(uid);
      if (error instanceof functions.https.HttpsError) throw error;
      functions.logger.error("createApprovedDriver failed", {
        uid,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Could not save the driver account. Try again.",
      );
    }
  });

exports.adminSetDriverProfilePhoto = functions
  .runWith({ timeoutSeconds: 60, memory: "512MB" })
  .https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["allDrivers"]);

    const payload = parseCallableData(data);
    const driverId = String(payload.driverId || "").trim();
    if (!driverId) {
      throw new functions.https.HttpsError("invalid-argument", "Driver id required.");
    }

    const driverRef = admin.firestore().collection("drivers").doc(driverId);
    const driverDoc = await driverRef.get();
    if (!driverDoc.exists) {
      throw new functions.https.HttpsError("not-found", "Driver account was not found.");
    }

    const profilePhoto = readOptionalDriverPhoto(
      payload.profilePhotoBase64,
      decodeDriverPhoto,
    );
    if (!profilePhoto) {
      throw new functions.https.HttpsError("invalid-argument", "Profile photo is required.");
    }

    const profilePhotoUrl = await saveCreatedDriverPhoto(
      driverId,
      "profile_photo.jpg",
      profilePhoto,
    );
    await driverRef.set({ profilePhotoUrl }, { merge: true });
    await admin.firestore().collection("users").doc(driverId).set(
      { profilePhotoUrl },
      { merge: true },
    );

    await writeAdminAuditLog({
      adminId: context.auth.uid,
      action: "driver.profile_photo",
      entityType: "driver",
      entityId: driverId,
    }).catch(() => {});

    return { ok: true, profilePhotoUrl };
  });

exports.completeRequiredPasswordChange = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const payload = parseCallableData(data);
  const newPassword = String(payload.newPassword || "");
  if (newPassword.length < 6 || newPassword.length > 128) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Password must be at least 6 characters.",
    );
  }

  const uid = context.auth.uid;
  const userRef = admin.firestore().collection("users").doc(uid);
  const userDoc = await userRef.get();
  if (!userDoc.exists || userDoc.data()?.mustChangePassword !== true) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "A password change is not required for this account.",
    );
  }

  try {
    await admin.auth().updateUser(uid, { password: newPassword });
  } catch (error) {
    functions.logger.error("completeRequiredPasswordChange failed", {
      uid,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Could not update the password. Try again.",
    );
  }

  await userRef.set({ mustChangePassword: false }, { merge: true });
  return { ok: true };
});

/** Admin-only customer password reset (Auth Admin SDK). Never logs the password. */
exports.adminResetCustomerPassword = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["customers"]);
  const payload = parseCallableData(data);
  const customerId = String(payload.customerId || "").trim();
  const reason = String(payload.reason || "").trim();
  let newPassword;
  try {
    newPassword = assertAdminCustomerPassword(payload.newPassword);
  } catch (error) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      error.message || "Invalid password.",
    );
  }
  const confirmPassword = String(payload.confirmPassword || "");
  if (!customerId) {
    throw new functions.https.HttpsError("invalid-argument", "customerId required.");
  }
  if (!reason || reason.length < 3) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "A short reason is required after verifying the customer.",
    );
  }
  if (confirmPassword !== newPassword) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Password confirmation does not match.",
    );
  }

  const userRef = admin.firestore().collection("users").doc(customerId);
  const userSnap = await userRef.get();
  if (!userSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Customer not found.");
  }
  const userData = userSnap.data() || {};
  if (String(userData.role || "") !== "customer") {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Only customer accounts can be reset here.",
    );
  }

  try {
    await admin.auth().updateUser(customerId, { password: newPassword });
  } catch (error) {
    functions.logger.error("adminResetCustomerPassword update failed", {
      customerId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Could not reset the password. Try again.",
    );
  }

  try {
    await admin.auth().revokeRefreshTokens(customerId);
  } catch (error) {
    functions.logger.warn("adminResetCustomerPassword revoke tokens failed", {
      customerId,
      message: error.message,
    });
  }

  await userRef.set(
    {
      passwordResetAt: admin.firestore.FieldValue.serverTimestamp(),
      passwordResetBy: context.auth.uid,
      // Do not store the password. Reason is audit-only metadata.
      lastPasswordResetReason: reason.slice(0, 200),
    },
    { merge: true },
  );

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "customer.password_reset",
    entityType: "user",
    entityId: customerId,
    details: {
      reason: reason.slice(0, 200),
      customerPhone: String(userData.phone || ""),
      customerName: String(userData.name || ""),
    },
  });

  try {
    const token = userData.fcmToken || null;
    const locale = normalizeAppLocale(userData.appLocale || "ar");
    const copy =
      locale === "en"
        ? {
            title: "Password reset",
            body: "An administrator reset your Hello Tuk-Tuk password. Sign in with the new password.",
          }
        : {
            title: "تم إعادة تعيين كلمة المرور",
            body: "أعاد أحد المسؤولين تعيين كلمة مرور حسابك في Hello Tuk-Tuk. سجّل الدخول بكلمة المرور الجديدة.",
          };
    await sendToToken(
      token,
      copy.title,
      copy.body,
      { type: "customer_password_reset", customerId },
      "default",
    );
  } catch (error) {
    functions.logger.warn("adminResetCustomerPassword notify failed", {
      customerId,
      message: error.message,
    });
  }

  return { ok: true };
});

/*
 * SOURCE ONLY — adminResetDriverPassword and adminUpdateUserPhone are not
 * deployed to production until product/security approval (see Stage A notes).
 */

/** Admin-only driver password reset (Auth Admin SDK). Never logs the password. */
exports.adminResetDriverPassword = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);
  const payload = parseCallableData(data);
  const driverId = String(payload.driverId || "").trim();
  const reason = String(payload.reason || "").trim();
  let resolved;
  try {
    resolved = resolveAdminPasswordReset(payload);
  } catch (error) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      error.message || "Invalid password.",
    );
  }
  const { password: newPassword, mustChangePassword } = resolved;

  if (!driverId) {
    throw new functions.https.HttpsError("invalid-argument", "driverId required.");
  }
  if (!reason || reason.length < 3) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "A short reason is required after verifying the driver.",
    );
  }

  const userRef = admin.firestore().collection("users").doc(driverId);
  const driverRef = admin.firestore().collection("drivers").doc(driverId);
  const [userSnap, driverSnap] = await Promise.all([userRef.get(), driverRef.get()]);
  if (!userSnap.exists && !driverSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Driver not found.");
  }
  const userData = userSnap.exists ? userSnap.data() || {} : {};
  if (!isDriverTarget({ userData, driverDocExists: driverSnap.exists })) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Only driver accounts can be reset here.",
    );
  }

  try {
    await admin.auth().updateUser(driverId, { password: newPassword });
  } catch (error) {
    functions.logger.error("adminResetDriverPassword update failed", {
      driverId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Could not reset the password. Try again.",
    );
  }

  try {
    await admin.auth().revokeRefreshTokens(driverId);
  } catch (error) {
    functions.logger.warn("adminResetDriverPassword revoke tokens failed", {
      driverId,
      message: error.message,
    });
  }

  const profilePatch = {
    passwordResetAt: admin.firestore.FieldValue.serverTimestamp(),
    passwordResetBy: context.auth.uid,
    lastPasswordResetReason: reason.slice(0, 200),
  };
  if (mustChangePassword) {
    profilePatch.mustChangePassword = true;
  }
  await userRef.set(profilePatch, { merge: true });
  if (driverSnap.exists && mustChangePassword) {
    await driverRef.set({ mustChangePassword: true }, { merge: true });
  }

  const driverPhone =
    String(userData.phone || "") || String((driverSnap.data() || {}).phone || "");
  const driverName =
    String(userData.name || "") || String((driverSnap.data() || {}).name || "");

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "driver.password_reset",
    entityType: "driver",
    entityId: driverId,
    details: {
      reason: reason.slice(0, 200),
      driverPhone,
      driverName,
      mustChangePassword: mustChangePassword === true,
      temporaryPasswordIssued: resolved.wasGenerated === true,
    },
  });

  try {
    const token =
      userData.fcmToken || (driverSnap.exists ? driverSnap.data()?.fcmToken : null) || null;
    const locale = normalizeAppLocale(userData.appLocale || "ar");
    const copy =
      locale === "en"
        ? {
            title: "Password reset",
            body: "An administrator reset your Hello Tuk-Tuk driver password. Sign in with the new password.",
          }
        : {
            title: "تم إعادة تعيين كلمة المرور",
            body: "أعاد أحد المسؤولين تعيين كلمة مرور حساب السائق في Hello Tuk-Tuk. سجّل الدخول بكلمة المرور الجديدة.",
          };
    await sendToToken(
      token,
      copy.title,
      copy.body,
      { type: "driver_password_reset", driverId },
      "default",
    );
  } catch (error) {
    functions.logger.warn("adminResetDriverPassword notify failed", {
      driverId,
      message: error.message,
    });
  }

  if (resolved.wasGenerated === true) {
    return { ok: true, temporaryPassword: newPassword };
  }
  return { ok: true };
});

/** Admin-assisted phone change for customers or drivers; preserves Auth uid. */
exports.adminUpdateUserPhone = authAdminCallable(async (data, context) => {
  const payload = parseCallableData(data);
  const userId = String(payload.userId || "").trim();
  const reason = String(payload.reason || "").trim();
  const newPhone = normalizePhone(String(payload.newPhone || "").trim());

  if (!userId) {
    throw new functions.https.HttpsError("invalid-argument", "userId required.");
  }
  if (!reason || reason.length < 3) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "A short reason is required for this phone change.",
    );
  }
  if (!newPhone || newPhone === "+964") {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }
  try {
    assertIraqiMobileNormalized(newPhone);
  } catch (error) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      error.message || "Enter a valid Iraqi mobile number.",
    );
  }

  const userRef = admin.firestore().collection("users").doc(userId);
  const driverRef = admin.firestore().collection("drivers").doc(userId);
  const [userSnap, driverSnap] = await Promise.all([userRef.get(), driverRef.get()]);
  if (!userSnap.exists && !driverSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Account not found.");
  }

  const userData = userSnap.exists ? userSnap.data() || {} : {};
  const accountKind = classifyAccountRole({
    userData,
    driverDocExists: driverSnap.exists,
  });
  if (accountKind === "admin") {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Manager and assistant accounts cannot be changed here.",
    );
  }
  if (accountKind === "customer") {
    await assertAdminPermissionAny(context, ["customers"]);
  } else if (accountKind === "driver") {
    await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);
  } else {
    throw new functions.https.HttpsError("failed-precondition", "Unsupported account type.");
  }

  const previousPhone =
    normalizePhone(String(userData.phone || "")) ||
    normalizePhone(String((driverSnap.data() || {}).phone || ""));
  if (previousPhone && previousPhone === newPhone) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "The account already uses this phone number.",
    );
  }

  const newEmail = syntheticAuthEmailFromPhone(newPhone);
  if (!newEmail) {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }

  try {
    const existingAuth = await admin.auth().getUserByEmail(newEmail);
    if (phoneConflictForUid(existingAuth.uid, userId)) {
      throw new functions.https.HttpsError(
        "already-exists",
        "This phone number is already registered.",
      );
    }
  } catch (error) {
    if (error instanceof functions.https.HttpsError) {
      throw error;
    }
    if (error.code !== "auth/user-not-found") {
      functions.logger.error("adminUpdateUserPhone auth lookup failed", {
        userId,
        code: error.code,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Could not verify the phone number. Try again.",
      );
    }
  }

  const phoneTaken = await admin
    .firestore()
    .collection("users")
    .where("phone", "==", newPhone)
    .limit(1)
    .get();
  if (
    !phoneTaken.empty &&
    phoneConflictForUid(phoneTaken.docs[0].id, userId)
  ) {
    throw new functions.https.HttpsError(
      "already-exists",
      "This phone number is already registered.",
    );
  }

  try {
    await admin.auth().updateUser(userId, { email: newEmail });
  } catch (error) {
    functions.logger.error("adminUpdateUserPhone auth update failed", {
      userId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Could not update login credentials. Try again.",
    );
  }

  const batch = admin.firestore().batch();
  batch.set(userRef, { phone: newPhone, phoneUpdatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
  if (driverSnap.exists || accountKind === "driver") {
    batch.set(driverRef, { phone: newPhone }, { merge: true });
  }
  await batch.commit();

  const phoneKey = phoneKeyFromPhone(newPhone);
  if (phoneKey) {
    await admin.firestore().collection("released_phones").doc(phoneKey).delete().catch(() => {});
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "account.phone_update",
    entityType: accountKind === "driver" ? "driver" : "user",
    entityId: userId,
    details: {
      reason: reason.slice(0, 200),
      previousPhone: previousPhone || "",
      newPhone,
      accountKind,
    },
  });

  return { ok: true, phone: newPhone };
});

async function resolveStoragePhotoUrl(bucket, objectPath) {
  const file = bucket.file(objectPath);
  const [exists] = await file.exists();
  if (!exists) {
    return "";
  }

  const [metadata] = await file.getMetadata();
  let token = String(metadata.metadata?.firebaseStorageDownloadTokens || "").split(",")[0].trim();
  if (!token) {
    token = require("crypto").randomUUID();
    await file.setMetadata({
      metadata: {
        firebaseStorageDownloadTokens: token,
      },
    });
  }

  return driverPhotoDownloadUrl(bucket.name, objectPath, token);
}

exports.syncDriverDocumentsFromStorage = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);

  const payload = parseCallableData(data);
  const driverId = String(payload.driverId || "").trim();
  if (!driverId) {
    throw new functions.https.HttpsError("invalid-argument", "Driver id required.");
  }

  // ID photos are served to admins only through getDriverPhotoForAdmin; a
  // tokenised URL on the driver doc would be readable by every signed-in user.
  const bucket = admin.storage().bucket();
  const idPhotoUrl = "";
  const profilePhotoUrl = await resolveStoragePhotoUrl(
    bucket,
    `driver_applications/${driverId}/profile_photo.jpg`,
  );

  const updates = {};
  if (profilePhotoUrl) {
    updates.profilePhotoUrl = profilePhotoUrl;
  }

  if (Object.keys(updates).length > 0) {
    await admin.firestore().collection("drivers").doc(driverId).set(updates, { merge: true });
    if (updates.profilePhotoUrl) {
      await admin.firestore().collection("users").doc(driverId).set(
        { profilePhotoUrl: updates.profilePhotoUrl },
        { merge: true },
      );
    }
  }

  return { ok: true, idPhotoUrl, profilePhotoUrl };
});

exports.getDriverPhotoForAdmin = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);

  const payload = parseCallableData(data);
  const driverId = String(payload.driverId || "").trim();
  const fileName = String(payload.fileName || "").trim();

  if (!driverId) {
    throw new functions.https.HttpsError("invalid-argument", "Driver id required.");
  }
  if (!["id_photo.jpg", "profile_photo.jpg"].includes(fileName)) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid photo file name.");
  }

  const bucket = admin.storage().bucket();
  const objectPath = `driver_applications/${driverId}/${fileName}`;
  const file = bucket.file(objectPath);
  const [exists] = await file.exists();
  if (!exists) {
    throw new functions.https.HttpsError("not-found", "Photo not found.");
  }

  const [buffer] = await file.download();
  const [metadata] = await file.getMetadata();
  return {
    ok: true,
    base64: buffer.toString("base64"),
    contentType: metadata.contentType || "image/jpeg",
  };
});

exports.getWalletReceiptForAdmin = authAdminCallable(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);

  const payload = parseCallableData(data);
  const driverId = String(payload.driverId || "").trim();
  const screenshotUrl = String(payload.screenshotUrl || payload.url || "").trim();

  if (!driverId || !screenshotUrl) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "driverId and screenshotUrl required.",
    );
  }

  const bucket = admin.storage().bucket();
  let objectPath = "";

  try {
    const parsed = new URL(screenshotUrl);
    const segments = parsed.pathname.split("/");
    const oIndex = segments.indexOf("o");
    if (oIndex >= 0 && segments[oIndex + 1]) {
      objectPath = decodeURIComponent(segments[oIndex + 1]);
    }
  } catch (_) {
    objectPath = "";
  }

  if (!objectPath || !objectPath.startsWith(`wallet_recharges/${driverId}/`)) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Invalid wallet receipt path.",
    );
  }

  const file = bucket.file(objectPath);
  const [exists] = await file.exists();
  if (!exists) {
    throw new functions.https.HttpsError("not-found", "Receipt image not found.");
  }

  const [buffer] = await file.download();
  const [metadata] = await file.getMetadata();
  return {
    ok: true,
    base64: buffer.toString("base64"),
    contentType: metadata.contentType || "image/jpeg",
  };
});

function phoneKeyFromPhone(phone) {
  return String(phone || "").replace(/\D/g, "");
}

async function deleteAuthUserForPhone(phone) {
  const phoneKey = phoneKeyFromPhone(phone);
  if (!phoneKey) {
    return false;
  }

  try {
    const userRecord = await admin.auth().getUserByEmail(authEmailFromPhoneKey(phoneKey));
    await admin.auth().deleteUser(userRecord.uid);
    return true;
  } catch (error) {
    if (error.code === "auth/user-not-found") {
      return false;
    }
    functions.logger.warn("deleteAuthUserForPhone skipped", {
      phoneKey,
      code: error.code,
      message: error.message,
    });
    return false;
  }
}

async function deleteAccountStorageFiles(userId) {
  if (!userId || userId.startsWith("fake_")) {
    return;
  }

  try {
    const bucket = admin.storage().bucket();
    await bucket.deleteFiles({ prefix: `driver_applications/${userId}/` });
  } catch (error) {
    functions.logger.warn("deleteAccountStorageFiles driver docs skipped", {
      userId,
      message: error.message,
    });
  }

  try {
    const bucket = admin.storage().bucket();
    await bucket.file(`user_profiles/${userId}/profile_photo.jpg`).delete();
  } catch (error) {
    if (error.code !== 404) {
      functions.logger.warn("deleteAccountStorageFiles profile photo skipped", {
        userId,
        message: error.message,
      });
    }
  }
}

async function deleteAuthCredentialsForAccount(userId, phone) {
  let deletedPrimary = false;

  if (userId) {
    try {
      await admin.auth().deleteUser(userId);
      deletedPrimary = true;
    } catch (error) {
      if (error.code !== "auth/user-not-found") {
        throw error;
      }
    }
  }

  const phoneKey = phoneKeyFromPhone(phone);
  if (!phoneKey) {
    return deletedPrimary;
  }

  try {
    const userRecord = await admin.auth().getUserByEmail(authEmailFromPhoneKey(phoneKey));
    if (!userId || userRecord.uid !== userId) {
      await admin.auth().deleteUser(userRecord.uid);
      deletedPrimary = true;
    }
  } catch (error) {
    if (error.code === "auth/user-not-found") {
      return deletedPrimary;
    }
    if (deletedPrimary) {
      functions.logger.warn("deleteAuthCredentialsForAccount phone lookup skipped", {
        phoneKey,
        code: error.code,
        message: error.message,
      });
      return deletedPrimary;
    }
    throw error;
  }

  return deletedPrimary;
}

async function clearReleasedPhone(phone) {
  const phoneKey = phoneKeyFromPhone(phone);
  if (!phoneKey) {
    return;
  }
  await admin.firestore().collection("released_phones").doc(phoneKey).delete().catch(() => {});
}

async function cleanupDeletedAccountArtifacts(phone, knownUid) {
  const db = admin.firestore();
  const phoneKey = phoneKeyFromPhone(phone);
  if (!phoneKey) {
    return;
  }

  try {
    const userRecord = await admin.auth().getUserByEmail(authEmailFromPhoneKey(phoneKey));
    if (!knownUid || userRecord.uid !== knownUid) {
      const staleUserRef = db.collection("users").doc(userRecord.uid);
      if ((await staleUserRef.get()).exists) {
        await staleUserRef.delete();
      }
      const staleDriverRef = db.collection("drivers").doc(userRecord.uid);
      if ((await staleDriverRef.get()).exists) {
        await deleteDriverFirestoreData(userRecord.uid);
      }
      await admin.auth().deleteUser(userRecord.uid);
    }
  } catch (error) {
    if (error.code !== "auth/user-not-found") {
      functions.logger.warn("Auth cleanup skipped", {
        phoneKey,
        code: error.code,
        message: error.message,
      });
    }
  }

  await clearReleasedPhone(phone);
}

function parseCallableData(data) {
  if (data && typeof data === "object" && data.data && typeof data.data === "object") {
    return data.data;
  }
  return data && typeof data === "object" ? data : {};
}

async function runRegisterWithPhonePassword(data) {
  const payload = parseCallableData(data);
  const phone = normalizePhone(String(payload.phone || "").trim());
  const password = String(payload.password || "");
  const fullName = String(payload.fullName || "").trim();
  const role = String(payload.role || "customer").trim();

  if (!phone || phone === "+964") {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }
  if (password.length < 6) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Password must be at least 6 characters.",
    );
  }
  if (!fullName) {
    throw new functions.https.HttpsError("invalid-argument", "Full name required.");
  }
  if (!["customer", "driver"].includes(role)) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid account type.");
  }

  const phoneKey = phoneKeyFromPhone(phone);
  const authEmail = authEmailFromPhoneKey(phoneKey);

  try {
    const existing = await admin.auth().getUserByEmail(authEmail);
    functions.logger.warn("registerWithPhonePassword blocked duplicate auth user", {
      phoneKey,
      uid: existing.uid,
    });
    throw new functions.https.HttpsError(
      "already-exists",
      "An account with this phone number already exists.",
    );
  } catch (error) {
    if (error instanceof functions.https.HttpsError) {
      throw error;
    }
    if (error.code !== "auth/user-not-found") {
      functions.logger.error("registerWithPhonePassword auth lookup failed", {
        phoneKey,
        code: error.code,
        message: error.message,
      });
      throw new functions.https.HttpsError(
        "internal",
        "Could not verify phone number. Try again.",
      );
    }
  }

  let userRecord;
  try {
    userRecord = await admin.auth().createUser({
      email: authEmail,
      password,
      displayName: fullName,
    });
  } catch (error) {
    if (error.code === "auth/email-already-exists") {
      throw new functions.https.HttpsError(
        "already-exists",
        "An account with this phone number already exists.",
      );
    }
    functions.logger.error("registerWithPhonePassword createUser failed", {
      phoneKey,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "internal",
      "Could not create login account. Try again.",
    );
  }

  return { ok: true, uid: userRecord.uid, phone, role };
}

exports.deleteUserAccount = functions
  .runWith({
    serviceAccount: AUTH_ADMIN_SERVICE_ACCOUNT,
    timeoutSeconds: 120,
    memory: "512MB",
  })
  .https.onCall(async (data, context) => {
  const payload = parseCallableData(data);
  const targetUserId = String(payload.userId || "").trim();
  if (!targetUserId) {
    throw new functions.https.HttpsError("invalid-argument", "User id required.");
  }

  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  if (context.auth.uid === targetUserId) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "You cannot delete your own account from the admin panel.",
    );
  }

  if (targetUserId.startsWith("fake_")) {
    await assertAdminPermission(context, "allDrivers");
    return { ok: true, deletedAuth: false };
  }

  let role = String(payload.role || "").trim();
  let phone = normalizePhone(String(payload.phone || "").trim());

  const userDoc = await admin.firestore().collection("users").doc(targetUserId).get();
  const driverDoc = await admin.firestore().collection("drivers").doc(targetUserId).get();

  if (userDoc.exists && userDoc.data()) {
    if (!role) {
      role = String(userDoc.data().role || "");
    }
    if (!phone || phone === "+964") {
      phone = normalizePhone(String(userDoc.data().phone || ""));
    }
  }

  if (driverDoc.exists && driverDoc.data()) {
    if (!role) {
      role = "driver";
    }
    if (!phone || phone === "+964") {
      phone = normalizePhone(String(driverDoc.data().phone || ""));
    }
  }

  if (!userDoc.exists && !driverDoc.exists) {
    throw new functions.https.HttpsError("not-found", "Account not found.");
  }

  if (!role) {
    throw new functions.https.HttpsError("invalid-argument", "Account role required.");
  }

  if (role === "manager" || role === "assistant") {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Manager and assistant accounts cannot be deleted here.",
    );
  }

  if (role === "customer") {
    await assertAdminPermissionAny(context, ["customers"]);
  } else if (role === "driver") {
    await assertAdminPermissionAny(context, ["allDrivers", "pendingDrivers"]);
  } else {
    throw new functions.https.HttpsError("failed-precondition", "Unsupported account type.");
  }

  let deletedAuth = false;
  let deletedFirestore = false;

  try {
    deletedAuth = await deleteAuthCredentialsForAccount(targetUserId, phone);
    if (!deletedAuth) {
      functions.logger.warn("deleteUserAccount auth user already absent", {
        targetUserId,
        phone,
      });
      deletedAuth = true;
    }
  } catch (error) {
    functions.logger.error("deleteUserAccount auth delete failed", {
      targetUserId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      `Could not delete login credentials: ${error.message || error.code || "unknown error"}`,
    );
  }

  try {
    if (ridesRuntime.cancelActiveRidesForUser) {
      await ridesRuntime.cancelActiveRidesForUser(targetUserId, {
        adminUid: context.auth.uid,
        reason: "account_deleted_admin",
      });
    }
    const db = admin.firestore();
    await db.collection("drivers").doc(targetUserId).delete().catch((error) => {
      if (error.code !== 5 && error.code !== "not-found") throw error;
    });
    await db.collection("users").doc(targetUserId).delete().catch((error) => {
      if (error.code !== 5 && error.code !== "not-found") throw error;
    });
    deletedFirestore = true;
  } catch (error) {
    functions.logger.error("deleteUserAccount profile delete failed", {
      targetUserId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      `Could not delete profile data: ${error.message || error.code || "unknown error"}`,
    );
  }

  try {
    await markReleasedPhone(phone, targetUserId);
  } catch (error) {
    functions.logger.warn("deleteUserAccount released phone mark skipped", {
      targetUserId,
      message: error.message,
    });
  }

  try {
    await deleteAccountStorageFiles(targetUserId);
  } catch (error) {
    functions.logger.warn("deleteUserAccount storage cleanup skipped", {
      targetUserId,
      message: error.message,
    });
  }

  try {
    await deleteUserFirestoreData(targetUserId, role);
  } catch (error) {
    functions.logger.warn("deleteUserAccount leftover cleanup skipped", {
      targetUserId,
      message: error.message,
    });
  }

  functions.logger.info("deleteUserAccount completed", {
    targetUserId,
    role,
    deletedAuth,
    deletedFirestore,
    deletedBy: context.auth.uid,
  });

  return { ok: true, deletedAuth, deletedFirestore };
});

exports.deleteMyAccount = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const targetUserId = context.auth.uid;
  const userDoc = await admin.firestore().collection("users").doc(targetUserId).get();
  const driverDoc = await admin.firestore().collection("drivers").doc(targetUserId).get();

  if (!userDoc.exists && !driverDoc.exists) {
    throw new functions.https.HttpsError("not-found", "Account not found.");
  }

  let role = userDoc.exists && userDoc.data()
    ? String(userDoc.data().role || "")
    : "";
  let phone = userDoc.exists && userDoc.data()
    ? normalizePhone(String(userDoc.data().phone || ""))
    : "";

  if (driverDoc.exists && driverDoc.data()) {
    if (!role) {
      role = "driver";
    }
    if (!phone || phone === "+964") {
      phone = normalizePhone(String(driverDoc.data().phone || ""));
    }
  }

  if (role === "manager" || role === "assistant") {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Manager and assistant accounts cannot be deleted from the mobile app.",
    );
  }

  if (role !== "customer" && role !== "driver") {
    throw new functions.https.HttpsError("failed-precondition", "Unsupported account type.");
  }

  let deletedAuth = false;
  let deletedFirestore = false;

  try {
    await deleteAccountStorageFiles(targetUserId);
  } catch (error) {
    functions.logger.warn("deleteMyAccount storage cleanup skipped", {
      targetUserId,
      message: error.message,
    });
  }

  try {
    if (ridesRuntime.cancelActiveRidesForUser) {
      await ridesRuntime.cancelActiveRidesForUser(targetUserId, {
        adminUid: targetUserId,
        reason: "account_deleted_self",
      });
    }
    await deleteUserFirestoreData(targetUserId, role);
    deletedFirestore = true;
  } catch (error) {
    functions.logger.error("deleteMyAccount firestore delete failed", {
      targetUserId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      `Could not delete profile data: ${error.message || error.code || "unknown error"}`,
    );
  }

  try {
    deletedAuth = await deleteAuthCredentialsForAccount(targetUserId, phone);
    if (!deletedAuth) {
      deletedAuth = true;
    }
  } catch (error) {
    functions.logger.error("deleteMyAccount auth delete failed", {
      targetUserId,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      `Could not delete login credentials: ${error.message || error.code || "unknown error"}`,
    );
  }

  try {
    await markReleasedPhone(phone, targetUserId);
  } catch (error) {
    functions.logger.warn("deleteMyAccount released phone mark skipped", {
      targetUserId,
      message: error.message,
    });
  }

  functions.logger.info("deleteMyAccount completed", {
    targetUserId,
    role,
    deletedAuth,
    deletedFirestore,
  });

  return { ok: true, deletedAuth, deletedFirestore };
});

exports.cleanupReleasedPhoneAuth = authAdminCallable(async (data) => {
  const payload = parseCallableData(data);
  const phone = normalizePhone(String(payload.phone || "").trim());
  if (!phone || phone === "+964") {
    throw new functions.https.HttpsError("invalid-argument", "Phone number required.");
  }

  const phoneKey = phoneKeyFromPhone(phone);
  let released = false;
  try {
    const releasedDoc = await admin.firestore().collection("released_phones").doc(phoneKey).get();
    released = releasedDoc.exists;
  } catch (error) {
    functions.logger.error("cleanupReleasedPhoneAuth released_phones lookup failed", {
      phoneKey,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Phone is not available for registration.",
    );
  }

  if (!released) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Phone is not available for registration.",
    );
  }

  try {
    await deleteAuthCredentialsForAccount("", phone);
  } catch (error) {
    functions.logger.error("cleanupReleasedPhoneAuth auth delete failed", {
      phoneKey,
      code: error.code,
      message: error.message,
    });
    throw new functions.https.HttpsError(
      "internal",
      "Could not prepare phone for registration. Try again.",
    );
  }

  await clearReleasedPhone(phone);
  return { ok: true };
});

const SUPPORT_AUTO_REPLY_AR =
  "شكراً لتواصلك معنا. سنرد على رسالتك خلال 24 ساعة.";

const ACTIVE_RIDE_STATUSES = [
  "searching",
  "matched",
  "accepted",
  "inProgress",
  "awaitingCashPayment",
];

exports.onSupportMessageCreated = functions.firestore
  .document("support_messages/{messageId}")
  .onCreate(async (snap) => {
    const data = snap.data() || {};
    if (data.isFromManager || data.isAutoReply) {
      return null;
    }

    const userId = String(data.userId || "").trim();
    if (!userId) {
      return null;
    }

    await admin.firestore().collection("support_messages").add({
      userId,
      userRole: "manager",
      userName: "Support",
      phone: "",
      message: SUPPORT_AUTO_REPLY_AR,
      isFromManager: true,
      isAutoReply: true,
      status: "open",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return null;
  });

exports.expireStaleActiveRides = functions.pubsub
  .schedule("every 60 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const cutoff = admin.firestore.Timestamp.fromDate(
      new Date(Date.now() - 24 * 60 * 60 * 1000),
    );
    let expiredCount = 0;

    for (const status of ACTIVE_RIDE_STATUSES) {
      const snapshot = await db
        .collection("rides")
        .where("status", "==", status)
        .where("createdAt", "<", cutoff)
        .get();

      for (const doc of snapshot.docs) {
        const ride = doc.data() || {};
        if (ride.referralVersion === REFERRAL_VERSION) {
          const didExpire = await db.runTransaction(async (tx) => {
            const fresh = await tx.get(doc.ref);
            if (!fresh.exists || fresh.get("status") !== status ||
                fresh.get("createdAt")?.toMillis() >= cutoff.toMillis() ||
                fresh.get("earningsApplied") === true) return false;
            const release = await referralsRuntime.readTransition(tx, doc.id, "released");
            release?.write();
            tx.update(doc.ref, {
              status: "cancelled",
              cancelReason: "expired_after_24h",
              cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
              ...(release ? { referralSettlement: "released" } : {}),
            });
            const driverId = fresh.get("driverId");
            if (driverId) {
              tx.set(db.collection("drivers").doc(driverId), {
                hasActiveRide: false, operationalStatus: "available",
              }, { merge: true });
            }
            return true;
          });
          if (didExpire) expiredCount++;
          continue;
        }
        const driverId = String(ride.driverId || "").trim();
        const batch = db.batch();
        batch.update(doc.ref, {
          status: "cancelled",
          cancelReason: "expired_after_24h",
          cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        if (driverId) {
          batch.update(db.collection("drivers").doc(driverId), {
            hasActiveRide: false,
            operationalStatus: "available",
          });
        }
        await batch.commit();
        expiredCount += 1;
      }
    }

    if (expiredCount > 0) {
      functions.logger.info("expireStaleActiveRides completed", { expiredCount });
    }
    return null;
  });

/**
 * Once-per-day low wallet alerts for drivers still at/below the configured threshold.
 * Runs hourly; evaluateLowBalanceAlert dedupes by UTC calendar day.
 */
exports.notifyDriversLowWalletBalance = functions.pubsub
  .schedule("every 60 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const config = await getWalletConfig();
    const threshold = config.lowBalanceWarningIqd;
    let scanned = 0;
    let notified = 0;
    let skipped = 0;

    for (const status of ["low", "blocked"]) {
      const snap = await db
        .collection("drivers")
        .where("walletStatus", "==", status)
        .limit(400)
        .get();
      for (const doc of snap.docs) {
        scanned += 1;
        const data = doc.data() || {};
        if (data.isRemoved === true) {
          skipped += 1;
          continue;
        }
        const balance = Math.trunc(Number(data.walletBalanceIqd) || 0);
        const decision = evaluateLowBalanceAlert({
          nextBalanceIqd: balance,
          thresholdIqd: threshold,
          lastNotifiedDay: data.walletLowBalanceNotifiedOn || null,
        });
        if (decision.clearAlert) {
          await doc.ref.set(
            {
              walletLowBalanceAlertActive: false,
              walletLowBalanceAlertAt: admin.firestore.FieldValue.delete(),
              walletLowBalanceNotifiedOn: admin.firestore.FieldValue.delete(),
              walletStatus: deriveWalletStatus(
                balance,
                config.minBalanceIqd,
                threshold,
              ),
            },
            { merge: true },
          );
          skipped += 1;
          continue;
        }
        if (!decision.shouldNotify) {
          skipped += 1;
          continue;
        }
        try {
          await notifyWalletLowBalance({
            driverId: doc.id,
            driverName: String(data.name || ""),
            balanceIqd: balance,
            thresholdIqd: threshold,
          });
          await doc.ref.set(
            {
              walletLowBalanceAlertActive: true,
              walletLowBalanceAlertAt:
                admin.firestore.FieldValue.serverTimestamp(),
              walletLowBalanceNotifiedOn: decision.notifiedDay,
            },
            { merge: true },
          );
          notified += 1;
        } catch (error) {
          functions.logger.warn("scheduled low-balance notify failed", {
            driverId: doc.id,
            message: error.message,
          });
          skipped += 1;
        }
      }
    }

    functions.logger.info("notifyDriversLowWalletBalance completed", {
      threshold,
      scanned,
      notified,
      skipped,
    });
    return null;
  });

/**
 * Cancels searching/matched ride requests with no acceptance after 4 minutes.
 * Uses status "cancelled" so existing Android/iOS builds leave the active ride UI.
 * Does not increment cancellation counters (no customer/driver penalty).
 */
exports.expireUnacceptedRideRequests = functions.pubsub
  .schedule("every 1 minutes")
  .onRun(async () => {
    const db = admin.firestore();
    const nowMs = Date.now();
    const cutoff = admin.firestore.Timestamp.fromDate(
      new Date(nowMs - UNACCEPTED_RIDE_MAX_AGE_MS),
    );
    let expiredCount = 0;
    let skippedCount = 0;

    for (const status of ["searching", "matched"]) {
      const snapshot = await db
        .collection("rides")
        .where("status", "==", status)
        .where("createdAt", "<", cutoff)
        .limit(100)
        .get();

      for (const doc of snapshot.docs) {
        const before = doc.data() || {};
        if (!shouldExpireUnacceptedRide(before, nowMs)) {
          skippedCount += 1;
          continue;
        }

        const didExpire = await db.runTransaction(async (tx) => {
          const freshSnap = await tx.get(doc.ref);
          if (!freshSnap.exists) return false;
          const ride = freshSnap.data() || {};
          if (!shouldExpireUnacceptedRide(ride, Date.now())) return false;

          const release = ride.referralVersion === REFERRAL_VERSION
            ? await referralsRuntime.readTransition(tx, doc.id, "released") : null;
          const campaignRelease = await createCampaignOps({ admin, functions }).planRelease(tx, ride, doc.id);
          release?.write();
          campaignRelease?.write();
          tx.update(doc.ref, {
            ...expireRideUpdateFields(admin.firestore.FieldValue),
            ...(release ? { referralSettlement: "released" } : {}),
          });

          const driverId = String(ride.driverId || "").trim();
          if (driverId) {
            tx.set(
              db.collection("drivers").doc(driverId),
              {
                hasActiveRide: false,
                operationalStatus: "available",
              },
              { merge: true },
            );
          }
          return true;
        });

        if (didExpire) expiredCount += 1;
        else skippedCount += 1;
      }
    }

    if (expiredCount > 0 || skippedCount > 0) {
      functions.logger.info("expireUnacceptedRideRequests completed", {
        expiredCount,
        skippedCount,
        maxAgeMs: UNACCEPTED_RIDE_MAX_AGE_MS,
      });
    }
    try {
      const escalation = await ridesRuntime.runFareEscalationPass(nowMs);
      if (escalation.increased > 0) {
        functions.logger.info("fare escalation pass", escalation);
      }
    } catch (error) {
      functions.logger.warn("fare escalation pass failed", {
        message: error && error.message ? error.message : String(error),
      });
    }
    return null;
  });

// --- Driver wallet (internal prepaid balance + SuperQi manual recharge) ---

function deriveWalletStatus(balanceIqd, minBalanceIqd, lowBalanceWarningIqd) {
  if (balanceIqd < minBalanceIqd) return "blocked";
  if (balanceIqd <= lowBalanceWarningIqd) return "low";
  return "active";
}

async function getWalletConfig(tx) {
  const ref = admin.firestore().collection("config").doc("wallet");
  const doc = tx ? await tx.get(ref) : await ref.get();
  const data = doc.data() || {};
  return {
    minBalanceIqd: Math.max(1, Number(data.minBalanceIqd) || 1),
    lowBalanceWarningIqd: Number(data.lowBalanceWarningIqd) || 2000,
    minWithdrawalIqd: Math.max(1000, Number(data.minWithdrawalIqd) || 5000),
    maxWithdrawalIqd: Math.max(0, Number(data.maxWithdrawalIqd) || 0),
    withdrawalsEnabled: data.withdrawalsEnabled !== false,
    welcomeCreditEnabled: data.welcomeCreditEnabled !== false,
    registrationBonusIqd: Math.max(
      0,
      Math.trunc(
        data.registrationBonusIqd == null ? 5000 : Number(data.registrationBonusIqd) || 0,
      ),
    ),
    companySuperQiNumber: String(data.companySuperQiNumber || ""),
    companySuperQiName: String(data.companySuperQiName || "Hello Tuk-Tuk"),
    managerWhatsappNumber: String(data.managerWhatsappNumber || ""),
    rechargeInstructionsEn: String(
      data.rechargeInstructionsEn ||
        "Transfer the amount to the company SuperQi number, then submit your receipt for verification.",
    ),
    rechargeInstructionsAr: String(
      data.rechargeInstructionsAr ||
        "حوّل المبلغ إلى رقم سوبر كي الخاص بالشركة، ثم أرسل إيصال الدفع للمراجعة.",
    ),
    enabledMethods: Array.isArray(data.enabledMethods)
      ? data.enabledMethods.map(String)
      : ["superQi", "cash", "bankTransfer"],
    paymentMethods: readPaymentMethods(data),
  };
}

function readPaymentMethod(data, id) {
  const raw =
    data && data.paymentMethods && typeof data.paymentMethods === "object"
      ? data.paymentMethods[id]
      : null;
  const stored = raw && typeof raw === "object" ? raw : {};
  const configured = Object.keys(stored).length > 0;
  const legacyNumber =
    id === "superQi" ? String((data && data.companySuperQiNumber) || "") : "";
  const legacyName =
    id === "superQi"
      ? String((data && data.companySuperQiName) || "Hello Tuk-Tuk")
      : "";
  return {
    depositEnabled:
      stored.depositEnabled != null ? stored.depositEnabled === true : id === "superQi",
    withdrawalEnabled:
      stored.withdrawalEnabled != null
        ? stored.withdrawalEnabled === true
        : id === "superQi" && !configured,
    accountNumber: String(stored.accountNumber || legacyNumber).trim(),
    accountName: String(stored.accountName || legacyName).trim(),
    instructionsAr: String(stored.instructionsAr || "").trim(),
    instructionsEn: String(stored.instructionsEn || "").trim(),
    minAmountIqd: Math.max(1000, Math.trunc(Number(stored.minAmountIqd) || 1000)),
    maxAmountIqd: Math.max(0, Math.trunc(Number(stored.maxAmountIqd) || 0)),
  };
}

function readPaymentMethods(data) {
  return {
    superQi: readPaymentMethod(data, "superQi"),
    zainCash: readPaymentMethod(data, "zainCash"),
  };
}

function sanitizePaymentMethods(input) {
  const raw = input && typeof input === "object" ? input : {};
  function one(id) {
    const stored = raw[id] && typeof raw[id] === "object" ? raw[id] : {};
    return {
      depositEnabled: stored.depositEnabled === true,
      withdrawalEnabled: stored.withdrawalEnabled === true,
      accountNumber: String(stored.accountNumber || "").trim(),
      accountName: String(stored.accountName || "").trim(),
      instructionsAr: String(stored.instructionsAr || "").trim(),
      instructionsEn: String(stored.instructionsEn || "").trim(),
      minAmountIqd: Math.max(1000, Math.trunc(Number(stored.minAmountIqd) || 1000)),
      maxAmountIqd: Math.max(0, Math.trunc(Number(stored.maxAmountIqd) || 0)),
    };
  }
  return { superQi: one("superQi"), zainCash: one("zainCash") };
}

function normalizePaymentReference(value) {
  return String(value || "").trim().toUpperCase().replace(/\s+/g, "");
}

function withdrawableIqd(balance, locked, reserved) {
  return Math.max(
    0,
    Math.trunc(Number(balance) || 0) -
      Math.max(0, Math.trunc(Number(locked) || 0)) -
      Math.max(0, Math.trunc(Number(reserved) || 0)),
  );
}

async function notifyFinanceAdmins(title, body, payload) {
  const db = admin.firestore();
  for (const role of ["manager", "assistant"]) {
    const snap = await db.collection("users").where("role", "==", role).limit(20).get();
    for (const doc of snap.docs) {
      await sendToToken(doc.data()?.fcmToken, title, body, payload, "default");
    }
  }
}

async function releaseReservedWithdrawal(requestRef) {
  const db = admin.firestore();
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(requestRef);
    if (!snap.exists) return;
    const req = snap.data() || {};
    if (req.reserveReleased === true) return;
    const amount = Math.trunc(Number(req.amountIqd) || 0);
    const driverId = String(req.driverId || "");
    if (driverId && amount > 0) {
      const driverRef = db.collection("drivers").doc(driverId);
      const driverSnap = await tx.get(driverRef);
      if (driverSnap.exists) {
        const current = Math.max(
          0,
          Math.trunc(Number(driverSnap.data()?.walletWithdrawalReservedIqd) || 0),
        );
        tx.set(
          driverRef,
          {
            walletWithdrawalReservedIqd: Math.max(0, current - amount),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true },
        );
      }
    }
    tx.set(requestRef, { reserveReleased: true }, { merge: true });
  });
}

async function getLoyaltyConfig() {
  const doc = await admin.firestore().collection("config").doc("loyalty").get();
  const data = doc.data() || {};
  return {
    enabled: data.enabled === true,
    ridesRequired: Math.max(1, Math.trunc(Number(data.ridesRequired) || 10)),
    repeats: data.repeats !== false,
  };
}

function luhnCheck(cardNumber) {
  let sum = 0;
  let alternate = false;
  for (let i = cardNumber.length - 1; i >= 0; i -= 1) {
    let n = Number(cardNumber[i]);
    if (!Number.isFinite(n)) return false;
    if (alternate) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
    alternate = !alternate;
  }
  return sum % 10 === 0;
}

function isValidMastercard(cardNumber) {
  const digits = String(cardNumber || "").replace(/\D/g, "");
  if (digits.length !== 16) return false;
  const prefix2 = Number(digits.slice(0, 2));
  const prefix4 = Number(digits.slice(0, 4));
  const isMc =
    (prefix2 >= 51 && prefix2 <= 55) || (prefix4 >= 2221 && prefix4 <= 2720);
  return isMc && luhnCheck(digits);
}

async function driverServiceArea(driver) {
  const districtId = String(driver.assignedDistrictId || "").trim();
  const subDistrictId = String(driver.assignedSubDistrictId || "").trim();
  let provinceId = String(driver.assignedProvinceId || "").trim();
  if (!provinceId && subDistrictId) {
    const sub = await admin
      .firestore()
      .collection("serviceSubDistricts")
      .doc(subDistrictId)
      .get();
    provinceId = String(sub.data()?.provinceId || "").trim();
  }
  if (!provinceId && districtId) {
    const district = await admin
      .firestore()
      .collection("serviceDistricts")
      .doc(districtId)
      .get();
    provinceId = String(district.data()?.provinceId || "").trim();
  }
  return { provinceId, districtId, subDistrictId };
}

function makeWithdrawalReferenceId() {
  const d = new Date();
  const y = d.getUTCFullYear();
  const m = String(d.getUTCMonth() + 1).padStart(2, "0");
  const day = String(d.getUTCDate()).padStart(2, "0");
  const rand = Math.random().toString(36).slice(2, 6).toUpperCase();
  return `WD-${y}${m}${day}-${rand}`;
}

async function notifyWalletLowBalance({
  driverId,
  driverName,
  balanceIqd,
  thresholdIqd,
}) {
  const db = admin.firestore();
  const [driverUser, driverDoc] = await Promise.all([
    db.collection("users").doc(driverId).get(),
    db.collection("drivers").doc(driverId).get(),
  ]);
  const userData = driverUser.data() || {};
  const driverData = driverDoc.data() || {};
  const token = userData.fcmToken || driverData.fcmToken || null;
  const locale = normalizeAppLocale(
    userData.appLocale || driverData.appLocale || "ar",
  );
  const driverCopy = walletLowBalanceCopy({
    locale,
    balanceIqd,
    thresholdIqd,
    forAdmin: false,
  });
  await sendToToken(
    token,
    driverCopy.title,
    driverCopy.body,
    {
      type: "wallet_low_balance",
      driverId,
      balanceIqd: String(balanceIqd),
      thresholdIqd: String(thresholdIqd),
    },
    "default",
  );

  // Daily driver alerts only — avoid spamming finance admins every day.
  void driverName;
}

async function notifyWalletRideSuspended({ driverId, balanceIqd }) {
  const db = admin.firestore();
  const [driverUser, driverDoc] = await Promise.all([
    db.collection("users").doc(driverId).get(),
    db.collection("drivers").doc(driverId).get(),
  ]);
  const userData = driverUser.data() || {};
  const driverData = driverDoc.data() || {};
  const token = userData.fcmToken || driverData.fcmToken || null;
  const locale = normalizeAppLocale(
    userData.appLocale || driverData.appLocale || "ar",
  );
  const copy = walletRideSuspendCopy(locale);
  await sendToToken(
    token,
    copy.title,
    copy.body,
    {
      type: "wallet_ride_requests_suspended",
      driverId,
      balanceIqd: String(Math.trunc(Number(balanceIqd) || 0)),
    },
    "default",
  );
}

async function applyWalletDelta({
  driverId,
  amountIqd,
  type,
  createdBy,
  note = "",
  description = "",
  rideId = "",
  rechargeRequestId = "",
  withdrawalRequestId = "",
  rewardCampaignId = "",
  rewardGrantId = "",
  referenceId = "",
  status = "posted",
  idempotencyKey = "",
  lockPromotional = false,
  preservePromotional = false,
  campaignCompensation = null,
  receiptStoragePath = "",
  paymentMethod = "",
  completedByName = "",
  source = "",
}) {
  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(driverId);
  const idemId = String(idempotencyKey || "").replace(/[^A-Za-z0-9_-]/g, "_");
  const ledgerRef = idemId
    ? db.collection("walletLedger").doc(`idem_${idemId}`)
    : db.collection("walletLedger").doc();
  const config = await getWalletConfig();
  const resolvedReferenceId =
    referenceId ||
    withdrawalRequestId ||
    rechargeRequestId ||
    rideId ||
    rewardGrantId ||
    ledgerRef.id;

  const result = await db.runTransaction(async (tx) => {
    if (idemId) {
      const existing = await tx.get(ledgerRef);
      if (existing.exists) {
        const prev = existing.data() || {};
        if (receiptStoragePath && !prev.receiptStoragePath) {
          tx.update(ledgerRef, {
            receiptStoragePath,
            paymentMethod: paymentMethod || prev.paymentMethod || null,
            completedByName: completedByName || prev.completedByName || null,
          });
        }
        return {
          balanceBeforeIqd: prev.balanceBeforeIqd,
          balanceAfterIqd: prev.balanceAfterIqd,
          walletStatus: null,
          ledgerEntryId: ledgerRef.id,
          referenceId: prev.referenceId,
          duplicate: true,
          shouldNotifyLowBalance: false,
          shouldNotifyRideSuspend: false,
          driverName: "",
        };
      }
    }
    const driverSnap = await tx.get(driverRef);
    if (!driverSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Driver not found.");
    }
    const driverData = driverSnap.data() || {};
    const current = Number(driverData.walletBalanceIqd) || 0;
    const next = current + amountIqd;
    if (next < 0) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Insufficient wallet balance.",
      );
    }
    let welcomeLocked = Math.max(0, Math.trunc(Number(driverData.walletWelcomeLockedIqd) || 0));
    if (amountIqd < 0 && !preservePromotional) {
      const debit = -amountIqd;
      welcomeLocked = Math.max(0, welcomeLocked - debit);
    } else if (lockPromotional) {
      welcomeLocked += amountIqd;
    }
    if (preservePromotional && next < welcomeLocked) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Promotional balance cannot be withdrawn.",
      );
    }
    const previousWalletStatus = String(driverData.walletStatus || "active");
    const walletStatus = deriveWalletStatus(
      next,
      config.minBalanceIqd,
      config.lowBalanceWarningIqd,
    );
    const alertDecision = evaluateLowBalanceAlert({
      nextBalanceIqd: next,
      thresholdIqd: config.lowBalanceWarningIqd,
      lastNotifiedDay:
        driverData.walletLowBalanceNotifiedOn ||
        (driverData.walletLowBalanceAlertActive === true
          ? utcDayKey()
          : null),
    });
    const suspendDecision = evaluateRideSuspendTransition({
      previousBalanceIqd: current,
      nextBalanceIqd: next,
      minBalanceIqd: config.minBalanceIqd,
      previousWalletStatus,
      nextWalletStatus: walletStatus,
      suspendNotified: driverData.walletRideSuspendNotified === true,
    });
    const driverPatch = {
      walletBalanceIqd: next,
      walletStatus,
      walletUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    if (alertDecision.clearAlert) {
      driverPatch.walletLowBalanceAlertActive = false;
      driverPatch.walletLowBalanceAlertAt = admin.firestore.FieldValue.delete();
      driverPatch.walletLowBalanceNotifiedOn =
        admin.firestore.FieldValue.delete();
    } else if (alertDecision.shouldNotify) {
      driverPatch.walletLowBalanceAlertActive = true;
      driverPatch.walletLowBalanceAlertAt =
        admin.firestore.FieldValue.serverTimestamp();
      driverPatch.walletLowBalanceNotifiedOn = alertDecision.notifiedDay;
    }
    if (suspendDecision.clearSuspendLatch) {
      driverPatch.walletRideSuspendNotified = false;
      driverPatch.walletRideSuspendNotifiedAt =
        admin.firestore.FieldValue.delete();
    } else if (suspendDecision.shouldNotifySuspend) {
      driverPatch.walletRideSuspendNotified = true;
      driverPatch.walletRideSuspendNotifiedAt =
        admin.firestore.FieldValue.serverTimestamp();
    }
    const previousLocked = Math.max(0, Math.trunc(Number(driverData.walletWelcomeLockedIqd) || 0));
    if (welcomeLocked !== previousLocked || lockPromotional) {
      driverPatch.walletWelcomeLockedIqd = welcomeLocked;
    }
    tx.update(driverRef, driverPatch);
    tx.set(ledgerRef, {
      driverId,
      type,
      amountIqd,
      balanceBeforeIqd: current,
      balanceAfterIqd: next,
      status: status || "posted",
      description: description || note || "",
      referenceId: resolvedReferenceId,
      rideId: rideId || null,
      rechargeRequestId: rechargeRequestId || null,
      withdrawalRequestId: withdrawalRequestId || null,
      rewardCampaignId: rewardCampaignId || null,
      rewardGrantId: rewardGrantId || null,
      createdBy: createdBy || "system",
      note: note || "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      ...(source ? { source: String(source) } : {}),
      ...(campaignCompensation ? { campaignCompensation } : {}),
      ...(receiptStoragePath ? { receiptStoragePath } : {}),
      ...(paymentMethod ? { paymentMethod } : {}),
      ...(completedByName ? { completedByName } : {}),
    });
    return {
      balanceBeforeIqd: current,
      balanceAfterIqd: next,
      walletStatus,
      ledgerEntryId: ledgerRef.id,
      referenceId: resolvedReferenceId,
      duplicate: false,
      shouldNotifyLowBalance: alertDecision.shouldNotify,
      shouldNotifyRideSuspend: suspendDecision.shouldNotifySuspend,
      driverName: String(driverData.name || ""),
    };
  });

  if (result.shouldNotifyRideSuspend) {
    try {
      await notifyWalletRideSuspended({
        driverId,
        balanceIqd: result.balanceAfterIqd,
      });
    } catch (error) {
      functions.logger.warn("wallet ride-suspend notify failed", {
        driverId,
        message: error.message,
      });
    }
  }

  if (result.shouldNotifyLowBalance) {
    try {
      await notifyWalletLowBalance({
        driverId,
        driverName: result.driverName,
        balanceIqd: result.balanceAfterIqd,
        thresholdIqd: config.lowBalanceWarningIqd,
      });
    } catch (error) {
      functions.logger.warn("wallet low-balance notify failed", {
        driverId,
        message: error.message,
      });
    }
  }

  return {
    balanceBeforeIqd: result.balanceBeforeIqd,
    balanceAfterIqd: result.balanceAfterIqd,
    walletStatus: result.walletStatus,
    ledgerEntryId: result.ledgerEntryId,
    referenceId: result.referenceId,
    duplicate: result.duplicate === true,
  };
}

exports.setDriverWorkArea = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const { planWorkAreaChange } = require("./driver_work_area");
  const driverId = context.auth.uid;
  const subDistrictId = String(data.subDistrictId || "").trim();
  const lat = Number(data.latitude);
  const lng = Number(data.longitude);
  const driverRef = admin.firestore().collection("drivers").doc(driverId);
  const subRef = admin.firestore().collection("serviceSubDistricts").doc(subDistrictId);
  const [driverSnap, subSnap] = await Promise.all([
    driverRef.get(),
    subRef.get(),
  ]);
  if (!driverSnap.exists) {
    throw new functions.https.HttpsError("failed-precondition", "driver_missing");
  }
  const driver = driverSnap.data() || {};
  if (String(driver.approvalStatus || "") !== "approved" || driver.isBlocked === true) {
    throw new functions.https.HttpsError("permission-denied", "not_approved");
  }
  const plan = planWorkAreaChange({
    driver,
    sub: subSnap.exists ? subSnap.data() : null,
    lat,
    lng,
    hasActiveRide: driver.hasActiveRide === true,
  });
  if (!plan.ok) {
    throw new functions.https.HttpsError("failed-precondition", plan.code);
  }
  const sub = subSnap.data() || {};
  const update = {
    assignedDistrictId: String(sub.districtId || driver.assignedDistrictId || ""),
    assignedSubDistrictId: subDistrictId,
    workAreaUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (!plan.keepRegistered) {
    update.registeredDistrictId = plan.registeredDistrictId;
    update.registeredSubDistrictId = plan.registeredSubDistrictId;
  }
  await driverRef.set(update, { merge: true });
  return { ok: true, assignedSubDistrictId: subDistrictId };
});

exports.saveCommissionConfig = functions.https.onCall(async (data, context) => {
  const adminDoc = await assertAdminPermissionAny(context, [
    "earnings",
    "pricing",
  ]);
  let platformPercent;
  try {
    platformPercent = normalizePlatformPercent(data.platformPercent);
  } catch (error) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      error.message || "platformPercent must be between 0 and 100.",
    );
  }
  const existing = await admin
    .firestore()
    .collection("config")
    .doc("commission")
    .get();
  const previousPercent = resolveStoredPlatformPercent(existing.data() || {});
  if (previousPercent === platformPercent) {
    return { ok: true, platformPercent, unchanged: true };
  }

  const adminData = adminDoc.data() || {};
  const adminName = String(
    adminData.name || adminData.displayName || context.auth.uid,
  ).trim();
  const db = admin.firestore();
  const historyRef = db.collection("commissionRateHistory").doc();
  const batch = db.batch();
  batch.set(
    db.collection("config").doc("commission"),
    {
      platformPercent,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
      effectiveAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
  batch.set(historyRef, {
    previousPercent,
    newPercent: platformPercent,
    effectiveAt: admin.firestore.FieldValue.serverTimestamp(),
    adminId: context.auth.uid,
    adminName,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "commission.config_updated",
    entityType: "config",
    entityId: "commission",
    details: {
      platformPercent,
      previousPercent,
      historyId: historyRef.id,
      adminName,
    },
  });
  return {
    ok: true,
    platformPercent,
    previousPercent,
    historyId: historyRef.id,
  };
});

exports.saveWalletConfig = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const minBalanceIqd = Math.max(1, Math.trunc(Number(data.minBalanceIqd) || 1));
  const lowBalanceWarningIqd = Math.max(
    0,
    Math.trunc(Number(data.lowBalanceWarningIqd) || 2000),
  );
  const enabledMethods = Array.isArray(data.enabledMethods)
    ? data.enabledMethods.map(String)
    : ["superQi", "cash", "bankTransfer"];

  const minWithdrawalIqd = Math.max(
    1000,
    Math.trunc(Number(data.minWithdrawalIqd) || 5000),
  );
  const maxWithdrawalIqd = Math.max(
    0,
    Math.trunc(Number(data.maxWithdrawalIqd) || 0),
  );
  const withdrawalsEnabled = data.withdrawalsEnabled !== false;
  const registrationBonusIqd = Math.max(
    0,
    Math.trunc(Number(data.registrationBonusIqd) || 0),
  );

  await admin.firestore().collection("config").doc("wallet").set(
    {
      minBalanceIqd,
      lowBalanceWarningIqd,
      minWithdrawalIqd,
      maxWithdrawalIqd,
      withdrawalsEnabled,
      welcomeCreditEnabled: data.welcomeCreditEnabled !== false,
      registrationBonusIqd,
      companySuperQiNumber: String(data.companySuperQiNumber || "").trim(),
      companySuperQiName:
        String(data.companySuperQiName || "Hello Tuk-Tuk").trim() ||
        "Hello Tuk-Tuk",
      managerWhatsappNumber: String(data.managerWhatsappNumber || "").trim(),
      rechargeInstructionsEn: String(data.rechargeInstructionsEn || "").trim(),
      rechargeInstructionsAr: String(data.rechargeInstructionsAr || "").trim(),
      enabledMethods,
      ...(data.paymentMethods && typeof data.paymentMethods === "object"
        ? {
            paymentMethods: sanitizePaymentMethods(data.paymentMethods),
            companySuperQiNumber:
              String(
                data.paymentMethods.superQi &&
                  data.paymentMethods.superQi.accountNumber,
              ).trim() || String(data.companySuperQiNumber || "").trim(),
            companySuperQiName:
              String(
                data.paymentMethods.superQi &&
                  data.paymentMethods.superQi.accountName,
              ).trim() ||
              String(data.companySuperQiName || "Hello Tuk-Tuk").trim() ||
              "Hello Tuk-Tuk",
          }
        : {}),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
    },
    { merge: true },
  );
  return { ok: true };
});

exports.saveLoyaltyConfig = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["promoCodes", "wallet", "earnings"]);
  const payload = parseCallableData(data);
  const enabled = payload.enabled === true;
  const ridesRequired = Math.max(
    1,
    Math.trunc(Number(payload.ridesRequired) || 10),
  );
  const repeats = payload.repeats !== false;
  const compensationIqd = Math.max(
    0,
    Math.trunc(Number(payload.compensationIqd) || 0),
  );

  await admin.firestore().collection("config").doc("loyalty").set(
    {
      enabled,
      ridesRequired,
      repeats,
      compensationIqd,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: context.auth.uid,
    },
    { merge: true },
  );
  return { ok: true, enabled, ridesRequired, repeats, compensationIqd };
});

/** One-time / ops: create wallet fields on drivers that never received them. */
exports.ensureDriverWallets = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings", "allDrivers"]);
  const db = admin.firestore();
  const config = await getWalletConfig();
  const snap = await db.collection("drivers").get();
  let updated = 0;
  let batch = db.batch();
  let batchCount = 0;

  for (const doc of snap.docs) {
    const d = doc.data() || {};
    if (d.walletBalanceIqd != null && d.walletStatus) continue;
    const balance = Number(d.walletBalanceIqd) || 0;
    const walletStatus =
      d.walletStatus ||
      deriveWalletStatus(balance, config.minBalanceIqd, config.lowBalanceWarningIqd);
    batch.set(
      doc.ref,
      {
        walletBalanceIqd: d.walletBalanceIqd == null ? 0 : balance,
        walletStatus,
        walletUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    updated += 1;
    batchCount += 1;
    if (batchCount >= 400) {
      await batch.commit();
      batch = db.batch();
      batchCount = 0;
    }
  }
  if (batchCount > 0) {
    await batch.commit();
  }
  functions.logger.info("ensureDriverWallets", {
    updated,
    total: snap.size,
    by: context.auth.uid,
  });
  return { ok: true, updated, total: snap.size };
});

exports.submitWalletRechargeRequest = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const amountIqd = Math.trunc(Number(data.amountIqd));
  const method = String(data.method || "superQi").trim();
  const screenshotUrl = String(data.screenshotUrl || "").trim();
  const referenceNumber = String(data.referenceNumber || "").trim();
  const notes = String(data.notes || "").trim();
  const allowed = new Set(["superQi", "zainCash"]);
  const config = await getWalletConfig();
  const methodConfig = config.paymentMethods[method];

  if (!allowed.has(method) || !methodConfig || methodConfig.depositEnabled !== true) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid payment method.");
  }
  if (!Number.isFinite(amountIqd) || amountIqd < methodConfig.minAmountIqd) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `Minimum recharge is ${methodConfig.minAmountIqd} IQD.`,
    );
  }
  if (methodConfig.maxAmountIqd > 0 && amountIqd > methodConfig.maxAmountIqd) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `Maximum recharge is ${methodConfig.maxAmountIqd} IQD.`,
    );
  }
  if (!screenshotUrl) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Payment screenshot is required.",
    );
  }
  const normalizedReference = normalizePaymentReference(referenceNumber);
  if (normalizedReference.length < 4) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Payment reference is required.",
    );
  }

  const driverId = context.auth.uid;
  const driverDoc = await admin.firestore().collection("drivers").doc(driverId).get();
  if (!driverDoc.exists) {
    throw new functions.https.HttpsError("failed-precondition", "Driver profile required.");
  }
  const driver = driverDoc.data() || {};
  const area = await driverServiceArea(driver);

  const db = admin.firestore();
  const asciiReference = normalizedReference.replace(/[^A-Z0-9_-]/g, "").slice(0, 80);
  const referenceId =
    asciiReference.length >= 4
      ? asciiReference
      : require("crypto").createHash("sha256").update(normalizedReference).digest("hex").slice(0, 32);
  const referenceRef = db.collection("walletPaymentReferences").doc(referenceId);
  const requestRef = db.collection("walletRechargeRequests").doc();
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(referenceRef);
    if (existing.exists) {
      throw new functions.https.HttpsError(
        "already-exists",
        "This payment reference was already used.",
      );
    }
    tx.set(referenceRef, {
      referenceNumber: normalizedReference,
      requestId: requestRef.id,
      driverId,
      method,
      amountIqd,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(requestRef, {
      driverId,
      driverName: String(driver.name || ""),
      driverPhone: String(driver.phone || ""),
      provinceId: area.provinceId,
      districtId: area.districtId,
      subDistrictId: area.subDistrictId,
      method,
      amountIqd,
      screenshotUrl,
      referenceNumber: normalizedReference,
      notes,
      status: "pending",
      seenByAdmin: false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  try {
    const methodLabel = method === "zainCash" ? "زين كاش" : "سوبر كي";
    await notifyFinanceAdmins(
      "طلب شحن جديد",
      `${driver.name || "سائق"} طلب شحن ${amountIqd} د.ع عبر ${methodLabel}`,
      { type: "wallet_recharge_pending", requestId: requestRef.id },
    );
  } catch (error) {
    functions.logger.warn("wallet recharge manager notify failed", {
      message: error.message,
    });
  }

  return { ok: true, requestId: requestRef.id };
});

exports.reviewWalletRechargeRequest = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const requestId = String(data.requestId || "").trim();
  const approve = data.approve === true;
  const rejectionReason = String(data.rejectionReason || "").trim();
  const hasApprovedAmount = data.approvedAmountIqd !== undefined &&
    data.approvedAmountIqd !== null &&
    String(data.approvedAmountIqd).trim() !== "";
  const approvedAmountRaw = hasApprovedAmount
    ? Math.trunc(Number(data.approvedAmountIqd))
    : null;
  if (!requestId) {
    throw new functions.https.HttpsError("invalid-argument", "requestId required.");
  }
  if (!approve && !rejectionReason) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Rejection reason is required.",
    );
  }
  if (approve && hasApprovedAmount && (!Number.isFinite(approvedAmountRaw) || approvedAmountRaw < 1000)) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Approved amount must be at least 1000 IQD.",
    );
  }

  const db = admin.firestore();
  const requestRef = db.collection("walletRechargeRequests").doc(requestId);

  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(requestRef);
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Request not found.");
    }
    const req = snap.data() || {};
    if (req.status !== "pending") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Request already reviewed.",
      );
    }
    if (!approve) {
      tx.update(requestRef, {
        status: "rejected",
        rejectionReason,
        reviewedBy: context.auth.uid,
        reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return { driverId: String(req.driverId || ""), approved: false, amountIqd: 0 };
    }
    const requestedAmountIqd = Number(req.amountIqd) || 0;
    const creditAmountIqd = hasApprovedAmount
      ? approvedAmountRaw
      : requestedAmountIqd;
    if (!Number.isFinite(creditAmountIqd) || creditAmountIqd < 1000) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Approved amount must be at least 1000 IQD.",
      );
    }
    tx.update(requestRef, {
      status: "approved",
      rejectionReason: "",
      requestedAmountIqd,
      approvedAmountIqd: creditAmountIqd,
      amountIqd: creditAmountIqd,
      reviewedBy: context.auth.uid,
      reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return {
      driverId: String(req.driverId || ""),
      approved: true,
      amountIqd: creditAmountIqd,
      requestedAmountIqd,
    };
  });

  if (result.approved && result.driverId) {
    const amountNote =
      result.requestedAmountIqd !== result.amountIqd
        ? `SuperQi/manual recharge approved (${requestId}); requested ${result.requestedAmountIqd}, credited ${result.amountIqd}`
        : `SuperQi/manual recharge approved (${requestId})`;
    try {
      await applyWalletDelta({
        driverId: result.driverId,
        amountIqd: result.amountIqd,
        type: "recharge",
        createdBy: context.auth.uid,
        note: amountNote,
        description: "Driver payment recharge",
        rechargeRequestId: requestId,
        idempotencyKey: `RECHARGE-${requestId}`,
        lockPromotional: false,
        source: "driver_payment",
      });
    } catch (error) {
      await requestRef.set(
        { status: "pending", reviewedBy: "", reviewedAt: null },
        { merge: true },
      );
      throw error;
    }
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: result.approved ? "wallet.recharge_approved" : "wallet.recharge_rejected",
    entityType: "walletRechargeRequest",
    entityId: requestId,
    details: {
      amountIqd: result.amountIqd,
      rejectionReason,
    },
  });

  if (result.driverId) {
    try {
      const driverUser = await db.collection("users").doc(result.driverId).get();
      const driverDoc = await db.collection("drivers").doc(result.driverId).get();
      const token =
        driverUser.data()?.fcmToken || driverDoc.data()?.fcmToken || null;
      await sendToToken(
        token,
        result.approved ? "تمت الموافقة على الشحن" : "تم رفض طلب الشحن",
        result.approved
          ? `تمت إضافة ${result.amountIqd} د.ع إلى محفظتك.`
          : rejectionReason || "تم رفض طلب شحن المحفظة.",
        {
          type: result.approved ? "wallet_recharge_approved" : "wallet_recharge_rejected",
          requestId,
        },
        "default",
      );
    } catch (_) {}
  }

  return { ok: true, approved: result.approved };
});

exports.adjustDriverWallet = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const driverId = String(data.driverId || "").trim();
  const amountIqd = Math.trunc(Number(data.amountIqd));
  const note = String(data.note || "").trim();
  const promotional = data.promotional === true && amountIqd > 0;
  const idempotencyKey = String(data.idempotencyKey || "").trim();
  if (!driverId || !Number.isFinite(amountIqd) || amountIqd === 0) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid adjustment.");
  }
  if (!note) {
    throw new functions.https.HttpsError("invalid-argument", "Note is required.");
  }
  if (!idempotencyKey) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "idempotencyKey is required.",
    );
  }
  const isAdminManualTopUp = amountIqd > 0 && !promotional;
  const adminSnap = await admin
    .firestore()
    .collection("users")
    .doc(context.auth.uid)
    .get();
  const adminName = String(
    adminSnap.data()?.name ||
      adminSnap.data()?.displayName ||
      context.auth.uid,
  ).trim();
  const source = promotional
    ? "admin_promotional"
    : isAdminManualTopUp
      ? "admin_manual_topup"
      : "admin_adjustment";
  const result = await applyWalletDelta({
    driverId,
    amountIqd,
    type: promotional ? "bonus" : amountIqd > 0 ? "adjustment" : "penalty",
    createdBy: context.auth.uid,
    note,
    description: isAdminManualTopUp
      ? `Administrative credit: ${note}`
      : promotional
        ? "Promotional credit"
        : note,
    referenceId: idempotencyKey,
    idempotencyKey: `ADMIN-ADJ-${idempotencyKey}`,
    lockPromotional: promotional,
    source,
    completedByName: adminName,
  });
  if (!result.duplicate) {
    await writeAdminAuditLog({
      adminId: context.auth.uid,
      action: isAdminManualTopUp
        ? "wallet.admin_credit"
        : amountIqd > 0
          ? "wallet.recharged"
          : "wallet.deducted",
      entityType: "driver",
      entityId: driverId,
      details: {
        amountIqd,
        note,
        previousBalanceIqd: result.balanceBeforeIqd,
        newBalanceIqd: result.balanceAfterIqd,
        ledgerEntryId: result.ledgerEntryId,
        source,
        adminName,
      },
    });
  }
  return { ok: true, ...result };
});

const OPEN_WITHDRAWAL_STATUSES = new Set(["pending", "approved", "processing"]);

exports.submitWalletWithdrawalRequest = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const amountIqd = Math.trunc(Number(data.amountIqd));
  const method = String(data.method || "").trim();
  const destinationName = String(data.destinationName || data.cardholderName || "").trim();
  const destinationAccount = String(data.destinationAccount || "").trim();
  const config = await getWalletConfig();
  const methodConfig = config.paymentMethods[method];

  if (!config.withdrawalsEnabled) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Withdrawals are temporarily disabled.",
    );
  }
  if (!["superQi", "zainCash"].includes(method) || !methodConfig || methodConfig.withdrawalEnabled !== true) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Choose an enabled withdrawal method.",
    );
  }
  const minAmount = Math.max(config.minWithdrawalIqd, methodConfig.minAmountIqd);
  const maxCandidates = [config.maxWithdrawalIqd, methodConfig.maxAmountIqd].filter((n) => n > 0);
  const maxAmount = maxCandidates.length ? Math.min(...maxCandidates) : 0;
  if (!Number.isFinite(amountIqd) || amountIqd < minAmount) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `Minimum withdrawal is ${minAmount} IQD.`,
    );
  }
  if (maxAmount > 0 && amountIqd > maxAmount) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `Maximum withdrawal is ${maxAmount} IQD.`,
    );
  }
  if (destinationName.length < 2 || destinationAccount.length < 4) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Account name and account number are required.",
    );
  }

  const driverId = context.auth.uid;
  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(driverId);
  const driverPreview = await driverRef.get();
  if (driverPreview.exists && driverPreview.data()?.withdrawalsFrozen === true) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Withdrawals are frozen for this account.",
    );
  }
  const area = await driverServiceArea(driverPreview.data() || {});
  const referenceId = makeWithdrawalReferenceId();
  const requestRef = db.collection("walletWithdrawalRequests").doc();
  let driverName = "";

  await db.runTransaction(async (tx) => {
    const driverSnap = await tx.get(driverRef);
    if (!driverSnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "Driver profile required.");
    }
    const driver = driverSnap.data() || {};
    driverName = String(driver.name || "");
    const available = withdrawableIqd(
      driver.walletBalanceIqd,
      driver.walletWelcomeLockedIqd,
      driver.walletWithdrawalReservedIqd,
    );
    if (amountIqd > available) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Amount is above the withdrawable balance.",
      );
    }
    const reserved = Math.max(0, Math.trunc(Number(driver.walletWithdrawalReservedIqd) || 0));
    tx.set(
      driverRef,
      {
        walletWithdrawalReservedIqd: reserved + amountIqd,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    tx.set(requestRef, {
      driverId,
      driverName,
      driverPhone: String(driver.phone || ""),
      provinceId: area.provinceId,
      districtId: area.districtId,
      subDistrictId: area.subDistrictId,
      amountIqd,
      method,
      destinationName,
      destinationAccount,
      cardholderName: destinationName,
      cardLast4: "",
      cardBrand: method,
      status: "pending",
      reserveReleased: false,
      seenByAdmin: false,
      adminNote: "",
      rejectionReason: "",
      referenceId,
      ledgerEntryId: "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  try {
    const methodLabel = method === "zainCash" ? "زين كاش" : "سوبر كي";
    await notifyFinanceAdmins(
      "طلب سحب جديد",
      `${driverName || "سائق"} طلب سحب ${amountIqd} د.ع عبر ${methodLabel}`,
      { type: "wallet_withdrawal_pending", requestId: requestRef.id },
    );
  } catch (error) {
    functions.logger.warn("wallet withdrawal manager notify failed", {
      message: error.message,
    });
  }

  return { ok: true, requestId: requestRef.id, referenceId };
});

exports.cancelWalletWithdrawalRequest = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const requestId = String(data.requestId || "").trim();
  if (!requestId) {
    throw new functions.https.HttpsError("invalid-argument", "requestId required.");
  }
  const db = admin.firestore();
  const ref = db.collection("walletWithdrawalRequests").doc(requestId);
  const cancelled = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Request not found.");
    }
    const req = snap.data() || {};
    if (req.driverId !== context.auth.uid) {
      throw new functions.https.HttpsError("permission-denied", "Not your request.");
    }
    if (req.status !== "pending") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Only pending requests can be cancelled.",
      );
    }
    tx.update(ref, {
      status: "cancelled",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });
  if (cancelled) await releaseReservedWithdrawal(ref);
  await deleteWithdrawalSecret(requestId);
  return { ok: true };
});

exports.reviewWalletWithdrawalRequest = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const requestId = String(data.requestId || "").trim();
  const action = String(data.action || "").trim().toLowerCase();
  const adminNote = String(data.adminNote || "").trim();
  const rejectionReason = String(data.rejectionReason || "").trim();
  if (!requestId || !["approve", "reject"].includes(action)) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "requestId and action (approve|reject) required.",
    );
  }
  if (action === "reject" && !rejectionReason) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Rejection reason is required.",
    );
  }

  const db = admin.firestore();
  const ref = db.collection("walletWithdrawalRequests").doc(requestId);
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Request not found.");
    }
    const req = snap.data() || {};
    const status = String(req.status || "");
    if (action === "approve") {
      if (status !== "pending") {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Only pending requests can be approved.",
        );
      }
      tx.update(ref, {
        status: "approved",
        adminNote,
        rejectionReason: "",
        reviewedBy: context.auth.uid,
        reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } else {
      if (!["pending", "approved", "processing"].includes(status)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Request cannot be rejected in its current status.",
        );
      }
      tx.update(ref, {
        status: "rejected",
        adminNote,
        rejectionReason,
        reviewedBy: context.auth.uid,
        reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    return {
      driverId: String(req.driverId || ""),
      amountIqd: Number(req.amountIqd) || 0,
      approved: action === "approve",
      referenceId: String(req.referenceId || ""),
    };
  });

  if (!result.approved) {
    await releaseReservedWithdrawal(ref);
    await deleteWithdrawalSecret(requestId);
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: action === "approve" ? "wallet.withdrawal_approved" : "wallet.withdrawal_rejected",
    entityType: "walletWithdrawalRequest",
    entityId: requestId,
    details: {
      amountIqd: result.amountIqd,
      referenceId: result.referenceId,
      rejectionReason,
      adminNote,
    },
  });

  if (result.driverId) {
    try {
      const driverUser = await db.collection("users").doc(result.driverId).get();
      const driverDoc = await db.collection("drivers").doc(result.driverId).get();
      const token =
        driverUser.data()?.fcmToken || driverDoc.data()?.fcmToken || null;
      await sendToToken(
        token,
        result.approved ? "تمت الموافقة على السحب" : "تم رفض طلب السحب",
        result.approved
          ? `تمت الموافقة على سحب ${result.amountIqd} د.ع. سيتم التحويل بعد التأكيد.`
          : rejectionReason || "تم رفض طلب السحب وأُعيد المبلغ إلى رصيدك القابل للسحب.",
        {
          type: result.approved
            ? "wallet_withdrawal_approved"
            : "wallet_withdrawal_rejected",
          requestId,
        },
        "default",
      );
    } catch (_) {}
  }

  return { ok: true, approved: result.approved };
});

exports.processWalletWithdrawalRequest = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const requestId = String(data.requestId || "").trim();
  const adminNote = String(data.adminNote || "").trim();
  if (!requestId) {
    throw new functions.https.HttpsError("invalid-argument", "requestId required.");
  }
  const db = admin.firestore();
  const ref = db.collection("walletWithdrawalRequests").doc(requestId);
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Request not found.");
    }
    const req = snap.data() || {};
    if (req.status === "processing") {
      return {
        alreadyProcessing: true,
        driverId: String(req.driverId || ""),
        amountIqd: Number(req.amountIqd) || 0,
        referenceId: String(req.referenceId || ""),
      };
    }
    if (req.status !== "approved") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Only approved requests can move to processing.",
      );
    }
    tx.update(ref, {
      status: "processing",
      adminNote: adminNote || req.adminNote || "",
      processedBy: context.auth.uid,
      processedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return {
      alreadyProcessing: false,
      driverId: String(req.driverId || ""),
      amountIqd: Number(req.amountIqd) || 0,
      referenceId: String(req.referenceId || ""),
    };
  });

  if (result.alreadyProcessing) {
    return { ok: true, alreadyProcessing: true };
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "wallet.withdrawal_processing",
    entityType: "walletWithdrawalRequest",
    entityId: requestId,
    details: result,
  });

  if (result.driverId) {
    try {
      const driverUser = await db.collection("users").doc(result.driverId).get();
      const driverDoc = await db.collection("drivers").doc(result.driverId).get();
      const token =
        driverUser.data()?.fcmToken || driverDoc.data()?.fcmToken || null;
      await sendToToken(
        token,
        "Withdrawal processing",
        `Your withdrawal of ${result.amountIqd} IQD is being processed.`,
        { type: "wallet_withdrawal_processing", requestId },
        "default",
      );
    } catch (_) {}
  }

  return { ok: true };
});

exports.completeWalletWithdrawalRequest = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const requestId = String(data.requestId || "").trim();
  const adminNote = String(data.adminNote || "").trim();
  const receiptStoragePath = String(data.receiptStoragePath || "").trim();
  if (!requestId) {
    throw new functions.https.HttpsError("invalid-argument", "requestId required.");
  }

  const db = admin.firestore();
  const ref = db.collection("walletWithdrawalRequests").doc(requestId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new functions.https.HttpsError("not-found", "Request not found.");
  }
  const req = snap.data() || {};
  if (req.status === "completed" || req.ledgerEntryId) {
    await releaseReservedWithdrawal(ref);
    return {
      ok: true,
      alreadyCompleted: true,
      ledgerEntryId: req.ledgerEntryId || "",
    };
  }
  if (req.status !== "processing" && req.status !== "approved") {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Only approved/processing requests can be completed.",
    );
  }
  const driverId = String(req.driverId || "");
  const amountIqd = Math.trunc(Number(req.amountIqd) || 0);
  const referenceId = String(req.referenceId || requestId);
  const method = String(req.method || "");
  if (!driverId || amountIqd <= 0) {
    throw new functions.https.HttpsError("failed-precondition", "Invalid withdrawal.");
  }
  if (!receiptStoragePath) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Upload the transfer receipt before completing the withdrawal.",
    );
  }
  const receiptPattern = new RegExp(
    `^wallet_withdrawals/${driverId}/${requestId}\\.(jpg|jpeg|png|webp)$`,
  );
  if (!receiptPattern.test(receiptStoragePath)) {
    throw new functions.https.HttpsError("invalid-argument", "Invalid receipt path.");
  }
  const file = admin.storage().bucket().file(receiptStoragePath);
  const [exists] = await file.exists();
  if (!exists) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Transfer receipt was not uploaded.",
    );
  }
  const [meta] = await file.getMetadata();
  const contentType = String(meta.contentType || "");
  if (!contentType.startsWith("image/")) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Transfer receipt must be an image.",
    );
  }

  const adminUser = await db.collection("users").doc(context.auth.uid).get();
  const adminName = String(
    adminUser.data()?.name || adminUser.data()?.displayName || "",
  ).trim();

  const delta = await applyWalletDelta({
    driverId,
    amountIqd: -amountIqd,
    type: "withdrawal",
    createdBy: context.auth.uid,
    note: `Withdrawal ${referenceId}`,
    description: `Withdrawal ${referenceId}`,
    withdrawalRequestId: requestId,
    referenceId,
    status: "posted",
    idempotencyKey: `WITHDRAW-${requestId}`,
    preservePromotional: true,
    receiptStoragePath,
    paymentMethod: method,
    completedByName: adminName,
  });

  const shouldNotify = await db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    const current = fresh.data() || {};
    if (current.status === "completed") return false;
    tx.update(ref, {
      status: "completed",
      adminNote: adminNote || current.adminNote || "",
      ledgerEntryId: delta.ledgerEntryId,
      receiptStoragePath,
      receiptContentType: contentType,
      method: method || current.method || "",
      processedBy: current.processedBy || context.auth.uid,
      processedAt: current.processedAt || admin.firestore.FieldValue.serverTimestamp(),
      completedBy: context.auth.uid,
      completedByName: adminName,
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });

  await releaseReservedWithdrawal(ref);
  await deleteWithdrawalSecret(requestId);

  if (!shouldNotify) {
    return { ok: true, alreadyCompleted: true, ...delta };
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "wallet.withdrawal_completed",
    entityType: "walletWithdrawalRequest",
    entityId: requestId,
    details: {
      amountIqd,
      method,
      referenceId,
      receiptStoragePath,
      completedBy: context.auth.uid,
      completedByName: adminName,
      ledgerEntryId: delta.ledgerEntryId,
      balanceAfterIqd: delta.balanceAfterIqd,
    },
  });

  try {
    const driverUser = await db.collection("users").doc(driverId).get();
    const driverDoc = await db.collection("drivers").doc(driverId).get();
    const token =
      driverUser.data()?.fcmToken || driverDoc.data()?.fcmToken || null;
    const methodLabel = method === "zainCash" ? "زين كاش" : "سوبر كي";
    await sendToToken(
      token,
      "اكتمل السحب",
      `تم تحويل ${amountIqd} د.ع عبر ${methodLabel}. إيصال التحويل موجود في سجل محفظتك.`,
      {
        type: "wallet_withdrawal_completed",
        requestId,
        receiptStoragePath,
      },
      "default",
    );
  } catch (_) {}

  return { ok: true, alreadyCompleted: delta.duplicate === true, ...delta };
});

exports.getWithdrawalCardForAdmin = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["wallet", "earnings"]);
  const requestId = String(data.requestId || "").trim();
  if (!requestId) {
    throw new functions.https.HttpsError("invalid-argument", "requestId required.");
  }
  const db = admin.firestore();
  const [reqSnap, secretSnap] = await Promise.all([
    db.collection("walletWithdrawalRequests").doc(requestId).get(),
    db.collection("walletWithdrawalSecrets").doc(requestId).get(),
  ]);
  if (!reqSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Request not found.");
  }
  if (!secretSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Card details not found.");
  }
  const cardNumber = String(secretSnap.data()?.cardNumber || "").replace(/\D/g, "");
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "wallet.withdrawal_card_viewed",
    entityType: "walletWithdrawalRequest",
    entityId: requestId,
    details: {
      cardLast4: cardNumber.slice(-4),
      referenceId: String(reqSnap.data()?.referenceId || ""),
    },
  });
  return {
    ok: true,
    cardNumber,
    cardLast4: cardNumber.slice(-4),
    cardholderName: String(reqSnap.data()?.cardholderName || ""),
  };
});

const serviceAreaCollections = {
  country: "serviceCountries",
  province: "serviceProvinces",
  district: "serviceDistricts",
  subDistrict: "serviceSubDistricts",
};

exports.saveServiceArea = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["serviceAreas", "pricing"]);
  const kind = String(data.kind || "").trim();
  const id = String(data.id || "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_-]/g, "_");
  const payload = data.data && typeof data.data === "object" ? data.data : {};
  const mergeOnly = data.mergeOnly === true;
  const collection = serviceAreaCollections[kind];
  if (!collection || !id) {
    throw new functions.https.HttpsError("invalid-argument", "kind and id required.");
  }
  if (kind === "subDistrict" && payload.boundary !== undefined && payload.boundary !== null) {
    const boundary = payload.boundary;
    const isValidPoint = (p) =>
      p && Number.isFinite(Number(p.lat)) && Number.isFinite(Number(p.lng));
    if (!Array.isArray(boundary) || boundary.length < 3 || !boundary.every(isValidPoint)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "boundary must be an array of at least 3 {lat, lng} points.",
      );
    }
    payload.boundary = boundary.map((p) => ({ lat: Number(p.lat), lng: Number(p.lng) }));
  }
  const ref = admin.firestore().collection(collection).doc(id);
  if (mergeOnly) {
    await ref.set(
      {
        ...payload,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
      },
      { merge: true },
    );
  } else {
    await ref.set(
      {
        ...payload,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
      },
      { merge: true },
    );
  }
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: `serviceArea.${kind}.saved`,
    entityType: kind,
    entityId: id,
    details: { mergeOnly },
  });
  return { ok: true, id };
});

const SERVICE_AREA_STATUSES = new Set([
  "active",
  "inactive",
  "maintenance",
  "archived",
]);

async function cascadeServiceAreaStatus({
  kind,
  id,
  status,
  actorUid,
  deletedAt = false,
}) {
  const db = admin.firestore();
  const stamp = {
    status,
    customerVisible: status === "active",
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedBy: actorUid,
    ...(deletedAt
      ? { deletedAt: admin.firestore.FieldValue.serverTimestamp() }
      : {}),
  };

  if (kind === "country") {
    await db.collection("serviceCountries").doc(id).set(stamp, { merge: true });
    const provinces = await db
      .collection("serviceProvinces")
      .where("countryId", "==", id)
      .get();
    for (const doc of provinces.docs) {
      await cascadeServiceAreaStatus({
        kind: "province",
        id: doc.id,
        status,
        actorUid,
        deletedAt,
      });
    }
    return;
  }

  if (kind === "province") {
    await db.collection("serviceProvinces").doc(id).set(stamp, { merge: true });
    const districts = await db
      .collection("serviceDistricts")
      .where("provinceId", "==", id)
      .get();
    for (const doc of districts.docs) {
      await cascadeServiceAreaStatus({
        kind: "district",
        id: doc.id,
        status,
        actorUid,
        deletedAt,
      });
    }
    return;
  }

  if (kind === "district") {
    await db.collection("serviceDistricts").doc(id).set(stamp, { merge: true });
    const subs = await db
      .collection("serviceSubDistricts")
      .where("districtId", "==", id)
      .get();
    const batch = db.batch();
    for (const doc of subs.docs) {
      batch.set(doc.ref, stamp, { merge: true });
    }
    await batch.commit();
    return;
  }

  if (kind === "subDistrict") {
    await db.collection("serviceSubDistricts").doc(id).set(stamp, { merge: true });
  }
}

exports.setServiceAreaStatus = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["serviceAreas", "pricing"]);
  const kind = String(data.kind || "").trim();
  const id = String(data.id || "").trim();
  const status = String(data.status || "").trim();
  const cascade = data.cascade !== false;
  if (!serviceAreaCollections[kind] || !id || !SERVICE_AREA_STATUSES.has(status)) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "kind, id, and valid status required.",
    );
  }
  if (cascade) {
    await cascadeServiceAreaStatus({
      kind,
      id,
      status,
      actorUid: context.auth.uid,
    });
  } else {
    await admin.firestore().collection(serviceAreaCollections[kind]).doc(id).set(
      {
        status,
        customerVisible: status === "active",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
      },
      { merge: true },
    );
  }
  return { ok: true };
});

exports.deleteServiceArea = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["serviceAreas", "pricing"]);
  const kind = String(data.kind || "").trim();
  const id = String(data.id || "").trim();
  const collection = serviceAreaCollections[kind];
  if (!collection || !id) {
    throw new functions.https.HttpsError("invalid-argument", "kind and id required.");
  }
  // Soft-delete → archived (+ cascade) so history remains but new rides stop.
  await cascadeServiceAreaStatus({
    kind,
    id,
    status: "archived",
    actorUid: context.auth.uid,
    deletedAt: true,
  });
  return { ok: true };
});

function normAreaName(value) {
  return String(value || "")
    .replace(/[أإآ]/g, "ا")
    .replace(/ى/g, "ي")
    .replace(/ة/g, "ه")
    .replace(/[ً-ْ]/g, "")
    .replace(/محافظة|قضاء|ناحية/g, "")
    .replace(/\s+/g, "")
    .replace(/^ال/, "");
}

exports.seedServiceAreas = functions.https.onCall(async (data, context) => {
  await assertAdminPermissionAny(context, ["serviceAreas", "pricing"]);
  const catalog = require("./iraq_admin.json");
  const db = admin.firestore();
  const actor = context.auth.uid;
  const stamp = () => ({
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedBy: actor,
  });
  let created = 0;

  async function loadIndex(collection, parentField) {
    const snap = await db.collection(collection).get();
    const ids = new Set();
    const byParentName = new Map();
    for (const doc of snap.docs) {
      ids.add(doc.id);
      const parent = String((doc.data() || {})[parentField] || "");
      const key = `${parent}|${normAreaName((doc.data() || {}).nameAr)}`;
      if (!byParentName.has(key)) byParentName.set(key, doc.id);
    }
    return { ids, byParentName };
  }

  function resolveId(index, preferredId, parentId, nameAr) {
    if (index.ids.has(preferredId)) return preferredId;
    const existing = index.byParentName.get(`${parentId}|${normAreaName(nameAr)}`);
    return existing || preferredId;
  }

  async function ensure(collection, id, payload, index, parentId, nameAr) {
    const resolved = resolveId(index, id, parentId, nameAr);
    if (index.ids.has(resolved)) return resolved;
    await db.collection(collection).doc(resolved).set({ ...payload, ...stamp() });
    index.ids.add(resolved);
    index.byParentName.set(`${parentId}|${normAreaName(nameAr)}`, resolved);
    created += 1;
    return resolved;
  }

  const countryRef = db.collection("serviceCountries").doc("iq");
  const countrySnap = await countryRef.get();
  if (!countrySnap.exists) {
    await countryRef.set({
      nameEn: "Iraq",
      nameAr: "العراق",
      code: "IQ",
      currency: "IQD",
      status: "active",
      ...stamp(),
    });
    created += 1;
  }

  const provinces = await loadIndex("serviceProvinces", "countryId");
  const districts = await loadIndex("serviceDistricts", "provinceId");
  const subs = await loadIndex("serviceSubDistricts", "districtId");
  const provinceIdByOfficial = new Map();

  for (const province of catalog.governorates) {
    const provinceId = await ensure(
      "serviceProvinces",
      province.id,
      {
        countryId: "iq",
        nameEn: province.nameEn,
        nameAr: province.nameAr,
        customerVisible: false,
        status: "inactive",
        latitude: province.lat,
        longitude: province.lng,
        officialId: province.officialId,
      },
      provinces,
      "iq",
      province.nameAr,
    );
    provinceIdByOfficial.set(province.id, provinceId);
  }

  const districtIdByOfficial = new Map();
  for (const district of catalog.districts) {
    const provinceId = provinceIdByOfficial.get(district.provinceId) || district.provinceId;
    const districtId = await ensure(
      "serviceDistricts",
      district.id,
      {
        provinceId,
        countryId: "iq",
        nameEn: district.nameEn,
        nameAr: district.nameAr,
        customerVisible: false,
        status: "inactive",
        latitude: district.lat,
        longitude: district.lng,
        officialId: district.officialId,
      },
      districts,
      provinceId,
      district.nameAr,
    );
    districtIdByOfficial.set(district.id, districtId);
  }

  for (const sub of catalog.subdistricts) {
    const districtId = districtIdByOfficial.get(sub.districtId) || sub.districtId;
    const district = catalog.districts.find((item) => item.id === sub.districtId);
    const provinceId = district
      ? provinceIdByOfficial.get(district.provinceId) || district.provinceId
      : "";
    await ensure(
      "serviceSubDistricts",
      sub.id,
      {
        districtId,
        provinceId,
        countryId: "iq",
        nameEn: sub.nameEn,
        nameAr: sub.nameAr,
        latitude: sub.lat,
        longitude: sub.lng,
        searchRadiusKm: 18,
        status: "inactive",
        services: ["ride"],
        useGlobalCommission: true,
        customerVisible: false,
        officialId: sub.officialId,
      },
      subs,
      districtId,
      sub.nameAr,
    );
  }

  return {
    ok: true,
    created,
    governorates: catalog.governorates.length,
    districts: catalog.districts.length,
    subdistricts: catalog.subdistricts.length,
  };
});

// --- Ride lifecycle (server-authoritative) ---
const referralsRuntime = createReferralProgramme({ admin, functions, assertAdminPermission, authAdminCallable });
exports.getReferralDashboard = referralsRuntime.getReferralDashboard;
exports.registerReferral = referralsRuntime.registerReferral;
exports.quoteReferralDiscount = referralsRuntime.quoteReferralDiscount;
exports.adminGetReferralProgramme = referralsRuntime.adminGetReferralProgramme;
exports.adminSaveReferralProgramme = referralsRuntime.adminSaveReferralProgramme;
exports.onCustomerReferralRewardAvailable = createReferralRewardNotifier({
  admin, functions, sendToToken,
});
exports.onCustomerReferralRideTerminal = functions.runWith({ failurePolicy: true }).firestore
  .document("rides/{rideId}")
  .onWrite(async (change, context) => {
    const before = change.before.data();
    const after = change.after.data();
    const { rideId } = context.params;
    if ((!after || after.status === "cancelled") &&
        before?.referralVersion === REFERRAL_VERSION && before.referralSettlement === "reserved" &&
        after?.referralSettlement !== "released") {
      await referralsRuntime.releaseCancelledOrDeleted(rideId);
    }
    if (after?.status === "completed" && after.earningsApplied === true && after.cashCollectedByDriver === true &&
        (before?.status !== "completed" || before.earningsApplied !== true || before.cashCollectedByDriver !== true) &&
        after.referralVersion !== REFERRAL_VERSION) {
      await referralsRuntime.earnForRide(rideId, after.customerId);
    }
  });
const { createRidesModule } = require("./rides");
const ridesRuntime = createRidesModule({
  admin,
  functions,
  assertAdminPermissionAny,
  sendToToken,
  promotionsRuntime,
  rewardsRuntime,
  referrals: referralsRuntime,
  referralWalletConfig: getWalletConfig,
});
exports.createRide = ridesRuntime.createRide;
exports.previewPromotionalCampaign = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  try {
    return await createCampaignOps({ admin, functions }).preview(
      data || {},
      context.auth.uid,
    );
  } catch (error) {
    functions.logger.warn("campaign preview failed", {
      message: error && error.message ? error.message : String(error),
    });
    return { applied: false };
  }
});
exports.lookupCustomerAccount = functions.https.onCall(async (data) => {
  const variants = iraqiPhoneVariants(data && data.phone);
  if (variants.length === 0) {
    throw new functions.https.HttpsError("invalid-argument", "invalid_phone");
  }
  const local = canonicalIraqiMobile(data.phone);
  const crypto = require("crypto");
  const key = crypto.createHash("sha256").update(local).digest("hex").slice(0, 32);
  const db = admin.firestore();
  const limitRef = db.collection("accountLookupLimits").doc(key);
  let allowed = false;
  try {
    allowed = await db.runTransaction(async (tx) => {
      const snap = await tx.get(limitRef);
      const decision = lookupWindowAllows(
        snap.get("count"),
        snap.get("windowStartedMs"),
        Date.now(),
      );
      tx.set(limitRef, {
        count: decision.count,
        windowStartedMs: decision.windowStartedMs,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      return decision.allowed;
    });
  } catch (error) {
    functions.logger.warn("account lookup limit failed", {
      message: error && error.message ? error.message : String(error),
    });
    return { status: "unavailable" };
  }
  if (!allowed) return { status: "unavailable" };
  try {
    const users = await db.collection("users").where("phone", "in", variants).limit(5).get();
    let roles = users.docs.map((doc) => String(doc.get("role") || ""));
    if (roles.length === 0) {
      const drivers = await db.collection("drivers").where("phone", "in", variants).limit(1).get();
      if (!drivers.empty) roles = ["driver"];
    }
    let authAccountExists = false;
    if (!roles.includes("customer") && !roles.includes("driver")) {
      try {
        await admin.auth().getUserByEmail(`964${local}@hello-tiktok.app`);
        authAccountExists = true;
      } catch (error) {
        if (error && error.code !== "auth/user-not-found") {
          return { status: "unavailable" };
        }
      }
    }
    return { status: classifyPhoneAccounts(roles, authAccountExists, false) };
  } catch (error) {
    functions.logger.warn("account lookup failed", {
      message: error && error.message ? error.message : String(error),
    });
    return { status: "unavailable" };
  }
});
exports.createReferralRide = ridesRuntime.createReferralRide;
const { createPlacesAdmin } = require("./places_admin");
const placesAdmin = createPlacesAdmin({
  functions,
  admin,
  assertAdminPermission,
});
exports.adminSeedPlaces = placesAdmin.adminSeedPlaces;
exports.adminImportPlaces = placesAdmin.adminImportPlaces;
exports.adminRollbackPlaceImport = placesAdmin.adminRollbackPlaceImport;
exports.adminSavePlace = placesAdmin.adminSavePlace;
exports.adminBulkPublishPlaces = placesAdmin.adminBulkPublishPlaces;
exports.adminDeletePlace = placesAdmin.adminDeletePlace;
exports.adminPublishAreaBoundaries = placesAdmin.adminPublishAreaBoundaries;
exports.adminSavePlacesSettings = placesAdmin.adminSavePlacesSettings;
const { createCommercialAds } = require("./commercial_ads");
const commercialAds = createCommercialAds({
  functions,
  admin,
  assertAdminPermissionAny,
});
exports.adminSaveCommercialAd = commercialAds.adminSaveCommercialAd;
exports.adminSetCommercialAdStatus = commercialAds.adminSetCommercialAdStatus;
exports.adminDeleteCommercialAd = commercialAds.adminDeleteCommercialAd;
exports.adminUploadCommercialAdImage = commercialAds.adminUploadCommercialAdImage;
exports.recordCommercialAdEvent = commercialAds.recordCommercialAdEvent;
const { createRideFeedback } = require("./ride_feedback");
const rideFeedback = createRideFeedback({
  functions,
  admin,
  sendToToken,
  assertAdminPermissionAny,
});
exports.onRideFeedback = rideFeedback.onRideFeedback;
exports.submitRideFeedback = rideFeedback.submitRideFeedback;
exports.dismissRideFeedback = rideFeedback.dismissRideFeedback;
exports.adminSaveFeedbackCampaigns = rideFeedback.adminSaveFeedbackCampaigns;
const { createHelpCenter } = require("./help_center");
const helpCenter = createHelpCenter({
  functions,
  admin,
  assertAdminPermissionAny,
});
exports.adminSaveHelpCenter = helpCenter.adminSaveHelpCenter;
exports.acceptRide = ridesRuntime.acceptRide;
exports.markArrivedAtPickup = ridesRuntime.markArrivedAtPickup;
exports.rejectRide = ridesRuntime.rejectRide;
exports.startRide = ridesRuntime.startRide;
exports.endRideAwaitingCash = ridesRuntime.endRideAwaitingCash;
exports.confirmCashCollected = ridesRuntime.confirmCashCollected;
exports.cancelRide = ridesRuntime.cancelRide;
exports.adminCancelActiveRide = ridesRuntime.adminCancelActiveRide;
exports.assignNearestDriver = ridesRuntime.assignNearestDriver;
exports.onRideDispatchSync = ridesRuntime.onRideDispatchSync;
exports.submitDriverRating = ridesRuntime.submitDriverRating;
exports.applyPendingRideEarnings = ridesRuntime.applyPendingRideEarnings;

const { createCompetitionsModule } = require("./competitions");
const competitionsRuntime = createCompetitionsModule({
  admin,
  functions,
  assertAdminPermissionAny,
  sendToToken,
  applyWalletDelta,
});
exports.onCompetitionRideCredit = competitionsRuntime.onCompetitionRideCredit;
exports.closeEndedCompetitions = competitionsRuntime.closeEndedCompetitions;
exports.saveCompetition = competitionsRuntime.saveCompetition;
exports.closeCompetitionNow = competitionsRuntime.closeCompetitionNow;
exports.approveCompetitionWinners = competitionsRuntime.approveCompetitionWinners;
exports.rejectCompetitionWinner = competitionsRuntime.rejectCompetitionWinner;
exports.recordCompetitionPayment = competitionsRuntime.recordCompetitionPayment;

// --- Driver Rewards & Incentives ---
const { createRewardsModule } = require("./rewards");
rewardsRuntime.mod = createRewardsModule({
  admin,
  functions,
  applyWalletDelta,
  sendToToken,
  assertAdminPermissionAny,
  writeAdminAuditLog,
  onExpense: (field, amountIqd) =>
    promotionsRuntime.mod
      ? promotionsRuntime.mod.recordExpense(field, amountIqd).catch(() => {})
      : null,
});
exports.saveRewardCampaign = rewardsRuntime.mod.saveRewardCampaign;
exports.setRewardCampaignStatus = rewardsRuntime.mod.setRewardCampaignStatus;
exports.deleteRewardCampaign = rewardsRuntime.mod.deleteRewardCampaign;
exports.evaluateDriverRewards = rewardsRuntime.mod.evaluateDriverRewards;
exports.approveRewardGrant = rewardsRuntime.mod.approveRewardGrant;
exports.rejectRewardGrant = rewardsRuntime.mod.rejectRewardGrant;

// --- Rewards & Promotions (customer + driver) ---
const { createPromotionsModule } = require("./promotions");
promotionsRuntime.mod = createPromotionsModule({
  admin,
  functions,
  applyWalletDelta,
  sendToToken,
  assertAdminPermissionAny,
  writeAdminAuditLog,
  normalizePhone,
});
exports.savePromotion = promotionsRuntime.mod.savePromotion;
exports.setPromotionStatus = promotionsRuntime.mod.setPromotionStatus;
exports.applyPromotionNow = promotionsRuntime.mod.applyPromotionNow;
exports.previewPromotionAudience = promotionsRuntime.mod.previewPromotionAudience;
exports.listPromotionStandings = promotionsRuntime.mod.listPromotionStandings;
exports.updatePromotionPayout = promotionsRuntime.mod.updatePromotionPayout;
exports.reviewDriverRewardGrant = promotionsRuntime.mod.reviewDriverRewardGrant;
exports.savePromotionRules = promotionsRuntime.mod.savePromotionRules;
exports.saveWelcomeCredit = promotionsRuntime.mod.saveWelcomeCredit;
exports.promotionsMaintenance = promotionsRuntime.mod.promotionsMaintenance;
exports.onUserCreatedForPromotions = promotionsRuntime.mod.onUserCreatedForPromotions;

const { createInactiveFollowupModule } = require("./inactive_followup_runtime");
const inactiveFollowup = createInactiveFollowupModule({
  admin,
  functions,
  sendToToken,
  assertAdminPermissionAny,
  writeAdminAuditLog,
});
exports.inactiveFollowupSweep = inactiveFollowup.inactiveFollowupSweep;
exports.saveInactiveFollowupConfig = inactiveFollowup.saveInactiveFollowupConfig;
exports.sendInactiveFollowups = inactiveFollowup.sendInactiveFollowups;
exports.previewInactiveFollowups = inactiveFollowup.previewInactiveFollowups;
exports.setInactiveFollowupOptOut = inactiveFollowup.setInactiveFollowupOptOut;
exports.onSupportReplyForInactiveFollowup = inactiveFollowup.onSupportReplyForInactiveFollowup;

const { createPlacesProxyModule } = require("./places_proxy_runtime");
const placesProxy = createPlacesProxyModule({
  admin,
  functions,
  serverKey: process.env.GOOGLE_PLACES_SERVER_KEY || "",
});
exports.placesAutocomplete = placesProxy.placesAutocomplete;
exports.placesDetails = placesProxy.placesDetails;
exports.placesTextSearch = placesProxy.placesTextSearch;

exports.onDriverUpdatedForRewards = functions.firestore
  .document("drivers/{driverId}")
  .onUpdate(async (change, context) => {
    if (!rewardsRuntime.mod) return null;
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    try {
      await rewardsRuntime.mod.accumulateOnlineSeconds(
        context.params.driverId,
        before,
        after,
      );
    } catch (error) {
      functions.logger.warn("online seconds accumulate failed", {
        driverId: context.params.driverId,
        message: error.message,
      });
    }
    return null;
  });

// --- Multi-Business Management ---
const { createBusinessModule } = require("./business");
const businessModule = createBusinessModule({
  admin,
  functions,
  assertAdminPermissionAny,
  sendToToken,
  authAdminCallable,
  writeAdminAuditLog,
});
exports.seedBusinessTypes = businessModule.seedBusinessTypes;
exports.saveBusinessTypes = businessModule.saveBusinessTypes;
exports.createBusinessPartner = businessModule.createBusinessPartner;
exports.setBusinessStatus = businessModule.setBusinessStatus;
exports.saveBusinessProfile = businessModule.saveBusinessProfile;
exports.submitBusinessForReview = businessModule.submitBusinessForReview;
exports.deleteBusiness = businessModule.deleteBusiness;
exports.saveBusinessCategory = businessModule.saveBusinessCategory;
exports.deleteBusinessCategory = businessModule.deleteBusinessCategory;
exports.saveBusinessProduct = businessModule.saveBusinessProduct;
exports.deleteBusinessProduct = businessModule.deleteBusinessProduct;
exports.duplicateBusinessProduct = businessModule.duplicateBusinessProduct;
exports.bulkUpdateBusinessPrices = businessModule.bulkUpdateBusinessPrices;
exports.placeBusinessOrder = businessModule.placeBusinessOrder;
exports.updateBusinessOrderStatus = businessModule.updateBusinessOrderStatus;

exports.applyReferralCode = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }

  const uid = request.auth.uid;
  const code = String(request.data?.referralCode || "")
    .trim()
    .toUpperCase();
  if (!code) {
    throw new functions.https.HttpsError("invalid-argument", "Referral code required.");
  }

  const db = admin.firestore();
  const userRef = db.collection("users").doc(uid);
  const userSnap = await userRef.get();
  if (!userSnap.exists) {
    throw new functions.https.HttpsError("not-found", "User profile not found.");
  }
  const userData = userSnap.data() || {};
  if (userData.referralAppliedAt) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Referral already claimed.",
    );
  }
  if (userData.referralCode === code) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "You cannot use your own referral code.",
    );
  }

  const referrerSnap = await db
    .collection("users")
    .where("referralCode", "==", code)
    .limit(1)
    .get();
  if (referrerSnap.empty) {
    throw new functions.https.HttpsError("not-found", "Invalid referral code.");
  }
  const referrerDoc = referrerSnap.docs[0];
  const referrerId = referrerDoc.id;
  if (referrerId === uid) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "You cannot refer yourself.",
    );
  }

  const appConfigSnap = await db.collection("config").doc("app").get();
  const appConfig = appConfigSnap.data() || {};
  const referralEnabled = appConfig.referralEnabled === true;
  const referrerReward = Math.max(
    0,
    Math.trunc(Number(appConfig.referralRewardReferrerIqd) || 0),
  );
  const newUserReward = Math.max(
    0,
    Math.trunc(Number(appConfig.referralRewardNewUserIqd) || 0),
  );

  if (!referralEnabled) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Referral program is not enabled.",
    );
  }

  await db.runTransaction(async (tx) => {
    const freshUser = await tx.get(userRef);
    if (!freshUser.exists) {
      throw new functions.https.HttpsError("not-found", "User profile not found.");
    }
    const freshData = freshUser.data() || {};
    if (freshData.referralAppliedAt) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Referral already claimed.",
      );
    }

    const referrerRef = db.collection("users").doc(referrerId);
    const freshReferrer = await tx.get(referrerRef);
    if (!freshReferrer.exists) {
      throw new functions.https.HttpsError("not-found", "Referrer not found.");
    }

    const userUpdates = {
      referralAppliedAt: admin.firestore.FieldValue.serverTimestamp(),
      referralReferrerId: referrerId,
      referredByCode: code,
    };
    if (newUserReward > 0) {
      userUpdates.walletBalanceIqd =
        (Number(freshData.walletBalanceIqd) || 0) + newUserReward;
    }
    tx.update(userRef, userUpdates);

    if (referrerReward > 0) {
      const referrerData = freshReferrer.data() || {};
      tx.update(referrerRef, {
        walletBalanceIqd:
          (Number(referrerData.walletBalanceIqd) || 0) + referrerReward,
        referralRewardsEarnedIqd:
          (Number(referrerData.referralRewardsEarnedIqd) || 0) + referrerReward,
      });
    }
  });

  await writeAdminAuditLog({
    adminId: uid,
    action: "referral.applied",
    entityType: "user",
    entityId: uid,
    details: {
      referralCode: code,
      referrerId,
      referrerRewardIqd: referrerReward,
      newUserRewardIqd: newUserReward,
    },
  });

  return {
    ok: true,
    referrerId,
    referrerRewardIqd: referrerReward,
    newUserRewardIqd: newUserReward,
  };
});

exports.warnDriver = onCall({ region: "us-central1" }, async (request) => {
  const context = { auth: request.auth };
  await assertAdminPermissionAny(context, ["driverPerformance", "allDrivers"]);

  const driverId = String(request.data?.driverId || "").trim();
  const reason = String(request.data?.reason || "").trim();
  if (!driverId) {
    throw new functions.https.HttpsError("invalid-argument", "driverId required.");
  }

  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(driverId);
  const driverSnap = await driverRef.get();
  if (!driverSnap.exists) {
    throw new functions.https.HttpsError("not-found", "Driver not found.");
  }
  const driverData = driverSnap.data() || {};

  await driverRef.update({
    warningCount: admin.firestore.FieldValue.increment(1),
    lastWarningAt: admin.firestore.FieldValue.serverTimestamp(),
    lastWarningReason: reason || null,
  });

  const userSnap = await db.collection("users").doc(driverId).get();
  const token = userSnap.data()?.fcmToken;
  if (token) {
    await sendToToken(
      token,
      "Performance warning",
      reason || "Please review platform guidelines.",
      { type: "driver_warning", driverId },
      "customer_ride_accepted",
    );
  }

  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "driver.warned",
    entityType: "driver",
    entityId: driverId,
    details: {
      driverName: driverData.name || "",
      reason: reason || "",
    },
  });

  return { ok: true };
});

const accountControl = require("./admin_account_control");

function accountControlHttps(code, message) {
  return new functions.https.HttpsError(code || "invalid-argument", message || "Invalid request.");
}

async function accountControlGate(context, permissions) {
  await assertAdminPermissionAny(context, permissions);
}

exports.adminUpdateAccountProfile = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["customers", "allDrivers", "pendingDrivers"]);
  const userId = String((data && data.userId) || "").trim();
  let reason;
  let patch;
  try {
    reason = accountControl.requireReason(data && data.reason);
    patch = accountControl.pickProfilePatch(data && data.fields);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const userRef = admin.firestore().collection("users").doc(userId);
  const driverRef = admin.firestore().collection("drivers").doc(userId);
  const [userSnap, driverSnap] = await Promise.all([userRef.get(), driverRef.get()]);
  if (!userSnap.exists && !driverSnap.exists) {
    throw accountControlHttps("not-found", "Account not found.");
  }
  const role = String((userSnap.data() || {}).role || "");
  if (role === "manager" || role === "assistant") {
    throw accountControlHttps("permission-denied", "Admin accounts cannot be edited here.");
  }
  const batch = admin.firestore().batch();
  batch.set(userRef, { ...patch, updatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
  if (driverSnap.exists) {
    const driverPatch = {};
    for (const key of ["name", "vehicleType", "vehiclePlate", "licenseNumber"]) {
      if (patch[key]) driverPatch[key] = patch[key];
    }
    if (Object.keys(driverPatch).length) batch.set(driverRef, driverPatch, { merge: true });
  }
  await batch.commit();
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "account.profile_update",
    entityType: driverSnap.exists ? "driver" : "user",
    entityId: userId,
    details: { reason, fields: Object.keys(patch) },
  });
  return { ok: true, fields: Object.keys(patch) };
});

exports.adminSetWalletBalance = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["wallet", "earnings"]);
  const userId = String((data && data.userId) || "").trim();
  let reason;
  let idem;
  try {
    reason = accountControl.requireReason(data && data.reason);
    idem = accountControl.idempotencyDocId(data && data.idempotencyKey);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const receiptRef = admin.firestore().collection("adminActionReceipts").doc(idem);
  if ((await receiptRef.get()).exists) {
    return { ok: true, duplicate: true, ...( (await receiptRef.get()).data() || {}) };
  }
  const driverRef = admin.firestore().collection("drivers").doc(userId);
  const userRef = admin.firestore().collection("users").doc(userId);
  const driverSnap = await driverRef.get();
  const current = driverSnap.exists
    ? Math.trunc(Number(driverSnap.data().walletBalanceIqd) || 0)
    : Math.trunc(Number((await userRef.get()).data()?.walletBalanceIqd) || 0);
  let plan;
  if (data && data.targetBalanceIqd != null && data.targetBalanceIqd !== "") {
    try {
      plan = accountControl.deltaToReachBalance(current, data.targetBalanceIqd);
    } catch (error) {
      throw accountControlHttps(error.code, error.message);
    }
  } else {
    const delta = Math.trunc(Number(data && data.deltaIqd));
    if (!Number.isFinite(delta) || delta === 0) {
      throw accountControlHttps("invalid-argument", "A non-zero delta or a target balance is required.");
    }
    if (current + delta < 0) {
      throw accountControlHttps("failed-precondition", "Resulting balance cannot be negative.");
    }
    plan = { currentBalanceIqd: current, targetBalanceIqd: current + delta, deltaIqd: delta };
  }
  if (plan.deltaIqd === 0) return { ok: true, unchanged: true, ...plan };
  if (driverSnap.exists) {
    const applied = await applyWalletDelta({
      driverId: userId,
      amountIqd: plan.deltaIqd,
      type: plan.deltaIqd > 0 ? "adjustment" : "penalty",
      createdBy: context.auth.uid,
      note: reason,
      description: "Admin audited wallet adjustment",
      idempotencyKey: `ACCT-${idem}`,
      source: "admin_account_control",
    });
    await receiptRef.set({
      kind: "wallet",
      userId,
      currentBalanceIqd: plan.currentBalanceIqd,
      targetBalanceIqd: plan.targetBalanceIqd,
      deltaIqd: plan.deltaIqd,
      ledgerEntryId: applied.ledgerEntryId || "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } else {
    await admin.firestore().runTransaction(async (tx) => {
      const snap = await tx.get(userRef);
      if (!snap.exists) throw accountControlHttps("not-found", "Account not found.");
      const now = Math.trunc(Number(snap.data().walletBalanceIqd) || 0);
      const next = now + plan.deltaIqd;
      if (next < 0) throw accountControlHttps("failed-precondition", "Resulting balance cannot be negative.");
      tx.set(userRef, {
        walletBalanceIqd: next,
        walletUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      tx.set(admin.firestore().collection("walletLedger").doc(`idem_ACCT-${idem}`), {
        userId,
        amountIqd: plan.deltaIqd,
        balanceBeforeIqd: now,
        balanceAfterIqd: next,
        type: plan.deltaIqd > 0 ? "adjustment" : "penalty",
        source: "admin_account_control",
        note: reason,
        createdBy: context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });
    await receiptRef.set({
      kind: "wallet",
      userId,
      currentBalanceIqd: plan.currentBalanceIqd,
      targetBalanceIqd: plan.targetBalanceIqd,
      deltaIqd: plan.deltaIqd,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "wallet.audited_adjustment",
    entityType: driverSnap.exists ? "driver" : "user",
    entityId: userId,
    details: { reason, ...plan },
  });
  return { ok: true, ...plan };
});

exports.adminReviewRides = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["rideHistory", "rewards", "customers", "allDrivers"]);
  const rideIds = Array.isArray(data && data.rideIds)
    ? data.rideIds.map((id) => String(id).trim()).filter(Boolean)
    : [];
  const decision = String((data && data.decision) || "");
  let reason;
  try {
    reason = accountControl.requireReason(data && data.reason);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!rideIds.length || rideIds.length > 50) {
    throw accountControlHttps("invalid-argument", "Provide 1 to 50 ride ids.");
  }
  let patch;
  try {
    patch = accountControl.rideReviewPatch(decision, context.auth.uid, reason, new Date().toISOString());
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  const db = admin.firestore();
  const { accrueCustomerRewardsAfterApproval } = require("./ride_approval_accrual");
  const reviewed = [];
  const newlyApprovedRideIds = [];
  const loyaltySnap = await db.collection("config").doc("loyalty").get();
  const loyaltyConfig = loyaltySnap.data() || {};
  for (const rideId of rideIds) {
    const ref = db.collection("rides").doc(rideId);
    let becameApproved = false;
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return;
      const ride = snap.data() || {};
      const previous = String(ride.rewardApprovalStatus || "");
      const delta = accountControl.rewardCountDelta(previous, patch.rewardApprovalStatus);
      if (delta > 0 && patch.rewardApprovalStatus === "approved") {
        becameApproved = true;
      }
      const participantIds = [
        ...new Set(
          [String(ride.customerId || ""), String(ride.driverId || "")]
            .map((id) => id.trim())
            .filter(Boolean),
        ),
      ];
      const participantUpdates = [];
      if (delta !== 0) {
        for (const participantId of participantIds) {
          const subjectRef = db.collection("users").doc(participantId);
          const subjectSnap = await tx.get(subjectRef);
          if (!subjectSnap.exists) continue;
          const current = Math.trunc(
            Number(subjectSnap.data()?.rewardEligibleRideCount) || 0,
          );
          participantUpdates.push({
            ref: subjectRef,
            count: accountControl.clampCounter(current + delta),
          });
        }
      }
      tx.set(ref, {
        rewardApprovalStatus: patch.rewardApprovalStatus,
        rewardExcluded: patch.rewardExcluded,
        rewardReviewedBy: patch.rewardReviewedBy,
        rewardReviewReason: patch.rewardReviewReason,
        rewardReviewedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      for (const { ref: subjectRef, count } of participantUpdates) {
        tx.set(subjectRef, {
          rewardEligibleRideCount: count,
        }, { merge: true });
      }
    });
    reviewed.push(rideId);
    if (becameApproved) {
      newlyApprovedRideIds.push(rideId);
    }
  }
  if (newlyApprovedRideIds.length > 0) {
    for (const rideId of newlyApprovedRideIds) {
      try {
        const rideSnap = await db.collection("rides").doc(rideId).get();
        if (!rideSnap.exists) continue;
        const ride = rideSnap.data() || {};
        if (String(ride.status || "") !== "completed") continue;
        await accrueCustomerRewardsAfterApproval({
          admin,
          ride,
          rideId,
          loyaltyConfig,
          liveFreeRidePromos: [],
        });
        if (promotionsRuntime.mod) {
          await promotionsRuntime.mod.onRideCompleted(rideId, ride, {});
        }
        const driverId = String(ride.driverId || "");
        if (rewardsRuntime.mod && driverId) {
          await rewardsRuntime.mod.evaluateDriverCampaigns(driverId, {
            tripIncrement: true,
            tripEarningsIqd: Math.trunc(
              Number(ride.driverEarningsIqd) || Number(ride.driverEarningIqd) || 0,
            ),
            trigger: "admin_ride_approved",
            actorUid: context.auth.uid,
          });
        }
      } catch (error) {
        functions.logger.error("ride approval reward accrual failed", {
          rideId,
          message: error?.message,
        });
      }
    }
  }
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "rides.reward_review",
    entityType: "ride",
    entityId: reviewed[0] || "",
    details: { reason, decision: patch.rewardApprovalStatus, rideIds: reviewed },
  });
  return { ok: true, reviewed };
});

exports.adminResetRewardCounters = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["rewards", "allDrivers", "customers"]);
  const userId = String((data && data.userId) || "").trim();
  let reason;
  try {
    reason = accountControl.requireReason(data && data.reason);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const userRef = admin.firestore().collection("users").doc(userId);
  const before = await userRef.get();
  const previous = Math.trunc(Number((before.data() || {}).rewardEligibleRideCount) || 0);
  await userRef.set({
    rewardEligibleRideCount: 0,
    rewardCountersResetAt: admin.firestore.FieldValue.serverTimestamp(),
    rewardCountersResetBy: context.auth.uid,
  }, { merge: true });
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "account.reward_counters_reset",
    entityType: "user",
    entityId: userId,
    details: { reason, previousRewardEligibleRideCount: previous },
  });
  return { ok: true, previousRewardEligibleRideCount: previous, rewardEligibleRideCount: 0 };
});

exports.adminSetAccountAccess = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["customers", "allDrivers", "pendingDrivers"]);
  const userId = String((data && data.userId) || "").trim();
  const mode = String((data && data.mode) || "");
  let reason;
  let access;
  try {
    reason = accountControl.requireReason(data && data.reason);
    access = accountControl.accessPatch(mode);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const userRef = admin.firestore().collection("users").doc(userId);
  const driverRef = admin.firestore().collection("drivers").doc(userId);
  const userSnap = await userRef.get();
  const role = String((userSnap.data() || {}).role || "");
  if (role === "manager" || role === "assistant") {
    throw accountControlHttps("permission-denied", "Admin accounts cannot be changed here.");
  }
  const userPatch = {
    accountAccess: access.accountAccess,
    isBlocked: access.isBlocked,
    accessUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    accessReason: reason,
  };
  userPatch.rewardEligibility = mode === "active" ? "active" : (access.rewardEligibility || "suspended");
  await userRef.set(userPatch, { merge: true });
  const driverSnap = await driverRef.get();
  if (driverSnap.exists) {
    const driverPatch = {
      isBlocked: access.isBlocked,
      accountAccess: access.accountAccess,
      blockedAt: access.isBlocked
        ? admin.firestore.FieldValue.serverTimestamp()
        : admin.firestore.FieldValue.delete(),
    };
    if (access.isBlocked) driverPatch.isOnline = false;
    await driverRef.set(driverPatch, { merge: true });
  }
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "account.access",
    entityType: driverSnap.exists ? "driver" : "user",
    entityId: userId,
    details: { reason, mode },
  });
  return { ok: true, mode };
});

exports.adminSetRewardEligibility = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["rewards", "customers", "allDrivers"]);
  const userId = String((data && data.userId) || "").trim();
  const eligible = data && data.eligible === true;
  let reason;
  try {
    reason = accountControl.requireReason(data && data.reason);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const value = eligible ? "active" : "suspended";
  await admin.firestore().collection("users").doc(userId).set({
    rewardEligibility: value,
    rewardEligibilityUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "account.reward_eligibility",
    entityType: "user",
    entityId: userId,
    details: { reason, rewardEligibility: value },
  });
  return { ok: true, rewardEligibility: value };
});

exports.adminSetWithdrawalFreeze = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["wallet", "earnings"]);
  const userId = String((data && data.userId) || "").trim();
  const frozen = data && data.frozen === true;
  let reason;
  try {
    reason = accountControl.requireReason(data && data.reason);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!userId) throw accountControlHttps("invalid-argument", "userId required.");
  const driverRef = admin.firestore().collection("drivers").doc(userId);
  if (!(await driverRef.get()).exists) {
    throw accountControlHttps("failed-precondition", "Only driver wallets can freeze withdrawals.");
  }
  await driverRef.set({
    withdrawalsFrozen: frozen,
    withdrawalsFreezeReason: reason,
    withdrawalsFreezeUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: frozen ? "wallet.withdrawals_frozen" : "wallet.withdrawals_unfrozen",
    entityType: "driver",
    entityId: userId,
    details: { reason, frozen },
  });
  return { ok: true, frozen };
});

exports.adminReviewRewardGrant = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["rewards"]);
  const grantId = String((data && data.grantId) || "").trim();
  const collectionName = data && data.collection === "rewardGrants" ? "rewardGrants" : "promotionGrants";
  const decision = String((data && data.decision) || "");
  let reason;
  let idem;
  try {
    reason = accountControl.requireReason(data && data.reason);
    idem = accountControl.idempotencyDocId(data && data.idempotencyKey);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!grantId || !["approve", "reject", "recover"].includes(decision)) {
    throw accountControlHttps("invalid-argument", "grantId and decision are required.");
  }
  const receiptRef = admin.firestore().collection("adminActionReceipts").doc(idem);
  if ((await receiptRef.get()).exists) return { ok: true, duplicate: true };
  const ref = admin.firestore().collection(collectionName).doc(grantId);
  const snap = await ref.get();
  if (!snap.exists) throw accountControlHttps("not-found", "Reward not found.");
  const grant = snap.data() || {};
  const amount = Math.trunc(Number(grant.amountIqd) || 0);
  const userId = String(grant.driverId || grant.userId || "");
  const status = String(grant.status || "");
  if (decision === "reject") {
    if (status === "posted" || status === "recovered") {
      throw accountControlHttps("failed-precondition", "Posted rewards must be recovered, not rejected.");
    }
    await ref.set({
      status: "rejected",
      reviewedBy: context.auth.uid,
      reviewReason: reason,
      reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  } else if (decision === "approve") {
    if (status === "posted" || status === "recovered") {
      throw accountControlHttps("failed-precondition", "Reward is already settled.");
    }
    if (amount > 0 && userId) {
      const driverSnap = await admin.firestore().collection("drivers").doc(userId).get();
      if (driverSnap.exists) {
        await applyWalletDelta({
          driverId: userId,
          amountIqd: amount,
          type: "bonus",
          createdBy: context.auth.uid,
          note: reason,
          idempotencyKey: `GRANT-${grantId}`,
          source: "admin_reward_approval",
          rewardGrantId: grantId,
        });
      }
    }
    await ref.set({
      status: "posted",
      reviewedBy: context.auth.uid,
      reviewReason: reason,
      reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  } else if (status !== "recovered") {
    if (status !== "posted" || amount <= 0 || !userId) {
      throw accountControlHttps("failed-precondition", "Only a posted cash reward can be recovered.");
    }
    const driverSnap = await admin.firestore().collection("drivers").doc(userId).get();
    if (!driverSnap.exists) {
      throw accountControlHttps("failed-precondition", "Driver wallet required to recover this reward.");
    }
    await applyWalletDelta({
      driverId: userId,
      amountIqd: -amount,
      type: "penalty",
      createdBy: context.auth.uid,
      note: reason,
      idempotencyKey: `RECOVER-${grantId}`,
      source: "admin_reward_recovery",
      rewardGrantId: grantId,
    });
    await ref.set({
      status: "recovered",
      recoveredBy: context.auth.uid,
      recoverReason: reason,
      recoveredAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  }
  await receiptRef.set({
    kind: "reward",
    grantId,
    decision,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: `reward.${decision}`,
    entityType: "reward",
    entityId: grantId,
    details: { reason, userId, amountIqd: amount, collection: collectionName },
  });
  return { ok: true, decision };
});

exports.adminResetCompetitionProgress = functions.https.onCall(async (data, context) => {
  await accountControlGate(context, ["rewards", "notifications"]);
  const competitionId = String((data && data.competitionId) || "").trim();
  const userId = String((data && data.userId) || "").trim();
  let reason;
  try {
    reason = accountControl.requireReason(data && data.reason);
  } catch (error) {
    throw accountControlHttps(error.code, error.message);
  }
  if (!competitionId || !userId) {
    throw accountControlHttps("invalid-argument", "competitionId and userId are required.");
  }
  const entryRef = admin.firestore()
    .collection("competitions").doc(competitionId)
    .collection("entries").doc(userId);
  const before = await entryRef.get();
  const previous = Math.trunc(Number((before.data() || {}).paidRideCount) || 0);
  await entryRef.set({
    paidRideCount: 0,
    progressResetAt: admin.firestore.FieldValue.serverTimestamp(),
    progressResetBy: context.auth.uid,
    progressResetReason: reason,
  }, { merge: true });
  await writeAdminAuditLog({
    adminId: context.auth.uid,
    action: "competition.progress_reset",
    entityType: "user",
    entityId: userId,
    details: { reason, competitionId, previousPaidRideCount: previous },
  });
  return { ok: true, previousPaidRideCount: previous, paidRideCount: 0 };
});
