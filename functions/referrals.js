const { createHash, randomBytes } = require("node:crypto");
const { summarizeRewards } = require("./referral_reporting");
const {
  DEFAULT_CONFIG, ID, MAX_IQD, normalizeConfig, withinAreas, budgetPeriods,
  discountFor, budgetFits, millis, integer, qualifyingRide,
} = require("./referral_math");

const VERSION = 1;
const DAY_MS = 86400000;
const scheme = (value) => createHash("sha256").update(value).digest("hex");
const snapshotData = (snap) => snap.data() || {};
const eligibleCustomer = (data) => data.role === "customer" &&
  data.isBlocked !== true && data.isRemoved !== true;

function createReferralProgramme({ admin, functions, assertAdminPermission, authAdminCallable, clock = Date.now }) {
  const db = () => admin.firestore();
  const fv = admin.firestore.FieldValue;
  const stamp = () => fv.serverTimestamp();
  const time = (ms) => admin.firestore.Timestamp.fromMillis(ms);
  const fail = (code, message) => { throw new functions.https.HttpsError(code, message); };
  const coll = (name) => db().collection(`customerReferral${name}`);
  const configRef = () => coll("Programme").doc("settings");
  const statsRef = () => coll("Programme").doc("stats");
  const memberRef = (uid) => coll("Members").doc(uid);
  const userRef = (uid) => db().collection("users").doc(uid);
  const rewardRef = (uid, rewardId) => memberRef(uid).collection("rewards").doc(rewardId);
  const participationRef = (uid) => coll("Invites").doc(uid);
  const budgetRef = (period) => coll("Budgets").doc(period);
  const bookingRef = (rideId) => coll("Bookings").doc(rideId);
  const activityRef = (id) => coll("Transactions").doc(id);
  const recordArea = (tx, districtId, subDistrictId, counters) => {
    if (!districtId || !subDistrictId) return;
    const ref = coll("AreaStats").doc(scheme(`${districtId}/${subDistrictId}`));
    tx.set(ref, { districtId, subDistrictId, ...counters }, { merge: true });
  };
  const readConfig = (doc) => snapshotData(doc).config || DEFAULT_CONFIG;
  const authCallable = authAdminCallable || functions.https.onCall;

  function uidOf(context) {
    if (!context.auth?.uid) fail("unauthenticated", "Sign in required.");
    return context.auth.uid;
  }

  function requireCustomer(user) {
    if (!eligibleCustomer(user)) fail("permission-denied", "referral_customer_ineligible");
  }

  function showReward(doc, now) {
    const data = snapshotData(doc);
    const expiresAt = millis(data.expiresAt);
    const remainingRides = data.remainingRides;
    return {
      id: doc.id,
      status: remainingRides === 0 ? "consumed" : expiresAt <= now ? "expired" : "active",
      remainingRides,
      reservedRides: data.reservedRides || 0,
      expiresAt: new Date(expiresAt).toISOString(),
      type: data.terms.type,
      value: data.terms.value,
      maxDiscountIqd: data.terms.maxDiscountIqd,
      discountedRides: data.terms.discountedRides,
    };
  }

  async function getIdentity(uid) {
    let account;
    try {
      account = await admin.auth().getUser(uid);
    } catch (error) {
      if (error.code !== "auth/user-not-found") throw error;
      fail("permission-denied", "referral_identity_unavailable");
    }
    // The deployed signup uses a phone-derived Auth email; profile phone is client writable.
    // The email proves ownership of the Auth account, not possession of the phone number.
    const emailPhone = /^(9647\d{9})@hello-tiktok\.app$/i.exec(account.email || "")?.[1];
    const verifiedPhone = /^\+(9647\d{9})$/.exec(account.phoneNumber || "")?.[1];
    if (account.disabled || (emailPhone && verifiedPhone && emailPhone !== verifiedPhone) ||
        (!emailPhone && !verifiedPhone)) fail("permission-denied", "referral_identity_unavailable");
    return {
      key: scheme(`iraqi-phone:${verifiedPhone || emailPhone}`),
      createdAt: Date.parse(account.metadata.creationTime),
    };
  }

  function checkIdentityBinding(snap, uid) {
    if (snap.exists && snapshotData(snap).uid !== uid) {
      fail("already-exists", "referral_identity_already_used");
    }
  }

  async function hasDriverApproval(tx, driver, latestAt = clock()) {
    if (!driver?.exists || driver.id.startsWith("fake_")) return false;
    // The existing rules allow initial self-creation of driver profiles.
    // For referral money, require evidence of a server-audited admin approval.
    const records = await tx.get(db().collection("adminAuditLogs").where("entityId", "==", driver.id));
    const createdAt = millis(driver.createTime);
    return records.docs.some((doc) => {
      const event = snapshotData(doc);
      const approvedAt = millis(event.createdAt);
      return event.entityType === "driver" &&
        (event.action === "driver.approved" || event.action === "driver.created") &&
        approvedAt > 0 && approvedAt >= createdAt && approvedAt <= latestAt;
    });
  }

  async function issueCode(uid) {
    const identity = await getIdentity(uid);
    for (let attempt = 0; attempt < 4; attempt++) {
      const code = randomBytes(6).toString("hex").toUpperCase();
      const result = await db().runTransaction(async (tx) => {
        const codeRef = coll("Codes").doc(code);
        const identityRef = coll("Identities").doc(identity.key);
        const [settings, user, member, candidate, bound] = await Promise.all([
          tx.get(configRef()), tx.get(userRef(uid)), tx.get(memberRef(uid)),
          tx.get(codeRef), tx.get(identityRef),
        ]);
        if (!readConfig(settings).enabled) return "";
        requireCustomer(snapshotData(user));
        checkIdentityBinding(bound, uid);
        const existing = snapshotData(member);
        if (existing.code) {
          if (existing.identityKey !== identity.key) fail("permission-denied", "referral_identity_changed");
          return existing.code;
        }
        if (candidate.exists) return null;
        tx.create(codeRef, { uid, identityKey: identity.key });
        tx.set(memberRef(uid), { code, identityKey: identity.key }, { merge: true });
        if (!bound.exists) tx.create(identityRef, { uid, createdAt: stamp() });
        return code;
      });
      if (result !== null) return result;
    }
    fail("aborted", "referral_code_retry");
  }

  const getReferralDashboard = authCallable(async (_, context) => {
    const uid = uidOf(context);
    const [settings, user, member, rewards, invite] = await Promise.all([
      configRef().get(), userRef(uid).get(), memberRef(uid).get(),
      memberRef(uid).collection("rewards").get(), participationRef(uid).get(),
    ]);
    requireCustomer(snapshotData(user));
    const enabled = readConfig(settings).enabled;
    const data = snapshotData(member);
    const ownInvite = snapshotData(invite);
    const now = clock();
    return {
      enabled,
      code: data.code || (enabled ? await issueCode(uid) : ""),
      invitedCount: data.invitedCount || 0,
      pendingCount: data.pendingCount || 0,
      successfulCount: data.successfulCount || 0,
      rewards: rewards.docs.map((doc) => showReward(doc, now)),
      signupReferral: invite.exists ? {
        status: ownInvite.status,
        completedRides: ownInvite.completedRides,
        requiredCompletedRides: ownInvite.requiredCompletedRides,
      } : null,
    };
  });

  const registerReferral = authCallable(async (data, context) => {
    const uid = uidOf(context);
    const code = typeof data?.code === "string" ? data.code.trim().toUpperCase() : "";
    if (!/^[0-9A-F]{12}$/.test(code)) fail("invalid-argument", "referral_invalid_code");
    const [settings, lookup, ownInvite] = await Promise.all([
      configRef().get(), coll("Codes").doc(code).get(), participationRef(uid).get(),
    ]);
    if (ownInvite.exists && ownInvite.get("code") === code) return { ok: true, status: ownInvite.get("status") };
    if (!readConfig(settings).enabled) fail("failed-precondition", "referral_disabled");
    if (ownInvite.exists) fail("already-exists", "referral_already_registered");
    const { uid: referrerId, identityKey: referrerKey } = snapshotData(lookup);
    if (!referrerId) fail("not-found", "referral_invalid_code");
    if (referrerId === uid) fail("failed-precondition", "referral_self");
    const [identity, referrer] = await Promise.all([getIdentity(uid), getIdentity(referrerId)]);
    if (identity.key === referrer.key) fail("failed-precondition", "referral_self");
    if (referrer.key !== referrerKey) fail("permission-denied", "referral_identity_changed");
    // Invites must point to a pre-existing account, ruling out referral rings.
    if (!(referrer.createdAt < identity.createdAt)) fail("failed-precondition", "referral_referrer_not_established");
    const identityRef = coll("Identities").doc(identity.key);
    return db().runTransaction(async (tx) => {
      const [freshConfig, freshInvite, customer, inviter, bound, history, member, reverseInvite] = await Promise.all([
        tx.get(configRef()), tx.get(participationRef(uid)), tx.get(userRef(uid)), tx.get(userRef(referrerId)),
        tx.get(identityRef), tx.get(db().collection("rides").where("customerId", "==", uid).limit(1)),
        tx.get(memberRef(referrerId)), tx.get(participationRef(referrerId)),
      ]);
      if (freshInvite.exists) {
        if (freshInvite.get("code") === code) return { ok: true, status: freshInvite.get("status") };
        fail("already-exists", "referral_already_registered");
      }
      const config = readConfig(freshConfig);
      if (!config.enabled) fail("failed-precondition", "referral_disabled");
      const user = snapshotData(customer);
      requireCustomer(user);
      requireCustomer(snapshotData(inviter));
      checkIdentityBinding(bound, uid);
      // Only a new account without an earlier booking or legacy reward can enter.
      const now = clock();
      if (!Number.isFinite(identity.createdAt) || identity.createdAt > now ||
          now - identity.createdAt > DAY_MS || !history.empty ||
          Number(user.completedRidesCount) > 0 || user.referralAppliedAt) {
        fail("failed-precondition", "referral_signup_only");
      }
      if (reverseInvite.exists && reverseInvite.get("referrerId") === uid) {
        fail("failed-precondition", "referral_reciprocal");
      }
      const counters = snapshotData(member);
      if ((counters.successfulCount || 0) >= config.maxRewardedReferrals) {
        fail("resource-exhausted", "referral_referrer_limit");
      }
      if (!bound.exists) tx.create(identityRef, { uid, createdAt: stamp() });
      tx.create(participationRef(uid), {
        code, referrerId, status: "pending", completedRides: 0,
        requiredCompletedRides: config.requiredCompletedRides,
        eligibleDistrictIds: config.eligibleDistrictIds,
        eligibleSubDistrictIds: config.eligibleSubDistrictIds,
        createdAt: stamp(),
      });
      const increments = { invitedCount: fv.increment(1), pendingCount: fv.increment(1) };
      tx.set(memberRef(referrerId), increments, { merge: true });
      tx.set(statsRef(), increments, { merge: true });
      return { ok: true, status: "pending" };
    });
  });

  async function earnForRide(rideId, customerId) {
    if (!customerId) return;
    // Off by default; keep Firestore transaction traffic off the ordinary completion path.
    const pending = await participationRef(customerId).get();
    if (pending.get("status") !== "pending") return;
    const rideRef = db().collection("rides").doc(rideId);
    await db().runTransaction(async (tx) => {
      const creditRef = coll("QualifyingRides").doc(rideId);
      const [settings, invite, rideDoc, credit] = await Promise.all([
        tx.get(configRef()), tx.get(participationRef(customerId)), tx.get(rideRef), tx.get(creditRef),
      ]);
      const config = readConfig(settings);
      const ride = snapshotData(rideDoc);
      const claim = snapshotData(invite);
      if (!config.enabled || credit.exists || claim.status !== "pending" ||
          ride.customerId !== customerId || !ride.driverId) return;
      const [customer, inviter, driver, member] = await Promise.all([
        tx.get(userRef(customerId)), tx.get(userRef(claim.referrerId)),
        tx.get(db().collection("drivers").doc(ride.driverId)), tx.get(memberRef(claim.referrerId)),
      ]);
      const completedAt = millis(ride.completedAt);
      if (!eligibleCustomer(snapshotData(customer)) || !eligibleCustomer(snapshotData(inviter)) ||
          snapshotData(customer).referralAppliedAt ||
          !qualifyingRide(ride, driver.data(), claim, completedAt, millis(settings.get("enabledAt"))) ||
          !await hasDriverApproval(tx, driver, millis(ride.startedAt))) return;
      const completedRides = claim.completedRides + 1;
      tx.create(creditRef, { customerId, createdAt: stamp() });
      if (completedRides < claim.requiredCompletedRides) {
        tx.update(invite.ref, { completedRides });
        return;
      }
      const capped = (member.get("successfulCount") || 0) >= config.maxRewardedReferrals;
      const status = capped ? "capped" : "earned";
      tx.update(invite.ref, { completedRides, status, resolvedAt: stamp() });
      const counts = {
        pendingCount: fv.increment(-1),
        ...(capped ? { cappedCount: fv.increment(1) } : { successfulCount: fv.increment(1) }),
      };
      tx.set(member.ref, counts, { merge: true });
      tx.set(statsRef(), counts, { merge: true });
      if (capped) return;
      const now = clock();
      for (const [side, uid, terms] of [
        ["referred", customerId, config.referredReward],
        ["referrer", claim.referrerId, config.referrerReward],
      ]) {
        tx.create(rewardRef(uid, `${customerId}_${side}`), {
          terms, remainingRides: terms.discountedRides, reservedRides: 0,
          eligibleDistrictIds: config.eligibleDistrictIds,
          eligibleSubDistrictIds: config.eligibleSubDistrictIds,
          earnedAt: stamp(), expiresAt: time(now + terms.validDays * DAY_MS),
        });
      }
      recordArea(tx, ride.districtId, ride.subDistrictId, { successfulReferrals: fv.increment(1) });
      tx.create(activityRef(`earned_${customerId}`), {
        type: "earned", rideId, districtId: ride.districtId || "",
        subDistrictId: ride.subDistrictId || "", createdAt: stamp(),
      });
    });
  }

  function readBudget(now, get) {
    return Promise.all(Object.entries(budgetPeriods(new Date(now))).map(async ([key, period]) => ({
      ...snapshotData(await get(budgetRef(period))), key, period,
    })));
  }

  function rewardDiscount(reward, now, original, districtId, subDistrictId) {
    return reward.terms && millis(reward.expiresAt) > now &&
      reward.remainingRides > (reward.reservedRides || 0) &&
      withinAreas(reward, districtId, subDistrictId) ? discountFor(reward.terms, original) : 0;
  }

  const quoteReferralDiscount = functions.https.onCall(async (data, context) => {
    const uid = uidOf(context);
    const { originalFareIqd, districtId = "", subDistrictId = "" } = data || {};
    if (!Number.isSafeInteger(originalFareIqd) || originalFareIqd < 1 || originalFareIqd > MAX_IQD ||
        [districtId, subDistrictId].some((id) => id !== "" && (typeof id !== "string" || !ID.test(id)))) {
      fail("invalid-argument", "referral_invalid_quote");
    }
    const now = clock();
    const [configDoc, customer] = await Promise.all([configRef().get(), userRef(uid).get()]);
    const user = snapshotData(customer);
    requireCustomer(user);
    const config = readConfig(configDoc);
    const empty = { originalFareIqd, discountIqd: 0, finalFareIqd: originalFareIqd };
    if (!config.enabled || Number(user.loyaltyFreeRidesRemaining) > 0) return empty;
    const [rewards, budgets] = await Promise.all([
      memberRef(uid).collection("rewards").get(), readBudget(now, (ref) => ref.get()),
    ]);
    const best = rewards.docs.map((doc) => {
      const reward = snapshotData(doc);
      return {
        id: doc.id, expiry: millis(reward.expiresAt),
        discount: rewardDiscount(reward, now, originalFareIqd, districtId, subDistrictId),
      };
    }).filter((item) => item.discount > 0 && budgetFits(config, budgets, item.discount))
      .sort((a, b) => b.discount - a.discount || a.expiry - b.expiry || a.id.localeCompare(b.id))[0];
    return best ? {
      rewardId: best.id, originalFareIqd, discountIqd: best.discount,
      finalFareIqd: originalFareIqd - best.discount,
    } : empty;
  });

  async function readReservation(tx, { rideId, customerId, rewardId, districtId, subDistrictId,
    originalFareIqd, fareAmountIqd, fingerprint }) {
    const now = clock();
    const reward = rewardRef(customerId, rewardId);
    const [settings, customer, grant, budgets] = await Promise.all([
      tx.get(configRef()), tx.get(userRef(customerId)), tx.get(reward),
      readBudget(now, (ref) => tx.get(ref)),
    ]);
    const config = readConfig(settings);
    if (!config.enabled) fail("failed-precondition", "referral_disabled");
    requireCustomer(snapshotData(customer));
    if (Number(customer.get("loyaltyFreeRidesRemaining")) > 0) {
      fail("failed-precondition", "referral_cannot_stack");
    }
    const discountIqd = rewardDiscount(snapshotData(grant), now, originalFareIqd, districtId, subDistrictId);
    if (!discountIqd) fail("failed-precondition", "referral_reward_unavailable");
    if (fareAmountIqd !== originalFareIqd - discountIqd) fail("failed-precondition", "referral_quote_changed");
    if (!budgetFits(config, budgets, discountIqd)) fail("resource-exhausted", "referral_budget_exhausted");
    const booking = {
      customerId, rewardId, originalFareIqd, fareAmountIqd, discountIqd, fingerprint, districtId, subDistrictId,
      state: "reserved", periods: budgets.map(({ period }) => period), createdAt: stamp(),
    };
    return {
      discountIqd, lastRideRequestAt: millis(customer.get("lastRideRequestAt")),
      write() {
        tx.create(bookingRef(rideId), booking);
        tx.update(reward, { reservedRides: fv.increment(1) });
        for (const { period } of budgets) {
          tx.set(budgetRef(period), { reservedIqd: fv.increment(discountIqd) }, { merge: true });
        }
        tx.set(statsRef(), { currentReservedIqd: fv.increment(discountIqd) }, { merge: true });
        tx.create(activityRef(`reserved_${rideId}`), {
          type: "reserved", rideId, rewardId, districtId, subDistrictId,
          originalFareIqd, customerPaymentIqd: fareAmountIqd, discountIqd, createdAt: stamp(),
        });
      },
    };
  }

  async function readTransition(tx, rideId, target, { strict = false } = {}) {
    const ref = bookingRef(rideId);
    const booking = snapshotData(await tx.get(ref));
    if (booking.state !== "reserved") {
      if (strict) fail("failed-precondition", "referral_reservation_missing");
      return null;
    }
    const { customerId, rewardId, discountIqd, periods } = booking;
    const reward = rewardRef(customerId, rewardId);
    const [grant, ...budgets] = await Promise.all([
      tx.get(reward), ...periods.map((period) => tx.get(budgetRef(period))),
    ]);
    if (!(grant.get("reservedRides") >= 1 && grant.get("remainingRides") >= 1) ||
        budgets.some((bucket) => !(bucket.get("reservedIqd") >= discountIqd))) {
      fail("internal", "referral_accounting_inconsistent");
    }
    const spend = target === "redeemed";
    return {
      booking,
      write(financial) {
        if (spend && (!financial || financial.compensationIqd !== discountIqd)) {
          fail("internal", "referral_accounting_inconsistent");
        }
        tx.update(ref, { state: target, resolvedAt: stamp() });
        tx.update(reward, {
          reservedRides: fv.increment(-1),
          ...(spend ? { remainingRides: fv.increment(-1) } : {}),
        });
        for (const period of periods) {
          tx.update(budgetRef(period), {
            reservedIqd: fv.increment(-discountIqd),
            ...(spend ? { spentIqd: fv.increment(discountIqd) } : {}),
          });
        }
        tx.set(statsRef(), {
          currentReservedIqd: fv.increment(-discountIqd),
          ...(spend ? {
            totalDiscountsIqd: fv.increment(discountIqd),
            totalDriverCompensationIqd: fv.increment(financial.compensationIqd),
          } : {}),
        }, { merge: true });
        if (spend) recordArea(tx, booking.districtId, booking.subDistrictId, {
          redeemedRides: fv.increment(1), totalDiscountsIqd: fv.increment(discountIqd),
          totalDriverCompensationIqd: fv.increment(financial.compensationIqd),
        });
        tx.create(activityRef(`${target}_${rideId}`), {
          type: target, rideId, rewardId, discountIqd,
          districtId: booking.districtId || "", subDistrictId: booking.subDistrictId || "",
          originalFareIqd: booking.originalFareIqd, customerPaymentIqd: booking.fareAmountIqd,
          ...financial, createdAt: stamp(),
        });
      },
    };
  }

  async function releaseCancelledOrDeleted(rideId) {
    await db().runTransaction(async (tx) => {
      const ride = await tx.get(db().collection("rides").doc(rideId));
      if (ride.exists && ride.get("status") !== "cancelled") return;
      const release = await readTransition(tx, rideId, "released");
      if (release) {
        release.write();
        if (ride.exists) tx.update(ride.ref, { referralSettlement: "released" });
      }
    });
  }

  async function programmeView({ afterId, includeLiabilities = true } = {}) {
    const now = clock();
    const journal = coll("Transactions");
    const after = afterId ? await journal.doc(afterId).get() : null;
    if (after && !after.exists) fail("invalid-argument", "referral_invalid_report_cursor");
    let history = journal.orderBy("createdAt", "desc");
    if (after) history = history.startAfter(after);
    const [settings, totals, budgets, transactions, areas, grants] = await Promise.all([
      configRef().get(), statsRef().get(), readBudget(now, (ref) => ref.get()),
      history.limit(51).get(), coll("AreaStats").get(),
      includeLiabilities ? db().collectionGroup("rewards")
        .select("terms", "remainingRides", "reservedRides", "expiresAt").get() : null,
    ]);
    const config = readConfig(settings);
    const counters = snapshotData(totals);
    const list = transactions.docs.slice(0, 50);
    return {
      config,
      stats: {
        totals: {
          invitedCount: 0, pendingCount: 0, successfulCount: 0, cappedCount: 0,
          totalDiscountsIqd: 0, totalDriverCompensationIqd: 0, ...counters,
          registeredCount: counters.invitedCount || 0,
        },
        liabilities: grants ? summarizeRewards(
          grants.docs
            .filter((doc) => doc.ref.parent.parent?.parent.id === "customerReferralMembers")
            .map((doc) => doc.data()),
          now, counters.currentReservedIqd || 0,
        ) : null,
        serviceAreas: areas.docs.map((doc) => doc.data()),
        budgets: budgets.map(({ key, period, reservedIqd = 0, spentIqd = 0 }) => {
          const limitIqd = config[key];
          return {
            key, period, reservedIqd, spentIqd, limitIqd,
            availableIqd: limitIqd === null ? null : Math.max(0, limitIqd - reservedIqd - spentIqd),
          };
        }),
      },
      transactions: list.map((doc) => {
        const { createdAt, ...data } = doc.data();
        return { id: doc.id, ...data, createdAt: new Date(millis(createdAt)).toISOString() };
      }),
      nextTransactionId: transactions.docs.length > list.length ? list.at(-1).id : null,
    };
  }

  const adminGetReferralProgramme = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "rewards");
    const afterId = data?.afterId;
    if (afterId !== undefined && (typeof afterId !== "string" || !ID.test(afterId))) {
      fail("invalid-argument", "referral_invalid_report_cursor");
    }
    return programmeView({ afterId, includeLiabilities: !afterId });
  });

  const adminSaveReferralProgramme = functions.https.onCall(async (data, context) => {
    await assertAdminPermission(context, "rewards");
    if (!data || (data.previewOnly !== undefined && typeof data.previewOnly !== "boolean")) {
      fail("invalid-argument", "referral_invalid_config");
    }
    const auditRef = coll("Transactions").doc();
    const config = await db().runTransaction(async (tx) => {
      const settings = await tx.get(configRef());
      const previous = readConfig(settings);
      let config;
      try {
        config = normalizeConfig(data.config, previous);
      } catch (error) {
        fail("invalid-argument", `referral_invalid_config:${error.message}`);
      }
      if (data.previewOnly !== true) {
        tx.set(configRef(), {
          config, updatedAt: stamp(), updatedBy: context.auth.uid,
          ...(config.enabled && !previous.enabled ? { enabledAt: stamp() } : {}),
        }, { merge: true });
        tx.create(auditRef, { type: "config_saved", createdAt: stamp(), adminUid: context.auth.uid });
      }
      return config;
    });
    const view = await programmeView({ includeLiabilities: false });
    return {
      ...view, config,
      ...(data.previewOnly === true ? { preview: {
        sampleFareIqd: 3000,
        referrerDiscountIqd: discountFor(config.referrerReward, 3000),
        referredDiscountIqd: discountFor(config.referredReward, 3000),
        projectedAwardCostIqd: discountFor(config.referrerReward, 3000) * config.referrerReward.discountedRides +
          discountFor(config.referredReward, 3000) * config.referredReward.discountedRides,
        budgets: view.stats.budgets.map((bucket) => ({
          ...bucket, limitIqd: config[bucket.key],
          availableIqd: config[bucket.key] === null ? null :
            Math.max(0, config[bucket.key] - bucket.reservedIqd - bucket.spentIqd),
        })),
      } } : {}),
    };
  });

  return {
    getReferralDashboard, registerReferral, quoteReferralDiscount, adminGetReferralProgramme,
    adminSaveReferralProgramme, earnForRide, releaseCancelledOrDeleted, readReservation, readTransition, bookingRef,
    hasDriverApproval,
  };
}

function bookingKey(uid, requestId) {
  return `ref_${scheme(JSON.stringify([uid, requestId]))}`;
}

function bookingFingerprint(fields) {
  return scheme(JSON.stringify(fields));
}

function parseReferralFare(data) {
  if (typeof data.referralRewardId !== "string" || !ID.test(data.referralRewardId) ||
      typeof data.requestId !== "string" || !ID.test(data.requestId)) throw new TypeError("referral_invalid_booking");
  integer(data.originalFareIqd, "originalFareIqd", 1, MAX_IQD);
  integer(data.fareAmountIqd, "fareAmountIqd", 0, data.originalFareIqd - 1);
}

module.exports = { createReferralProgramme, VERSION, bookingKey, bookingFingerprint, parseReferralFare };
