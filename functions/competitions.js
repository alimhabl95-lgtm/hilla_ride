/**
 * Customer and driver ride competitions.
 * Counts completed paid rides only. Driver prizes are credited to the
 * withdrawable wallet after approval. Customer prizes are never credited
 * to a wallet. Commission, welcome credit, and free rides are not changed.
 */

const {
  PERIODS,
  areaMatches,
  budgetSnapshot,
  canActivate,
  creditDecision,
  selectWinners,
} = require("./competition_logic");

function createCompetitionsModule({
  admin,
  functions,
  assertAdminPermissionAny,
  sendToToken,
  applyWalletDelta,
}) {
  const db = () => admin.firestore();
  const adminPermissions = ["rewards", "notifications", "appSettings"];

  function payloadOf(data) {
    if (data && data.data && typeof data.data === "object" && !Array.isArray(data.data)) {
      return data.data;
    }
    return data || {};
  }

  function isPaidComplete(ride) {
    if (!ride) return false;
    const fare = Math.trunc(Number(ride.fareAmountIqd) || 0);
    const promo = String(ride.promoCode || "").trim().toUpperCase();
    return (
      ride.status === "completed" &&
      ride.cashCollectedByDriver === true &&
      ride.earningsApplied === true &&
      fare > 0 &&
      ride.loyaltyFreeRide !== true &&
      promo !== "LOYALTY"
    );
  }

  function millisOf(value) {
    if (!value) return 0;
    if (typeof value.toDate === "function") return value.toDate().getTime();
    const n = Number(value);
    return Number.isFinite(n) ? n : 0;
  }

  async function resolveArea(subDistrictId, districtId) {
    let provinceId = "";
    let district = String(districtId || "").trim();
    const sub = String(subDistrictId || "").trim();
    const names = {
      provinceNameAr: "",
      provinceNameEn: "",
      districtNameAr: "",
      districtNameEn: "",
      subNameAr: "",
      subNameEn: "",
    };
    if (sub) {
      const snap = await db().collection("serviceSubDistricts").doc(sub).get();
      if (snap.exists) {
        const data = snap.data() || {};
        provinceId = String(data.provinceId || "").trim();
        if (!district) district = String(data.districtId || "").trim();
        names.subNameAr = String(data.nameAr || "");
        names.subNameEn = String(data.nameEn || "");
      }
    }
    if (district) {
      const snap = await db().collection("serviceDistricts").doc(district).get();
      if (snap.exists) {
        const data = snap.data() || {};
        if (!provinceId) provinceId = String(data.provinceId || "").trim();
        names.districtNameAr = String(data.nameAr || "");
        names.districtNameEn = String(data.nameEn || "");
      }
    }
    if (provinceId) {
      const snap = await db().collection("serviceProvinces").doc(provinceId).get();
      if (snap.exists) {
        const data = snap.data() || {};
        names.provinceNameAr = String(data.nameAr || "");
        names.provinceNameEn = String(data.nameEn || "");
      }
    }
    return { provinceId, districtId: district, subDistrictId: sub, ...names };
  }

  async function creditAudience({ rideId, ride, audience, user, area, competitions }) {
    const completedAt = millisOf(ride.completedAt) || Date.now();
    const matches = competitions
      .filter((comp) => {
        if (String(comp.audience) !== audience) return false;
        if (String(comp.status) !== "active") return false;
        const start = millisOf(comp.startsAt);
        const end = millisOf(comp.endsAt);
        if (!start || !end || completedAt < start || completedAt > end) return false;
        return areaMatches(comp, area);
      })
      .sort((a, b) => millisOf(a.startsAt) - millisOf(b.startsAt));
    const competition = matches[0];
    if (!competition) return "";

    const creditRef = db().collection("competitionRideCredits").doc(`${rideId}_${audience}`);
    const entryRef = db()
      .collection("competitions")
      .doc(competition.id)
      .collection("entries")
      .doc(user.userId);
    const rideRef = entryRef.collection("rides").doc(rideId);

    await db().runTransaction(async (tx) => {
      const credit = await tx.get(creditRef);
      const existingRide = await tx.get(rideRef);
      const entry = await tx.get(entryRef);
      if (credit.exists || existingRide.exists) return;
      const prev = entry.exists ? entry.data() || {} : {};
      const count = Math.trunc(Number(prev.paidRideCount) || 0) + 1;
      tx.set(creditRef, {
        rideId,
        audience,
        competitionId: competition.id,
        userId: user.userId,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      tx.set(rideRef, {
        fareAmountIqd: Math.trunc(Number(ride.fareAmountIqd) || 0),
        pickupLabel: String(ride.pickupLabel || ""),
        destinationLabel: String(ride.destinationLabel || ""),
        completedAt: ride.completedAt || admin.firestore.FieldValue.serverTimestamp(),
        counterpartId:
          audience === "driver"
            ? String(ride.customerId || "")
            : String(ride.driverId || ""),
      });
      tx.set(
        entryRef,
        {
          userId: user.userId,
          name: user.name,
          phone: user.phone,
          provinceId: area.provinceId,
          districtId: area.districtId,
          subDistrictId: area.subDistrictId,
          provinceNameAr: area.provinceNameAr || "",
          provinceNameEn: area.provinceNameEn || "",
          districtNameAr: area.districtNameAr || "",
          districtNameEn: area.districtNameEn || "",
          subNameAr: area.subNameAr || "",
          subNameEn: area.subNameEn || "",
          paidRideCount: count,
          paymentStatus: prev.paymentStatus || "none",
          provisional: prev.provisional === true,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
    });
    return competition.id;
  }

  const onCompetitionRideCredit = functions.firestore
    .document("rides/{rideId}")
    .onUpdate(async (change, context) => {
      const before = change.before.data() || {};
      const after = change.after.data() || {};
      if (!isPaidComplete(after) || isPaidComplete(before)) return null;

      const acceptedAt = millisOf(after.acceptedAt);
      const completedAt = millisOf(after.completedAt);
      if (acceptedAt && completedAt && completedAt - acceptedAt < 60 * 1000) {
        functions.logger.info("competition ride skipped as too short", {
          rideId: context.params.rideId,
        });
        return null;
      }

      const driverId = String(after.driverId || "").trim();
      const customerId = String(after.customerId || "").trim();
      if (!driverId || !customerId || driverId === customerId) return null;

      const [driverSnap, customerSnap, competitionsSnap] = await Promise.all([
        db().collection("drivers").doc(driverId).get(),
        db().collection("users").doc(customerId).get(),
        db().collection("competitions").where("status", "==", "active").limit(20).get(),
      ]);
      const competitions = competitionsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      if (!competitions.length) return null;

      const driver = driverSnap.exists ? driverSnap.data() || {} : {};
      const customer = customerSnap.exists ? customerSnap.data() || {} : {};
      if (driver.isFakeDriver === true) return null;

      const rideArea = await resolveArea(after.subDistrictId, after.districtId);
      const driverArea = await resolveArea(
        driver.assignedSubDistrictId,
        driver.assignedDistrictId,
      );

      const touched = new Set();
      if (customer.isBlocked !== true && String(customer.role || "customer") !== "driver") {
        const competitionId = await creditAudience({
          rideId: context.params.rideId,
          ride: after,
          audience: "customer",
          user: {
            userId: customerId,
            name: String(customer.name || after.customerName || "").trim(),
            phone: String(customer.phone || "").trim(),
          },
          area: rideArea,
          competitions,
        });
        if (competitionId) touched.add(competitionId);
      }

      if (
        driverSnap.exists &&
        driver.isBlocked !== true &&
        driver.isRemoved !== true &&
        driver.approvalStatus === "approved"
      ) {
        const competitionId = await creditAudience({
          rideId: context.params.rideId,
          ride: after,
          audience: "driver",
          user: {
            userId: driverId,
            name: String(driver.name || "").trim(),
            phone: String(driver.phone || "").trim(),
          },
          area: driverArea,
          competitions,
        });
        if (competitionId) touched.add(competitionId);
      }
      for (const competitionId of touched) {
        await refreshRanks(db().collection("competitions").doc(competitionId));
      }
      return null;
    });

  async function refreshRanks(compRef) {
    const snap = await compRef.get();
    if (!snap.exists) return;
    const comp = snap.data() || {};
    if (comp.status !== "active") return;
    const minRides = Math.max(1, Math.trunc(Number(comp.minCompletedPaidRides) || 1));
    const entries = await compRef.collection("entries").get();
    const rows = entries.docs
      .map((doc) => ({
        ref: doc.ref,
        count: Math.trunc(Number(doc.data().paidRideCount) || 0),
        updated: millisOf(doc.data().updatedAt),
      }))
      .sort((a, b) => b.count - a.count || a.updated - b.updated);
    const batch = db().batch();
    rows.forEach((row, index) => {
      batch.set(
        row.ref,
        { rank: index + 1, eligible: row.count >= minRides },
        { merge: true },
      );
    });
    batch.set(
      compRef,
      { participantCount: rows.length },
      { merge: true },
    );
    if (rows.length) await batch.commit();
  }

  async function writeBudget(compRef, status) {
    const snap = await compRef.get();
    if (!snap.exists) return;
    const comp = snap.data() || {};
    const entries = await compRef.collection("entries").get();
    const snapshot = budgetSnapshot({
      maxBudgetIqd: comp.maxBudgetIqd,
      prizeAmountsIqd: comp.prizeAmountsIqd,
      status: status || comp.status,
      entries: entries.docs.map((doc) => doc.data() || {}),
    });
    await compRef.set(snapshot, { merge: true });
  }

  async function rankCompetition(compRef) {
    const snap = await compRef.get();
    if (!snap.exists) return { ok: false };
    const comp = snap.data() || {};
    if (comp.status !== "active") return { ok: true, skipped: true };
    const entries = await compRef.collection("entries").get();
    const mapped = entries.docs.map((doc) => ({
      userId: doc.id,
      ref: doc.ref,
      paidRideCount: doc.data().paidRideCount,
      updatedAt: millisOf(doc.data().updatedAt),
    }));
    const result = selectWinners(mapped, comp);
    const winnerIds = new Set(result.winners.map((winner) => winner.userId));
    const batch = db().batch();
    mapped
      .sort((a, b) => b.paidRideCount - a.paidRideCount || a.updatedAt - b.updatedAt)
      .forEach((entry, index) => {
        const winner = result.winners.find((item) => item.userId === entry.userId);
        batch.set(
          entry.ref,
          winner
            ? {
                provisional: true,
                rank: winner.rank,
                prizeIqd: winner.prizeIqd,
                paymentStatus: "pending",
                rewardStatus: "pending_approval",
                eligible: true,
              }
            : {
                provisional: false,
                rank: index + 1,
                prizeIqd: 0,
                rewardStatus: winnerIds.has(entry.userId) ? "pending_approval" : "none",
                eligible: entry.paidRideCount >= (Number(comp.minCompletedPaidRides) || 1),
              },
          { merge: true },
        );
      });
    const budget = budgetSnapshot({
      maxBudgetIqd: comp.maxBudgetIqd,
      prizeAmountsIqd: comp.prizeAmountsIqd,
      status: "pending_approval",
      entries: result.winners.map((winner) => ({
        rewardStatus: "pending_approval",
        prizeIqd: winner.prizeIqd,
      })),
    });
    batch.set(
      compRef,
      {
        ...budget,
        status: "pending_approval",
        visible: true,
        audienceKey: `${comp.audience}_visible`,
        provisionalWinnerCount: result.winners.length,
        provisionalPrizeTotalIqd: result.spent,
        participantCount: mapped.length,
        endedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    await batch.commit();
    return { ok: true, winners: result.winners.length, spent: result.spent };
  }

  const closeEndedCompetitions = functions.pubsub
    .schedule("every 15 minutes")
    .onRun(async () => {
      const snap = await db().collection("competitions").where("status", "==", "active").get();
      const now = Date.now();
      for (const doc of snap.docs) {
        const end = millisOf(doc.data().endsAt);
        try {
          if (!end || end > now) {
            await refreshRanks(doc.ref);
            continue;
          }
          await rankCompetition(doc.ref);
        } catch (error) {
          functions.logger.warn("closeEndedCompetitions failed", {
            id: doc.id,
            message: error.message,
          });
        }
      }
      return null;
    });

  async function notifyAudience({
    audience,
    title,
    body,
    provinceId,
    districtId,
    subDistrictId,
    announcementId = "",
    competitionId = "",
  }) {
    const tokens = new Set();
    let provinceDistrictIds = null;
    if (audience === "driver" && provinceId && !districtId && !subDistrictId) {
      const districts = await db()
        .collection("serviceDistricts")
        .where("provinceId", "==", provinceId)
        .get();
      provinceDistrictIds = new Set(districts.docs.map((doc) => doc.id));
    }
    if (audience === "driver") {
      const drivers = await db().collection("drivers").get();
      for (const doc of drivers.docs) {
        const driver = doc.data() || {};
        if (driver.isBlocked || driver.isRemoved || driver.isFakeDriver) continue;
        if (driver.approvalStatus !== "approved") continue;
        if (subDistrictId && driver.assignedSubDistrictId !== subDistrictId) continue;
        if (!subDistrictId && districtId && driver.assignedDistrictId !== districtId) continue;
        if (
          provinceDistrictIds &&
          !provinceDistrictIds.has(String(driver.assignedDistrictId || ""))
        ) {
          continue;
        }
        if (driver.fcmToken) tokens.add(driver.fcmToken);
      }
    } else {
      const customers = await db().collection("users").where("role", "==", "customer").get();
      for (const doc of customers.docs) {
        const user = doc.data() || {};
        if (user.isBlocked) continue;
        if (user.fcmToken) tokens.add(user.fcmToken);
      }
    }

    let sent = 0;
    const list = [...tokens].slice(0, 800);
    for (let i = 0; i < list.length; i += 20) {
      const chunk = list.slice(i, i + 20);
      const results = await Promise.all(
        chunk.map((token) =>
          sendToToken(
            token,
            title,
            body,
            {
              type: "admin_broadcast",
              audience: audience === "driver" ? "drivers" : "customers",
              announcementId: String(announcementId || ""),
              competitionId: String(competitionId || ""),
            },
            "default",
          ),
        ),
      );
      sent += results.filter(Boolean).length;
    }
    return sent;
  }

  const saveCompetition = functions
    .runWith({ timeoutSeconds: 300, memory: "512MB" })
    .https.onCall(async (data, context) => {
      await assertAdminPermissionAny(context, adminPermissions);
      const payload = payloadOf(data);
      const audience = String(payload.audience || "").trim();
      const period = String(payload.period || "").trim();
      const titleAr = String(payload.titleAr || "").trim();
      const titleEn = String(payload.titleEn || "").trim();
      const bodyAr = String(payload.bodyAr || "").trim();
      const bodyEn = String(payload.bodyEn || "").trim();
      const winnerCount = Math.trunc(Number(payload.winnerCount) || 0);
      const minCompletedPaidRides = Math.trunc(Number(payload.minCompletedPaidRides) || 0);
      const maxBudgetIqd = Math.trunc(Number(payload.maxBudgetIqd) || 0);
      const prizes = Array.isArray(payload.prizeAmountsIqd)
        ? payload.prizeAmountsIqd.map((n) => Math.trunc(Number(n) || 0))
        : [];
      const startsAt = Number(payload.startsAt);
      const endsAt = Number(payload.endsAt);
      const publish = payload.publish === true;
      const id = String(payload.id || "").trim();

      if (audience !== "customer" && audience !== "driver") {
        throw new functions.https.HttpsError("invalid-argument", "Choose customers or drivers.");
      }
      if (!PERIODS.includes(period)) {
        throw new functions.https.HttpsError("invalid-argument", "Invalid competition period.");
      }
      if (!titleAr || !titleEn) {
        throw new functions.https.HttpsError("invalid-argument", "Arabic and English titles are required.");
      }
      if (![3, 5, 10].includes(winnerCount) && (winnerCount < 1 || winnerCount > 20)) {
        throw new functions.https.HttpsError("invalid-argument", "Winner count must be 3, 5, 10, or 1–20.");
      }
      if (winnerCount < 1 || winnerCount > 20) {
        throw new functions.https.HttpsError("invalid-argument", "Winner count is out of range.");
      }
      if (prizes.length !== winnerCount || prizes.some((n) => n < 0)) {
        throw new functions.https.HttpsError("invalid-argument", "Enter a prize for every winner.");
      }
      if (minCompletedPaidRides < 1) {
        throw new functions.https.HttpsError("invalid-argument", "Minimum completed paid rides is required.");
      }
      if (!canActivate(maxBudgetIqd, prizes)) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Prizes exceed the available budget.",
        );
      }
      if (!Number.isFinite(startsAt) || !Number.isFinite(endsAt) || endsAt <= startsAt) {
        throw new functions.https.HttpsError("invalid-argument", "Competition dates are invalid.");
      }

      const ref = id
        ? db().collection("competitions").doc(id)
        : db().collection("competitions").doc();
      const existing = id ? await ref.get() : null;
      if (existing && existing.exists) {
        const status = String(existing.data().status || "");
        if (status === "pending_approval" || status === "approved") {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "This competition can no longer be edited.",
          );
        }
      }

      const record = {
        audience,
        period,
        titleAr,
        titleEn,
        bodyAr,
        bodyEn,
        winnerCount,
        prizeAmountsIqd: prizes,
        minCompletedPaidRides,
        maxBudgetIqd,
        provinceId: String(payload.provinceId || "").trim(),
        districtId: String(payload.districtId || "").trim(),
        subDistrictId: String(payload.subDistrictId || "").trim(),
        rulesAr: String(payload.rulesAr || "").trim(),
        rulesEn: String(payload.rulesEn || "").trim(),
        startsAt: admin.firestore.Timestamp.fromMillis(startsAt),
        endsAt: admin.firestore.Timestamp.fromMillis(endsAt),
        status: publish ? "active" : "draft",
        visible: publish || (existing && existing.exists && existing.data().visible === true),
        audienceKey: (publish || (existing && existing.exists && existing.data().visible === true))
          ? `${audience}_visible`
          : "",
        ...budgetSnapshot({
          maxBudgetIqd,
          prizeAmountsIqd: prizes,
          status: publish ? "active" : "draft",
          entries: [],
        }),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: context.auth.uid,
      };
      if (!existing || !existing.exists) {
        record.createdAt = admin.firestore.FieldValue.serverTimestamp();
        record.createdBy = context.auth.uid;
      }
      const area = await resolveArea(record.subDistrictId, record.districtId);
      let provinceNameAr = area.provinceNameAr || "";
      let provinceNameEn = area.provinceNameEn || "";
      if (!provinceNameAr && record.provinceId) {
        const provinceSnap = await db().collection("serviceProvinces").doc(record.provinceId).get();
        if (provinceSnap.exists) {
          provinceNameAr = String(provinceSnap.data().nameAr || "");
          provinceNameEn = String(provinceSnap.data().nameEn || "");
        }
      }
      Object.assign(record, {
        provinceNameAr,
        provinceNameEn,
        districtNameAr: area.districtNameAr || "",
        districtNameEn: area.districtNameEn || "",
        subNameAr: area.subNameAr || "",
        subNameEn: area.subNameEn || "",
      });
      await ref.set(record, { merge: true });

      let sent = 0;
      const alreadyAnnounced = existing && existing.exists && existing.data().announced === true;
      if (publish && !alreadyAnnounced) {
        const title = titleAr;
        const body = bodyAr || bodyEn;
        const announcementAudience = audience === "driver" ? "drivers" : "customers";
        const announcementRef = db().collection("announcements").doc();
        await announcementRef.set({
          audience: announcementAudience,
          title,
          body,
          titleAr,
          titleEn,
          bodyAr,
          bodyEn,
          isActive: true,
          showOnDriverDashboard: audience === "driver",
          showAsBanner: audience === "customer",
          startsAt: record.startsAt,
          expiresAt: record.endsAt,
          competitionId: ref.id,
          createdBy: context.auth.uid,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        sent = await notifyAudience({
          audience,
          title,
          body,
          provinceId: record.provinceId,
          districtId: record.districtId,
          subDistrictId: record.subDistrictId,
          announcementId: announcementRef.id,
          competitionId: ref.id,
        });
        await ref.set(
          { announced: true, announcedAt: admin.firestore.FieldValue.serverTimestamp() },
          { merge: true },
        );
      }

      return { ok: true, id: ref.id, sent };
    });

  const closeCompetitionNow = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, adminPermissions);
    const id = String(payloadOf(data).id || "").trim();
    if (!id) {
      throw new functions.https.HttpsError("invalid-argument", "Competition id required.");
    }
    const ref = db().collection("competitions").doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Competition not found.");
    }
    if (String(snap.data().status || "") !== "active") {
      throw new functions.https.HttpsError("failed-precondition", "Competition is not active.");
    }
    await ref.set(
      { endsAt: admin.firestore.Timestamp.fromMillis(Date.now() - 1000) },
      { merge: true },
    );
    return rankCompetition(ref);
  });

  async function notifyWinner(comp, competitionId, userId, title, body) {
    const userSnap = await db().collection("users").doc(userId).get();
    const driverSnap =
      comp.audience === "driver" ? await db().collection("drivers").doc(userId).get() : null;
    const token = (driverSnap && driverSnap.data()?.fcmToken) || userSnap.data()?.fcmToken || "";
    if (!token) return false;
    return sendToToken(
      token,
      title,
      body,
      { type: "admin_broadcast", audience: comp.audience, competitionId },
      "default",
    );
  }

  async function approveOneWinner(compRef, comp, userId, adminUid) {
    const entryRef = compRef.collection("entries").doc(userId);
    const prizeSnap = await entryRef.get();
    if (!prizeSnap.exists || prizeSnap.data().provisional !== true) {
      throw new functions.https.HttpsError("failed-precondition", "This account is not a winner.");
    }
    const prize = Math.trunc(Number(prizeSnap.data().prizeIqd) || 0);
    if (prize <= 0) {
      throw new functions.https.HttpsError("failed-precondition", "This winner has no prize.");
    }
    const decision = creditDecision(prizeSnap.data());
    if (decision === "rejected") {
      throw new functions.https.HttpsError("failed-precondition", "This winner was rejected.");
    }
    if (comp.audience === "customer") {
      if (decision === "already" || prizeSnap.data().rewardStatus === "approved") {
        return { ok: true, alreadyApproved: true };
      }
      await db().runTransaction(async (tx) => {
        const fresh = await tx.get(entryRef);
        const status = String(fresh.data()?.rewardStatus || "");
        if (status === "approved" || status === "paid" || status === "rejected") return;
        tx.set(
          entryRef,
          {
            rewardStatus: "approved",
            paymentStatus: "pending",
            approvedAt: admin.firestore.FieldValue.serverTimestamp(),
            approvedBy: adminUid,
          },
          { merge: true },
        );
      });
      await notifyWinner(
        comp,
        compRef.id,
        userId,
        "مبروك، فزت في المسابقة",
        `تمت الموافقة على جائزتك: ${prize.toLocaleString("en-US")} د.ع. سيتواصل معك فريق هلا توك توك لتسليمها.`,
      );
      await entryRef.set({ winnerNotified: true }, { merge: true });
      return { ok: true, credited: false };
    }

    if (decision === "already") return { ok: true, alreadyCredited: true };
    if (!applyWalletDelta) {
      throw new functions.https.HttpsError("failed-precondition", "Wallet credit is unavailable.");
    }
    const idem = `COMPREWARD_${compRef.id}_${userId}`;
    if (decision === "claim") {
      await db().runTransaction(async (tx) => {
        const fresh = await tx.get(entryRef);
        const next = creditDecision(fresh.data() || {});
        if (next === "already" || next === "rejected") return;
        if (next === "resume") return;
        tx.set(
          entryRef,
          { creditClaimId: idem, rewardStatus: "crediting" },
          { merge: true },
        );
      });
    }
    const credit = await applyWalletDelta({
      driverId: userId,
      amountIqd: prize,
      type: "competition_reward",
      createdBy: adminUid,
      note: "Competition Reward",
      description: "Competition Reward",
      idempotencyKey: idem,
      lockPromotional: false,
      rewardCampaignId: compRef.id,
      referenceId: idem,
    });
    await entryRef.set(
      {
        rewardStatus: "paid",
        paymentStatus: "paid",
        walletCredited: true,
        ledgerEntryId: credit.ledgerEntryId || "",
        approvedAt: admin.firestore.FieldValue.serverTimestamp(),
        paidAt: admin.firestore.FieldValue.serverTimestamp(),
        approvedBy: adminUid,
        paidBy: adminUid,
        winnerNotified: true,
      },
      { merge: true },
    );
    await notifyWinner(
      comp,
      compRef.id,
      userId,
      "تمت إضافة مكافأة المسابقة",
      `تمت إضافة ${prize.toLocaleString("en-US")} د.ع إلى رصيدك القابل للسحب. Competition Reward.`,
    );
    return { ok: true, credited: true, duplicate: credit.duplicate === true };
  }

  const approveCompetitionWinners = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, adminPermissions);
    const payload = payloadOf(data);
    const id = String(payload.id || "").trim();
    const userId = String(payload.userId || "").trim();
    const ref = db().collection("competitions").doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      throw new functions.https.HttpsError("not-found", "Competition not found.");
    }
    const comp = snap.data() || {};
    if (comp.status !== "pending_approval" && comp.status !== "approved") {
      throw new functions.https.HttpsError("failed-precondition", "Winners are not ready.");
    }
    const targets = userId
      ? [userId]
      : (await ref.collection("entries").where("provisional", "==", true).get()).docs
          .map((doc) => doc.id)
          .filter((entryId) => {
            return true;
          });
    let approved = 0;
    for (const entryId of targets) {
      const entry = await ref.collection("entries").doc(entryId).get();
      const status = String(entry.data()?.rewardStatus || "");
      if (status === "rejected" || status === "paid") continue;
      if (comp.audience === "customer" && status === "approved") continue;
      await approveOneWinner(ref, comp, entryId, context.auth.uid);
      approved += 1;
    }
    await ref.set(
      {
        status: "approved",
        winnersApproved: true,
        approvedAt: admin.firestore.FieldValue.serverTimestamp(),
        approvedBy: context.auth.uid,
      },
      { merge: true },
    );
    await writeBudget(ref, "approved");
    return { ok: true, approved };
  });

  const rejectCompetitionWinner = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, adminPermissions);
    const payload = payloadOf(data);
    const id = String(payload.id || "").trim();
    const userId = String(payload.userId || "").trim();
    if (!id || !userId) {
      throw new functions.https.HttpsError("invalid-argument", "Winner is required.");
    }
    const ref = db().collection("competitions").doc(id);
    const entryRef = ref.collection("entries").doc(userId);
    await db().runTransaction(async (tx) => {
      const fresh = await tx.get(entryRef);
      if (!fresh.exists) {
        throw new functions.https.HttpsError("not-found", "Winner not found.");
      }
      const entry = fresh.data() || {};
      if (entry.walletCredited === true || entry.rewardStatus === "paid") {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "A paid reward cannot be rejected.",
        );
      }
      tx.set(
        entryRef,
        {
          rewardStatus: "rejected",
          paymentStatus: "rejected",
          provisional: false,
          rejectedAt: admin.firestore.FieldValue.serverTimestamp(),
          rejectedBy: context.auth.uid,
        },
        { merge: true },
      );
    });
    const comp = await ref.get();
    await writeBudget(ref, comp.data()?.status || "approved");
    return { ok: true };
  });

  const recordCompetitionPayment = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, adminPermissions);
    const payload = payloadOf(data);
    const competitionId = String(payload.competitionId || "").trim();
    const userId = String(payload.userId || "").trim();
    const receiptStoragePath = String(payload.receiptStoragePath || "").trim();
    const expected = `competition_receipts/${competitionId}/${userId}.jpg`;
    if (!competitionId || !userId || receiptStoragePath !== expected) {
      throw new functions.https.HttpsError("invalid-argument", "Receipt path is invalid.");
    }
    const compSnap = await db().collection("competitions").doc(competitionId).get();
    if (!compSnap.exists) {
      throw new functions.https.HttpsError("not-found", "Competition not found.");
    }
    const comp = compSnap.data() || {};
    if (comp.audience === "driver") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Driver prizes are credited to the withdrawable wallet.",
      );
    }
    if (comp.status !== "approved" && comp.status !== "pending_approval") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Approve the winners before recording payment.",
      );
    }
    const entryRef = compSnap.ref.collection("entries").doc(userId);
    const entrySnap = await entryRef.get();
    if (!entrySnap.exists) {
      throw new functions.https.HttpsError("failed-precondition", "This account is not a winner.");
    }
    if (entrySnap.data().rewardStatus === "paid" || entrySnap.data().paymentStatus === "paid") {
      return { ok: true, alreadyPaid: true };
    }
    if (entrySnap.data().rewardStatus !== "approved") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Approve the prize before recording payment.",
      );
    }
    const file = admin.storage().bucket().file(receiptStoragePath);
    const [exists] = await file.exists();
    if (!exists) {
      throw new functions.https.HttpsError("failed-precondition", "Upload the receipt first.");
    }
    const [metadata] = await file.getMetadata();
    const contentType = String(metadata.contentType || "");
    if (!contentType.startsWith("image/")) {
      throw new functions.https.HttpsError("invalid-argument", "Receipt must be an image.");
    }
    await entryRef.set(
      {
        rewardStatus: "paid",
        paymentStatus: "paid",
        receiptStoragePath,
        paidAt: admin.firestore.FieldValue.serverTimestamp(),
        paidBy: context.auth.uid,
      },
      { merge: true },
    );
    await writeBudget(compSnap.ref, comp.status);
    return { ok: true };
  });

  return {
    onCompetitionRideCredit,
    closeEndedCompetitions,
    saveCompetition,
    closeCompetitionNow,
    approveCompetitionWinners,
    rejectCompetitionWinner,
    recordCompetitionPayment,
  };
}

module.exports = { createCompetitionsModule };
