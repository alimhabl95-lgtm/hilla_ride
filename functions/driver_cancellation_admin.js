const { normalizePenaltyConfig, CONFIG_DOC } = require("./driver_cancellation_penalty");

const SENSITIVE_ACTIONS = new Set([
  "refund",
  "waive",
  "restrict",
  "clearRestriction",
  "suspend",
  "reactivate",
  "saveConfig",
]);

function createDriverCancellationAdmin({ functions, admin, assertAdminPermissionAny }) {
  const adminDriverCancellationAction = functions.https.onCall(async (data, context) => {
    await assertAdminPermissionAny(context, ["allDrivers", "wallet", "appSettings"]);
    const action = String(data.action || "").trim();
    const driverId = String(data.driverId || "").trim();
    const reason = String(data.reason || "").trim();
    if (!reason) {
      throw new functions.https.HttpsError("invalid-argument", "reason_required");
    }
    // Hosted / in-app admin already confirms in UI; accept either confirmed:true
    // or the historical payload that only sends reason after a confirm dialog.
    if (SENSITIVE_ACTIONS.has(action) && data.confirmed === false) {
      throw new functions.https.HttpsError("failed-precondition", "confirmation_required");
    }
    const db = admin.firestore();
    const actor = context.auth.uid;

    if (action === "saveConfig") {
      const config = normalizePenaltyConfig(data.config || {});
      // Never silently flip automatic penalties on via partial merges of unrelated fields.
      await db.collection("config").doc(CONFIG_DOC).set({
        ...config,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedBy: actor,
      }, { merge: true });
      await db.collection("adminAuditLogs").add({
        adminId: actor,
        action: "driver_cancellation_config",
        entityType: "config",
        entityId: CONFIG_DOC,
        details: { reason, config },
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return { ok: true, config };
    }

    if (!driverId) {
      throw new functions.https.HttpsError("invalid-argument", "driverId_required");
    }
    const driverRef = db.collection("drivers").doc(driverId);
    const rideId = String(data.rideId || "").trim();

    await db.runTransaction(async (tx) => {
      const driverSnap = await tx.get(driverRef);
      if (!driverSnap.exists) {
        throw new functions.https.HttpsError("not-found", "driver_missing");
      }
      const driver = driverSnap.data() || {};
      if (
        (action === "suspend" || action === "restrict") &&
        driver.hasActiveRide === true
      ) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "driver_has_active_ride",
        );
      }
      if (action === "waive" || action === "refund") {
        if (!rideId) {
          throw new functions.https.HttpsError("invalid-argument", "rideId_required");
        }
        const penaltyRef = db.collection("driverCancellationPenalties").doc(rideId);
        const penaltySnap = await tx.get(penaltyRef);
        if (!penaltySnap.exists) {
          throw new functions.https.HttpsError("not-found", "penalty_missing");
        }
        const penalty = penaltySnap.data() || {};
        if (penalty.status === "refunded" || penalty.status === "waived") return;
        const refund = action === "refund" ? Math.trunc(Number(penalty.deductedIqd) || 0) : 0;
        tx.set(penaltyRef, {
          status: action === "refund" ? "refunded" : "waived",
          resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
          resolvedBy: actor,
          resolveReason: reason,
        }, { merge: true });
        if (refund > 0) {
          tx.set(driverRef, {
            walletBalanceIqd: admin.firestore.FieldValue.increment(refund),
            penaltyOutstandingIqd: Math.max(
              0,
              Math.trunc(Number(driver.penaltyOutstandingIqd) || 0) -
                Math.trunc(Number(penalty.outstandingIqd) || 0),
            ),
          }, { merge: true });
          tx.set(db.collection("walletTransactions").doc(), {
            driverId,
            type: "cancellation_penalty_refund",
            amountIqd: refund,
            rideId,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            actor,
            reason,
            idempotencyKey: `penalty-refund:${rideId}`,
          });
        }
      } else if (action === "restrict") {
        const hours = Math.max(1, Math.trunc(Number(data.hours) || 24));
        tx.set(driverRef, {
          cancellationRestrictedUntil: new Date(Date.now() + hours * 60 * 60 * 1000),
          cancellationRestrictionEnforced: true,
          cancellationRestrictionReason: reason,
        }, { merge: true });
      } else if (action === "clearRestriction") {
        tx.set(driverRef, {
          cancellationRestrictionEnforced: false,
          cancellationRestrictionReason: reason,
        }, { merge: true });
      } else if (action === "suspend") {
        tx.set(driverRef, {
          isBlocked: true,
          isOnline: false,
          blockedAt: admin.firestore.FieldValue.serverTimestamp(),
          suspensionReason: reason,
        }, { merge: true });
      } else if (action === "reactivate") {
        tx.set(driverRef, {
          isBlocked: false,
          suspensionReason: "",
        }, { merge: true });
      } else if (action === "warn") {
        tx.set(db.collection("driverWarnings").doc(), {
          driverId,
          reason,
          actor,
          at: admin.firestore.FieldValue.serverTimestamp(),
        });
      } else if (action === "approveJustification") {
        if (!rideId) {
          throw new functions.https.HttpsError("invalid-argument", "rideId_required");
        }
        tx.set(db.collection("driverCancellationPenalties").doc(rideId), {
          status: "justified",
          resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
          resolvedBy: actor,
          resolveReason: reason,
        }, { merge: true });
      } else {
        throw new functions.https.HttpsError("invalid-argument", "unknown_action");
      }
      tx.set(db.collection("adminAuditLogs").doc(), {
        adminId: actor,
        action: `driver_cancellation_${action}`,
        entityType: "driver",
        entityId: driverId,
        details: {
          rideId: rideId || null,
          reason,
        },
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });

    return { ok: true };
  });

  return { adminDriverCancellationAction };
}

module.exports = { createDriverCancellationAdmin };
