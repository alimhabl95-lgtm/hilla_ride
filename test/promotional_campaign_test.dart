import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/customer_account_lookup.dart';
import 'package:hilla_ride/core/models/promotional_campaign.dart';

void main() {
  PromotionalCampaign sample({
    int maxDiscountIqd = 2000,
    int rideLimit = 100,
    int budgetIqd = 200000,
    bool enabled = true,
    CampaignStatus status = CampaignStatus.active,
    bool allowStacking = false,
    int reservedRides = 0,
    int completedRides = 0,
    int reservedBudgetIqd = 0,
    int spentBudgetIqd = 0,
  }) {
    return PromotionalCampaign(
      id: 'shomali',
      name: 'مشوارك علينا',
      maxDiscountIqd: maxDiscountIqd,
      rideLimit: rideLimit,
      maxRidesPerCustomer: 1,
      budgetIqd: budgetIqd,
      areaIds: const ['shomali'],
      enabled: enabled,
      status: status,
      allowStacking: allowStacking,
      reservedRides: reservedRides,
      completedRides: completedRides,
      reservedBudgetIqd: reservedBudgetIqd,
      spentBudgetIqd: spentBudgetIqd,
      startAt: DateTime.utc(2026, 1, 1),
      endAt: DateTime.utc(2026, 1, 3),
    );
  }

  test('discount is the lesser of the fare and the configured cap', () {
    const rows = <(int, int, int)>[
      (1000, 1000, 0),
      (1500, 1500, 0),
      (2000, 2000, 0),
      (2500, 2000, 500),
      (3000, 2000, 1000),
      (4000, 2000, 2000),
      (5000, 2000, 3000),
    ];
    for (final (fare, discount, pays) in rows) {
      final quote = quotePromotionalFare(
        originalFareIqd: fare,
        maxDiscountIqd: 2000,
        campaignName: 'مشوارك علينا',
      );
      expect(quote.discountIqd, discount, reason: '$fare');
      expect(quote.customerPaysIqd, pays, reason: '$fare');
      expect(quote.companyCompensationIqd, discount);
    }
  });

  test('a higher fare stays eligible and the cap is not hardcoded', () {
    final quote = quotePromotionalFare(
      originalFareIqd: 3500,
      maxDiscountIqd: 1500,
    );
    expect(quote.discountIqd, 1500);
    expect(quote.customerPaysIqd, 2000);
  });

  test('driver keeps the original fare before the normal commission', () {
    final money = settleDriverPromotionalRide(
      originalFareIqd: 3000,
      discountIqd: 2000,
      commissionPercent: 10,
    );
    expect(money.customerPaymentIqd, 1000);
    expect(money.companyCompensationIqd, 2000);
    expect(money.commissionIqd, 300);
    expect(money.netEarningsIqd, 2700);
  });

  test('one hundred rides at 2000 never pass a 200000 budget', () {
    var reservedRides = 0;
    var reservedBudget = 0;
    var accepted = 0;
    for (var i = 0; i < 120; i++) {
      final result = reservePromotionalAllowance(
        rideLimit: 100,
        budgetIqd: 200000,
        reservedRides: reservedRides,
        completedRides: 0,
        reservedBudgetIqd: reservedBudget,
        spentBudgetIqd: 0,
        discountIqd: 2000,
      );
      if (!result.accepted) break;
      reservedRides = result.reservedRides;
      reservedBudget = result.reservedBudgetIqd;
      accepted++;
    }
    expect(accepted, 100);
    expect(reservedBudget, 200000);
    expect(
      reservePromotionalAllowance(
        rideLimit: 100,
        budgetIqd: 200000,
        reservedRides: reservedRides,
        completedRides: 0,
        reservedBudgetIqd: reservedBudget,
        spentBudgetIqd: 0,
        discountIqd: 2000,
      ).accepted,
      isFalse,
    );
  });

  test('cancellation releases the hold and does not go negative', () {
    final released = releasePromotionalReservation(
      reservedRides: 1,
      reservedBudgetIqd: 2000,
      cancelledRides: 0,
      discountIqd: 2000,
    );
    expect(released.reservedRides, 0);
    expect(released.reservedBudgetIqd, 0);
    expect(released.cancelledRides, 1);
    final empty = releasePromotionalReservation(
      reservedRides: 0,
      reservedBudgetIqd: 0,
      cancelledRides: 1,
      discountIqd: 2000,
    );
    expect(empty.reservedRides, 0);
    expect(empty.reservedBudgetIqd, 0);
  });

  test('a stopped campaign blocks a new reservation only', () {
    final reason = campaignEligibility(
      campaign: sample(status: CampaignStatus.stopped),
      appBuild: 197,
      pickupAreaId: 'shomali',
      destinationAreaId: 'shomali',
      customerCompletedRides: 2,
      customerReservedOrCompleted: 0,
      otherDiscountApplied: false,
      now: DateTime.utc(2026, 1, 2),
    );
    expect(reason, CampaignBlockReason.inactive);
  });

  test('old builds, stacking, and a disabled master switch are excluded', () {
    final campaign = sample();
    expect(
      campaignEligibility(
        campaign: campaign,
        appBuild: 190,
        pickupAreaId: 'shomali',
        destinationAreaId: 'shomali',
        customerCompletedRides: 0,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: false,
        now: DateTime.utc(2026, 1, 2),
      ),
      CampaignBlockReason.version,
    );
    expect(
      campaignEligibility(
        campaign: sample(enabled: false),
        appBuild: 197,
        pickupAreaId: 'shomali',
        destinationAreaId: 'shomali',
        customerCompletedRides: 0,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: false,
        now: DateTime.utc(2026, 1, 2),
      ),
      CampaignBlockReason.disabled,
    );
    expect(
      campaignEligibility(
        campaign: campaign,
        appBuild: 197,
        pickupAreaId: 'shomali',
        destinationAreaId: 'shomali',
        customerCompletedRides: 0,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: true,
        now: DateTime.utc(2026, 1, 2),
      ),
      CampaignBlockReason.stacking,
    );
  });

  test('phone lookup never treats a failure as a new customer', () {
    expect(
      classifyCustomerAccount(
        roles: const [],
        authAccountExists: false,
        lookupFailed: true,
      ),
      CustomerAccountStatus.unavailable,
    );
    expect(
      classifyCustomerAccount(
        roles: const ['driver'],
        authAccountExists: true,
        lookupFailed: false,
      ),
      CustomerAccountStatus.driverOnly,
    );
    expect(
      classifyCustomerAccount(
        roles: const ['customer', 'driver'],
        authAccountExists: true,
        lookupFailed: false,
      ),
      CustomerAccountStatus.customer,
    );
    expect(canonicalIraqiMobile('07 801 234 567'), '7801234567');
    expect(canonicalIraqiMobile('+9647801234567'), '7801234567');
  });

  test('per-customer quota and stacking block duplicate benefits', () {
    expect(
      campaignEligibility(
        campaign: sample(maxDiscountIqd: 2000),
        appBuild: 197,
        pickupAreaId: 'shomali',
        destinationAreaId: 'shomali',
        customerCompletedRides: 1,
        customerReservedOrCompleted: 1,
        otherDiscountApplied: false,
        now: DateTime.utc(2026, 1, 2),
      ),
      CampaignBlockReason.customerLimit,
    );
    final stacked = quotePromotionalFare(
      originalFareIqd: 3000,
      maxDiscountIqd: 2000,
    );
    expect(stacked.customerPaysIqd, 1000);
    expect(stacked.companyCompensationIqd, 2000);
    expect(stacked.discountIqd + stacked.customerPaysIqd, stacked.originalFareIqd);
  });

  test('eligible fare and paid-ride rules stay configurable', () {
    final campaign = PromotionalCampaign(
      id: 'shomali',
      name: 'configurable',
      maxDiscountIqd: 2000,
      maxEligibleFareIqd: 3000,
      rideLimit: 100,
      maxRidesPerCustomer: 1,
      budgetIqd: 200000,
      requiredCompletedPaidRides: 2,
      areaIds: const ['shomali'],
      enabled: true,
      status: CampaignStatus.active,
      startAt: DateTime.utc(2026, 1, 1),
      endAt: DateTime.utc(2026, 1, 3),
    );
    expect(
      campaignEligibility(
        campaign: campaign,
        appBuild: 222,
        pickupAreaId: 'shomali',
        destinationAreaId: 'shomali',
        customerCompletedRides: 4,
        customerCompletedPaidRides: 1,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: false,
        originalFareIqd: 2500,
        now: DateTime.utc(2026, 1, 2),
      ),
      CampaignBlockReason.paidRides,
    );
    expect(
      quotePromotionalFare(
        originalFareIqd: 3500,
        maxDiscountIqd: 2000,
        maxEligibleFareIqd: 3000,
      ).discountIqd,
      0,
    );
  });

  test('abuse flags are reports, not a ban decision', () {
    expect(
      promotionalAbuseFlags(
        accountAgeMinutes: 10,
        customerCampaignRides: 3,
        pairCampaignRides: 3,
        cancelledCampaignRides: 1,
        rideDurationSeconds: 20,
      ),
      containsAll([
        'new_account',
        'repeated_customer',
        'repeated_customer_driver_pair',
        'very_short_ride',
      ]),
    );
  });
}
