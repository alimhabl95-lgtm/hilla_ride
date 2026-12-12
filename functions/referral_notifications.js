const { createHash } = require("node:crypto");

function referralRewardNotification(uid, rewardId, locale) {
  const ar = !/^en(?:[-_]|$)/i.test(String(locale || ""));
  return {
    title: ar ? "مكافأة إحالة متاحة" : "Referral reward available",
    body: ar
      ? "خصم الإحالة جاهز. يمكنك الاطلاع عليه في دعوة صديق."
      : "Your referral discount is ready. View it in Invite a Friend.",
    payload: { type: "referral_reward_available", rewardId },
    // Both sides of the award have a different stable notification identifier.
    // An event replay replaces the same notification instead of stacking it.
    collapseKey: createHash("sha256").update(`referral:${uid}:${rewardId}`).digest("hex"),
  };
}

function createReferralRewardNotifier({ admin, functions, sendToToken }) {
  return functions.firestore
    .document("customerReferralMembers/{uid}/rewards/{rewardId}")
    .onCreate(async (grant, context) => {
      const { uid, rewardId } = context.params;
      if (!(Number(grant.get("remainingRides")) > 0)) return null;
      const account = await admin.firestore().collection("users").doc(uid).get();
      const user = account.data() || {};
      if (user.role !== "customer" || !user.fcmToken) return null;
      const { title, body, payload, collapseKey } =
        referralRewardNotification(uid, rewardId, user.appLocale);
      return sendToToken(user.fcmToken, title, body, payload, "default", {
        collapseKey,
        ttlMs: 86400000,
      });
    });
}

module.exports = { createReferralRewardNotifier, referralRewardNotification };
