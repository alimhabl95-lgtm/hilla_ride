import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/reward_models.dart';

class DriverDashboardRewardData {
  const DriverDashboardRewardData({
    required this.title,
    required this.amountsIqd,
    this.completed,
    this.target,
    this.pending = false,
    this.isWeeklyCompetition = false,
  });

  final String title;
  final List<int> amountsIqd;
  final int? completed;
  final int? target;
  final bool pending;
  final bool isWeeklyCompetition;

  double? get fraction {
    final done = completed;
    final goal = target;
    return done == null || goal == null || goal <= 0
        ? null
        : (done / goal).clamp(0.0, 1.0);
  }

  static DriverDashboardRewardData? fromCampaign({
    required RewardCampaign campaign,
    required DriverProfile driver,
    required RewardProgress? progress,
    required bool progressLoaded,
    required bool pending,
    required DateTime now,
    required bool isAr,
  }) {
    final start = campaign.startAt;
    final end = campaign.endAt;
    if (!campaign.isActive ||
        (start != null && now.isBefore(start)) ||
        (end != null && now.isAfter(end)) ||
        (campaign.reward.type != RewardType.walletCredit &&
            campaign.reward.type != RewardType.bonus) ||
        campaign.reward.amountIqd <= 0 ||
        (campaign.eligibleDriverIds.isNotEmpty &&
            !campaign.eligibleDriverIds.contains(driver.uid))) {
      return null;
    }

    final condition = campaign.conditions
        .where(
          (c) =>
              c.type == RewardConditionType.completedTrips &&
              c.op == 'gte' &&
              c.value > 0,
        )
        .firstOrNull;
    final target = condition?.value.ceil();
    final count = switch (condition?.scope) {
      'lifetime' => driver.completedRidesCount,
      'monthly' => driver.monthlyRideCount,
      null => null,
      _ =>
        progress == null
            ? (progressLoaded ? 0 : null)
            : (progress.grantsCount > 0 &&
                      progress.grantsCount >= campaign.maxGrantsPerDriver
                  ? progress.completedTrips
                  : progress.tripsTowardNext),
    };
    return DriverDashboardRewardData(
      title: _localized(campaign.titleAr, campaign.titleEn, isAr),
      amountsIqd: [campaign.reward.amountIqd],
      completed: count,
      target: target,
      pending: pending,
    );
  }

  static DriverDashboardRewardData? fromPromotionProgress(
    Map<String, dynamic> data, {
    required Set<String> livePromotionIds,
    required bool isAr,
  }) {
    final target = _number(data['target']);
    final pending = _number(data['pendingRewardIqd']) ?? 0;
    final amount = _number(data['rewardAmountIqd']) ?? pending;
    if (data['audience'] != 'driver' ||
        data['eligible'] == false ||
        !livePromotionIds.contains('${data['promotionId'] ?? ''}'.trim()) ||
        target == null ||
        target <= 0 ||
        amount <= 0) {
      return null;
    }
    return DriverDashboardRewardData(
      title: _localized(
        '${data['titleAr'] ?? data['pendingTitleAr'] ?? ''}',
        '${data['titleEn'] ?? ''}',
        isAr,
      ),
      amountsIqd: [amount],
      completed: pending > 0 ? target : _number(data['windowRides']),
      target: target,
      pending: pending > 0,
    );
  }

  static String _localized(String ar, String en, bool isAr) {
    final preferred = (isAr ? ar : en).trim();
    return preferred.isNotEmpty ? preferred : (isAr ? en : ar).trim();
  }

  static int? _number(Object? raw) => raw is num ? raw.toInt() : null;
}

class DriverWeeklyRewardConfig {
  const DriverWeeklyRewardConfig._({
    required this.id,
    required this.startsAt,
    required this.titleAr,
    required this.titleEn,
    required this.minimumPaidRides,
    required this.prizesIqd,
  });

  final String id;
  final DateTime startsAt;
  final String titleAr;
  final String titleEn;
  final int minimumPaidRides;
  final List<int> prizesIqd;

  static DriverWeeklyRewardConfig? fromActiveCompetition(
    String id,
    Map<String, dynamic> data, {
    required DriverProfile driver,
    required String provinceId,
    required DateTime now,
  }) {
    if (data['audience'] != 'driver' ||
        data['period'] != 'weekly' ||
        data['status'] != 'active') {
      return null;
    }
    final start = data['startsAt'];
    final end = data['endsAt'];
    if (start is! Timestamp ||
        end is! Timestamp ||
        now.isBefore(start.toDate()) ||
        !now.isBefore(end.toDate())) {
      return null;
    }
    final sub = '${data['subDistrictId'] ?? ''}'.trim();
    final district = '${data['districtId'] ?? ''}'.trim();
    final province = '${data['provinceId'] ?? ''}'.trim();
    final matchesArea = sub.isNotEmpty
        ? sub == driver.assignedSubDistrictId.trim()
        : district.isNotEmpty
        ? district == driver.assignedDistrictId.trim()
        : province.isEmpty || province == provinceId.trim();
    if (!matchesArea) return null;
    final target = DriverDashboardRewardData._number(
      data['minCompletedPaidRides'],
    );
    final rawPrizes = data['prizeAmountsIqd'];
    final prizes = rawPrizes is List
        ? rawPrizes
              .whereType<num>()
              .map((n) => n.toInt())
              .where((n) => n > 0)
              .toList()
        : const <int>[];
    if (target == null || target <= 0 || prizes.isEmpty) return null;
    return DriverWeeklyRewardConfig._(
      id: id,
      startsAt: start.toDate(),
      titleAr: '${data['titleAr'] ?? ''}',
      titleEn: '${data['titleEn'] ?? ''}',
      minimumPaidRides: target,
      prizesIqd: prizes,
    );
  }

  DriverDashboardRewardData reward({
    required bool isAr,
    required int? paidRideCount,
  }) => DriverDashboardRewardData(
    title: DriverDashboardRewardData._localized(titleAr, titleEn, isAr),
    amountsIqd: prizesIqd,
    completed: paidRideCount,
    target: minimumPaidRides,
    isWeeklyCompetition: true,
  );
}
