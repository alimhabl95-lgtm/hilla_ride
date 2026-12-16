import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/promotional_campaign.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/app_update_policy.dart';

/// Staging-only amounts. Never write these to production pricing docs.
const _pairs = <(String, String, int)>[
  ('shumali', 'madhatiyah', 7100),
  ('madhatiyah', 'shumali', 7200),
  ('madhatiyah', 'hashimiya_center', 7300),
  ('hashimiya_center', 'madhatiyah', 7400),
  ('madhatiyah', 'qasim', 7500),
  ('qasim', 'madhatiyah', 7600),
  ('hashimiya_center', 'qasim', 7700),
  ('qasim', 'hashimiya_center', 7800),
];

PricingConfig _table(int fare) => PricingConfig(
      maxDistanceKm: 20,
      brackets: [PricingBracket(minKm: 0, maxKm: 20, priceIqd: fare)],
    );

int _commission(int fare, num percent) => (fare * percent / 100).round();

void main() {
  test('eight directional tables are independent and reverse fares differ', () {
    final ids = <String>{};
    for (final (origin, destination, fare) in _pairs) {
      final id = crossAreaPairDocId(origin, destination);
      expect(id, 'cross_area_pricing_${origin}_to_$destination');
      expect(ids.add(id), isTrue);
      expect(crossAreaPairDocId(destination, origin), isNot(id));
      final selected = selectCrossAreaPricing(
        directional: _table(fare),
        areaOverride: _table(9000),
        globalDefault: _table(4000),
      );
      expect(selected?.brackets.first.priceIqd, fare);
    }
    expect(ids, hasLength(8));
  });

  test('customer quote, driver fare and final cash charge match per direction', () {
    const distanceKm = 12.4;
    const commissionPercent = 10;
    for (final (origin, destination, fare) in _pairs) {
      expect(
        pricingCategoryFor(
          pickupAreaId: origin,
          destinationAreaId: destination,
        ),
        RidePricingCategory.crossArea,
      );
      final quote = quoteForCategory(
        category: RidePricingCategory.crossArea,
        distanceKm: distanceKm,
        local: _table(4000),
        crossArea: _table(fare),
      );
      expect(quote.canBook, isTrue, reason: '$origin->$destination');
      expect(quote.fareIqd, fare, reason: 'customer $origin->$destination');
      final quotedFare = quote.fareIqd ?? 0;
      final platform = _commission(quotedFare, commissionPercent);
      final driverEarnings = quotedFare - platform;
      expect(platform + driverEarnings, fare);
      expect(driverEarnings, fare - platform);
    }
  });

  test('offline overlay and cancel conflicts keep a single completion path', () {
    expect(
      overlayRideStatus(
        RideStatus.accepted,
        pending: const [
          RideOfflineAction.arrived,
          RideOfflineAction.start,
          RideOfflineAction.complete,
          RideOfflineAction.cash,
        ],
      ),
      RideStatus.completed,
    );
    expect(
      overlayRideStatus(
        RideStatus.cancelled,
        pending: const [RideOfflineAction.complete, RideOfflineAction.cash],
      ),
      RideStatus.cancelled,
    );
    expect(
      overlayRideStatus(
        RideStatus.cancelled,
        pending: const [RideOfflineAction.complete, RideOfflineAction.cash],
        customerReportedCompleted: true,
      ),
      RideStatus.completed,
    );
    expect(
      planCustomerCancel(
        status: RideStatus.accepted,
        tripCompleted: true,
      ),
      CustomerRideLeavePlan.reportCompleted,
    );
    expect(
      planCustomerCancel(
        status: RideStatus.inProgress,
        tripCompleted: false,
      ),
      CustomerRideLeavePlan.blocked,
    );
  });

  test('campaigns stay off, honor area quota and never stack extra driver pay', () {
    PromotionalCampaign campaign({bool enabled = true}) => PromotionalCampaign(
          id: 'staging-draft',
          name: 'staging',
          maxDiscountIqd: 2000,
          rideLimit: 100,
          maxRidesPerCustomer: 1,
          budgetIqd: 200000,
          areaIds: const ['shumali'],
          enabled: enabled,
          status: CampaignStatus.active,
          startAt: DateTime.utc(2026, 1, 1),
          endAt: DateTime.utc(2026, 12, 31),
        );

    expect(
      campaignEligibility(
        campaign: campaign(),
        appBuild: 209,
        pickupAreaId: 'qasim',
        destinationAreaId: 'qasim',
        customerCompletedRides: 0,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: false,
        now: DateTime.utc(2026, 6, 1),
      ),
      CampaignBlockReason.area,
    );
    expect(
      campaignEligibility(
        campaign: campaign(enabled: false),
        appBuild: 209,
        pickupAreaId: 'shumali',
        destinationAreaId: 'shumali',
        customerCompletedRides: 0,
        customerReservedOrCompleted: 0,
        otherDiscountApplied: false,
        now: DateTime.utc(2026, 6, 1),
      ),
      CampaignBlockReason.disabled,
    );

    const original = 7500;
    final quote = quotePromotionalFare(
      originalFareIqd: original,
      maxDiscountIqd: 2000,
    );
    expect(quote.customerPaysIqd, 5500);
    expect(quote.companyCompensationIqd, 2000);
    final settled = settleDriverPromotionalRide(
      originalFareIqd: original,
      discountIqd: quote.discountIqd,
      commissionPercent: 10,
    );
    expect(settled.netEarningsIqd, original - 750);
    expect(settled.commissionIqd, 750);

    final overBudget = reservePromotionalAllowance(
      rideLimit: 100,
      budgetIqd: 200000,
      reservedRides: 0,
      completedRides: 0,
      reservedBudgetIqd: 199000,
      spentBudgetIqd: 0,
      discountIqd: 2000,
    );
    expect(overBudget.accepted, isFalse);
    expect(overBudget.reason, CampaignBlockReason.budgetExhausted);
  });

  test('published 1.1.3 stays quiet when staging updates are off', () {
    for (final build in [189, 190, 209]) {
      final decision = decideAppUpdate(
        config: AppRemoteConfig.defaults,
        ios: false,
        currentBuild: build,
        tripActive: false,
        storeListsVersion: null,
      );
      expect(decision.prompt, AppUpdatePrompt.none, reason: '$build');
    }
    expect(
      canActivateMandatoryUpdate(
        androidMode: AppUpdateMode.mandatory,
        iosMode: AppUpdateMode.mandatory,
        androidStoreConfirmed: false,
        iosStoreConfirmed: false,
      ),
      isFalse,
    );
  });
}
