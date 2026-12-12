function referralWalletAmounts(balance, locked, originalFareIqd, cashFareIqd, commissionIqd) {
  const compensationIqd = originalFareIqd - cashFareIqd;
  const afterCredit = balance + compensationIqd;
  return {
    compensationIqd,
    afterCredit,
    afterDebit: afterCredit - commissionIqd,
    welcomeLockedIqd: Math.max(0, locked - commissionIqd),
  };
}

/**
 * The caller commits this plan alongside ride completion and customer/driver stats.
 * The driver collects the discounted fare. Pay only the missing cash, then debit
 * the applicable commission. Do not clear any legacy cash-settlement debt.
 */
async function prepareReferralSettlement({
  tx, admin, functions, referrals, rewardsRuntime, ride, rideId, driver,
  baseCommissionIqd, getWalletConfig,
}) {
  const fail = (message) => { throw new functions.https.HttpsError("failed-precondition", message); };
  if (!driver?.exists) fail("driver_missing");
  const driverData = driver.data();
  const values = admin.firestore.FieldValue;
  const db = admin.firestore();
  const creditRef = db.collection("walletLedger").doc(`idem_REFERRAL-COMP-${rideId}`);
  const debitRef = db.collection("walletLedger").doc(`idem_REFERRAL-COMMISSION-${rideId}`);
  const [reservation, credit, debit, walletConfig, reward] = await Promise.all([
    referrals.readTransition(tx, rideId, "redeemed", { strict: true }),
    tx.get(creditRef), tx.get(debitRef), getWalletConfig(tx),
    rewardsRuntime?.mod?.resolveEffectiveCommission(ride.driverId, baseCommissionIqd, { tx }),
  ]);
  const { booking } = reservation;
  if (credit.exists || debit.exists || booking.customerId !== ride.customerId ||
      booking.rewardId !== ride.referralRewardId || booking.discountIqd !== ride.referralDiscountIqd ||
      booking.originalFareIqd !== ride.originalFareIqd || booking.fareAmountIqd !== ride.fareAmountIqd ||
      booking.originalFareIqd - booking.fareAmountIqd !== booking.discountIqd) {
    fail("referral_settlement_inconsistent");
  }
  const commission = reward?.commissionIqd ?? baseCommissionIqd;
  const balance = Number(driverData.walletBalanceIqd) || 0;
  const locked = Math.max(0, Math.trunc(Number(driverData.walletWelcomeLockedIqd) || 0));
  const amounts = referralWalletAmounts(balance, locked, booking.originalFareIqd, booking.fareAmountIqd, commission);
  const walletStatus = amounts.afterDebit < walletConfig.minBalanceIqd ? "blocked" :
    amounts.afterDebit <= walletConfig.lowBalanceWarningIqd ? "low" : "active";
  const common = {
    driverId: ride.driverId, rideId, status: "posted", createdBy: "system",
    createdAt: values.serverTimestamp(), source: "customer_referral",
  };
  const financial = {
    originalFareIqd: booking.originalFareIqd,
    customerPaymentIqd: booking.fareAmountIqd,
    discountIqd: booking.discountIqd,
    compensationIqd: amounts.compensationIqd,
    commissionIqd: commission,
    netDriverEarningsIqd: booking.originalFareIqd - commission,
  };
  return {
    ridePatch: {
      referralSettlement: "redeemed",
      referralCompensationIqd: amounts.compensationIqd,
      walletCommissionApplied: true,
      walletCommissionChargedIqd: commission,
      rewardCommissionDiscountPercent: reward?.discountPercent || 0,
      rewardFreeTripUsed: reward?.freeTripUsed === true,
      rewardActiveId: reward?.activeRewardId || null,
      referralCommissionPromotionId: reward?.promotionId || null,
    },
    write() {
      reservation.write({ ...financial, driverId: ride.driverId });
      reward?.write?.();
      tx.create(creditRef, {
        ...common,
        type: "bonus", amountIqd: amounts.compensationIqd,
        balanceBeforeIqd: balance, balanceAfterIqd: amounts.afterCredit,
        referenceId: `REFERRAL-COMP-${rideId}`,
        description: "Customer referral discount compensation",
        referralCompensation: financial,
      });
      if (commission > 0) {
        tx.create(debitRef, {
          ...common,
          type: "commission", amountIqd: -commission,
          balanceBeforeIqd: amounts.afterCredit, balanceAfterIqd: amounts.afterDebit,
          referenceId: `REFERRAL-COMMISSION-${rideId}`,
          description: "Trip commission on the original fare",
        });
      }
      // If the driver spent the prepaid balance during the ride, post the exact
      // debit as a blocked signed balance. Never strand a cash-confirmed ride or
      // discard the shortfall through the legacy asynchronous debt reset.
      tx.update(driver.ref, {
        walletBalanceIqd: amounts.afterDebit,
        walletStatus,
        walletUpdatedAt: values.serverTimestamp(),
        ...(amounts.welcomeLockedIqd !== locked ? { walletWelcomeLockedIqd: amounts.welcomeLockedIqd } : {}),
        lastWalletCommissionRideId: rideId,
        lastWalletCommissionIqd: commission,
      });
    },
  };
}

module.exports = { prepareReferralSettlement, referralWalletAmounts };
