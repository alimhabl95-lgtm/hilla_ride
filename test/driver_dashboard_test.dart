import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/reward_models.dart';
import 'package:hilla_ride/core/services/driver_monthly_ride_stats_service.dart';
import 'package:hilla_ride/features/driver/screens/driver_trip_history_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_controls.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_daily_stat_cards.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_reward_data.dart';
import 'package:hilla_ride/features/driver/widgets/driver_reward_progress_card.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

const _driver = DriverProfile(
  uid: 'driver',
  phone: '',
  name: 'Ali',
  vehicleType: '',
  vehiclePlate: '',
  licenseNumber: '',
  approvalStatus: DriverApprovalStatus.approved,
  isOnline: false,
  assignedDistrictId: 'district',
  assignedSubDistrictId: 'sub',
);

Widget _host(Widget child, {String language = 'ar'}) => MaterialApp(
  locale: Locale(language),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('Arabic dashboard has one wallet, menu and live offline state', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            DriverDashboardHeader(
              onMenu: () => events.add('menu'),
              onWallet: () => events.add('wallet'),
              onNotifications: () => events.add('notifications'),
              unreadNotifications: 3,
            ),
            const DriverDashboardGreeting(driver: _driver),
            DriverAvailabilityCard(
              isOnline: false,
              isUpdating: false,
              hasWorkArea: true,
              workArea: 'الهاشمية',
              canChangeArea: true,
              onChangeWorkArea: () => events.add('area'),
              onToggleOnline: (value) => events.add('$value'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hello TukTuk'), findsOneWidget);
    expect(find.text('أهلاً بك، كابتن'), findsOneWidget);
    expect(find.text('Ali'), findsOneWidget);
    expect(find.text('غير متصل'), findsOneWidget);
    expect(find.byTooltip('المحفظة'), findsOneWidget);
    expect(find.byTooltip('الإشعارات'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byTooltip('المحفظة'));
    await tester.tap(find.byTooltip('الإشعارات'));
    await tester.tap(find.byTooltip('القائمة'));
    await tester.tap(find.text('تغيير'));
    await tester.tap(find.text('مغلق'));
    expect(events, ['wallet', 'notifications', 'menu', 'area', 'true']);
    expect(find.text('غير متصل'), findsOneWidget);
  });

  testWidgets(
    'availability uses backend online state and disables pending work',
    (tester) async {
      final toggles = <bool>[];
      Future<void> pumpCard({
        required bool online,
        bool updating = false,
        bool hasArea = true,
      }) async {
        await tester.pumpWidget(
          _host(
            DriverAvailabilityCard(
              isOnline: online,
              isUpdating: updating,
              hasWorkArea: hasArea,
              workArea: 'Work area value',
              canChangeArea: true,
              onChangeWorkArea: () {},
              onToggleOnline: toggles.add,
            ),
            language: 'en',
          ),
        );
        await tester.pump();
      }

      await pumpCard(online: true);
      expect(find.text('Online'), findsOneWidget);
      await tester.tap(find.text('Open'));
      expect(toggles, [false]);
      final action = find.byKey(const ValueKey('driver-availability-action'));
      await pumpCard(online: true, updating: true);
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      expect(find.text('Online'), findsOneWidget);
      await pumpCard(online: false, hasArea: false);
      expect(tester.widget<FilledButton>(action).onPressed, isNull);
      expect(find.text('Offline'), findsOneWidget);
    },
  );

  testWidgets('only today counts appear in the dashboard stats row', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const DriverDailyCounts(
          stats: DriverCalendarDayStats(
            completed: 12,
            cancelled: 3,
            dayKey: 'today',
          ),
        ),
        language: 'en',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Completed rides today'), findsOneWidget);
    expect(find.text('Cancelled rides today'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining(RegExp('week|month')), findsNothing);
  });

  testWidgets(
    'reward card hides when unconfigured and uses measured progress',
    (tester) async {
      var opened = false;
      await tester.pumpWidget(
        _host(
          DriverDashboardRewards(rewards: const [], onDetails: () {}),
          language: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rewards'), findsNothing);
      await tester.pumpWidget(
        _host(
          DriverDashboardRewards(
            rewards: const [
              DriverDashboardRewardData(
                title: 'Configured reward',
                amountsIqd: [7000],
                completed: 3,
                target: 8,
              ),
            ],
            onDetails: () => opened = true,
          ),
          language: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 / 8 completed rides'), findsOneWidget);
      final progress = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(progress.value, 3 / 8);
      expect(find.text('Weekly competition'), findsNothing);
      await tester.tap(find.text('Details'));
      expect(opened, isTrue);
    },
  );

  test('weekly reward requires a live, funded, area-matched driver config', () {
    final now = DateTime.utc(2026, 12, 12);
    final config = <String, dynamic>{
      'audience': 'driver',
      'period': 'weekly',
      'status': 'active',
      'startsAt': Timestamp.fromDate(now.subtract(const Duration(days: 1))),
      'endsAt': Timestamp.fromDate(now.add(const Duration(days: 2))),
      'subDistrictId': 'sub',
      'minCompletedPaidRides': 17,
      'prizeAmountsIqd': [21000, 8000],
      'titleEn': 'December competition',
    };
    DriverWeeklyRewardConfig? select([
      Map<String, dynamic> change = const {},
    ]) => DriverWeeklyRewardConfig.fromActiveCompetition(
      'contest',
      {...config, ...change},
      driver: _driver,
      provinceId: 'province',
      now: now,
    );
    final reward = select()!.reward(isAr: false, paidRideCount: 6);
    expect(reward.title, 'December competition');
    expect(reward.amountsIqd, [21000, 8000]);
    expect(reward.target, 17);
    expect(reward.fraction, 6 / 17);
    expect(select()!.reward(isAr: false, paidRideCount: null).fraction, isNull);
    expect(select({'period': 'monthly'}), isNull);
    expect(select({'status': 'draft'}), isNull);
    expect(select({'audience': 'customer'}), isNull);
    expect(select({'subDistrictId': 'other'}), isNull);
    expect(select({'prizeAmountsIqd': <int>[]}), isNull);
    expect(select({'endsAt': Timestamp.fromDate(now)}), isNull);
  });

  test(
    'campaign progress reflects backend baseline and promotion eligibility',
    () {
      final data = DriverDashboardRewardData.fromCampaign(
        campaign: const RewardCampaign(
          id: 'campaign',
          titleEn: 'Campaign',
          titleAr: '',
          status: RewardCampaignStatus.active,
          maxGrantsPerDriver: 3,
          conditions: [
            RewardCondition(
              type: RewardConditionType.completedTrips,
              value: 10,
            ),
          ],
          reward: RewardPayload(type: RewardType.walletCredit, amountIqd: 9000),
        ),
        driver: _driver,
        progress: const RewardProgress(
          id: 'progress',
          campaignId: 'campaign',
          driverId: 'driver',
          grantsCount: 1,
          completedTrips: 16,
          baselineCompletedTrips: 10,
        ),
        progressLoaded: true,
        pending: true,
        now: DateTime(2026, 12, 12),
        isAr: false,
      )!;
      expect(data.amountsIqd, [9000]);
      expect(data.fraction, 0.6);
      expect(data.pending, isTrue);

      final promo = {
        'audience': 'driver',
        'promotionId': 'promo',
        'target': 15,
        'rewardAmountIqd': 12000,
        'windowRides': 7,
      };
      expect(
        DriverDashboardRewardData.fromPromotionProgress(
          promo,
          livePromotionIds: {},
          isAr: false,
        ),
        isNull,
      );
      expect(
        DriverDashboardRewardData.fromPromotionProgress(
          promo,
          livePromotionIds: {'promo'},
          isAr: false,
        )?.fraction,
        7 / 15,
      );
    },
  );

  test('weekly history counts completion and cancellation event dates', () {
    Ride ride(RideStatus status, {DateTime? completed, DateTime? cancelled}) =>
        Ride(
          id: 'trip',
          customerId: 'customer',
          pickupLabel: '',
          destinationLabel: '',
          pickupLat: 0,
          pickupLng: 0,
          destinationLat: 0,
          destinationLng: 0,
          status: status,
          createdAt: DateTime(2026, 11, 25),
          completedAt: completed,
          cancelledAt: cancelled,
        );
    expect(
      driverHistoryWeek([
        ride(RideStatus.completed, completed: DateTime(2026, 11, 30)),
        ride(RideStatus.completed, completed: DateTime(2026, 11, 29)),
        ride(RideStatus.cancelled, cancelled: DateTime(2026, 12, 1)),
        ride(RideStatus.cancelled, cancelled: DateTime(2026, 12, 4)),
        ride(RideStatus.accepted),
      ], now: DateTime(2026, 12, 2, 12)),
      (completed: 1, cancelled: 1),
    );
  });
}
