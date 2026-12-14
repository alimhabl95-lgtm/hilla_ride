/**
 * Customer loyalty / paid-ride counters accrue only after administrative
 * ride approval (separate from operational completedRidesCount).
 */

const { loyaltyCyclesOwed, campaignOwnsCustomerFreeRide } = require("./promotions");

function truncInt(value) {
  return Math.max(0, Math.trunc(Number(value) || 0));
}

/**
 * @param {import("firebase-admin")} admin
 */
async function accrueCustomerRewardsAfterApproval({
  admin,
  ride,
  rideId,
  loyaltyConfig,
  liveFreeRidePromos = [],
}) {
  const customerId = String(ride.customerId || "").trim();
  if (!customerId) return { ok: true, skipped: "no_customer" };

  const promoCode = String(ride.promoCode || "");
  const promoDiscountIqd = Number(ride.promoDiscountIqd) || 0;
  const isLoyaltyFree =
    ride.loyaltyFreeRide === true || promoCode.toUpperCase() === "LOYALTY";
  const fare = truncInt(ride.fareAmountIqd);

  if (!loyaltyConfig || loyaltyConfig.enabled !== true) {
    return { ok: true, skipped: "loyalty_disabled" };
  }

  const db = admin.firestore();
  const userRef = db.collection("users").doc(customerId);
  const accrualMarkerRef = db.collection("rideRewardAccruals").doc(rideId);

  const wrote = await db.runTransaction(async (tx) => {
    const [marker, customerSnap] = await Promise.all([
      tx.get(accrualMarkerRef),
      tx.get(userRef),
    ]);
    if (marker.exists) return false;
    if (!customerSnap.exists) return false;

    const customer = customerSnap.data() || {};
    if (isLoyaltyFree || fare <= 0) {
      tx.set(accrualMarkerRef, {
        customerId,
        skipped: "free_or_zero_fare",
        at: admin.firestore.FieldValue.serverTimestamp(),
      });
      return false;
    }

    const storedPaid = customer.eligiblePaidRidesCount;
    const paidBase = storedPaid == null
      ? Math.max(
          0,
          truncInt(customer.completedRidesCount) -
            truncInt(customer.loyaltyFreeRidesRedeemed),
        )
      : truncInt(storedPaid);
    const nextPaid = paidBase + 1;
    const customerUpdate = { eligiblePaidRidesCount: nextPaid };

    const campaignOwns = liveFreeRidePromos.some((promo) =>
      campaignOwnsCustomerFreeRide(promo, ride),
    );
    if (!campaignOwns) {
      const owed = loyaltyCyclesOwed(
        nextPaid,
        loyaltyConfig.ridesRequired,
        loyaltyConfig.repeats,
        customer.loyaltyFreeRidesEarned,
      );
      if (owed > 0) {
        customerUpdate.loyaltyFreeRidesRemaining =
          admin.firestore.FieldValue.increment(owed);
        customerUpdate.loyaltyFreeRidesEarned =
          admin.firestore.FieldValue.increment(owed);
      }
    }

    tx.set(userRef, customerUpdate, { merge: true });
    tx.set(accrualMarkerRef, {
      customerId,
      eligiblePaidRidesCount: nextPaid,
      at: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });

  return { ok: true, accrued: wrote };
}

module.exports = {
  accrueCustomerRewardsAfterApproval,
};