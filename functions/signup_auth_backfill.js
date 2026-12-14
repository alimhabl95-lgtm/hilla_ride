/**
 * Writes users/{uid} when a synthetic phone Auth account is created, so published
 * apps that fail client-side Firestore profile writes can still complete signup.
 */

const PHONE_AUTH_EMAIL_SUFFIX = "@hello-tiktok.app";

/** Wait for the client to set Auth displayName before creating Firestore profile. */
const DISPLAY_NAME_WAIT_MS = 20_000;
const DISPLAY_NAME_POLL_MS = 500;

function phoneFromAuthEmail(email) {
  const lower = String(email || "").trim().toLowerCase();
  if (!lower.endsWith(PHONE_AUTH_EMAIL_SUFFIX)) {
    return null;
  }
  const phoneKey = lower.slice(0, -PHONE_AUTH_EMAIL_SUFFIX.length).replace(/\D/g, "");
  if (!phoneKey) {
    return null;
  }
  return phoneKey.startsWith("964") ? `+${phoneKey}` : `+964${phoneKey}`;
}

function isBackfillEnabled() {
  return process.env.SIGNUP_AUTH_BACKFILL_ENABLED !== "false";
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function createPhoneAuthProfileBackfillModule({
  admin,
  functions,
  getSignupPromoFields,
  phoneKeyFromPhone,
  waitMs = DISPLAY_NAME_WAIT_MS,
  pollMs = DISPLAY_NAME_POLL_MS,
}) {
  async function resolveDisplayName(uid, initialUser) {
    const fromInitial = String(initialUser.displayName || "").trim();
    if (fromInitial) {
      return fromInitial;
    }

    const deadline = Date.now() + waitMs;
    while (Date.now() < deadline) {
      await sleep(pollMs);
      let authUser;
      try {
        authUser = await admin.auth().getUser(uid);
      } catch (error) {
        if (error.code === "auth/user-not-found") {
          return null;
        }
        throw error;
      }
      const name = String(authUser.displayName || "").trim();
      if (name) {
        return name;
      }
    }
    return null;
  }

  /**
   * @param {import("firebase-admin/auth").UserRecord} user
   */
  async function runPhoneAuthProfileBackfill(user) {
    if (!isBackfillEnabled()) {
      return { skipped: true, reason: "disabled" };
    }

    const phone = phoneFromAuthEmail(user.email);
    if (!phone) {
      return { skipped: true, reason: "not_phone_auth_email" };
    }

    const uid = user.uid;
    const userRef = admin.firestore().collection("users").doc(uid);
    const existing = await userRef.get();
    if (existing.exists && existing.data()) {
      return { skipped: true, reason: "profile_exists" };
    }

    const fullName = await resolveDisplayName(uid, user);
    if (!fullName) {
      const afterWait = await userRef.get();
      if (afterWait.exists && afterWait.data()) {
        return { skipped: true, reason: "profile_exists" };
      }
      functions.logger.info("phoneAuthProfileBackfill deferred; no displayName yet", {
        uid,
        waitMs,
      });
      return { skipped: true, reason: "awaiting_display_name" };
    }

    const profile = {
      phone,
      role: "customer",
      name: fullName,
      age: 18,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      signupProfileBackfillAt: admin.firestore.FieldValue.serverTimestamp(),
    };
    Object.assign(profile, await getSignupPromoFields());

    await userRef.set(profile);

    const phoneKey = phoneKeyFromPhone(phone);
    if (phoneKey) {
      await admin
        .firestore()
        .collection("released_phones")
        .doc(phoneKey)
        .delete()
        .catch(() => {});
    }

    functions.logger.info("phoneAuthProfileBackfill created users profile", {
      uid,
      phoneKey: phoneKey || "",
      hadInitialName: true,
    });

    return { created: true, uid };
  }

  return {
    runPhoneAuthProfileBackfill,
    resolveDisplayName,
    phoneFromAuthEmail,
    isBackfillEnabled,
    createOnPhoneAuthUserCreated: () =>
      functions.auth.user().onCreate(async (user) => {
        try {
          return await runPhoneAuthProfileBackfill(user);
        } catch (error) {
          functions.logger.error("phoneAuthProfileBackfill failed", {
            uid: user.uid,
            message: error?.message,
          });
          return null;
        }
      }),
  };
}

module.exports = {
  createPhoneAuthProfileBackfillModule,
  phoneFromAuthEmail,
  isBackfillEnabled,
  PHONE_AUTH_EMAIL_SUFFIX,
  DISPLAY_NAME_WAIT_MS,
  DISPLAY_NAME_POLL_MS,
};