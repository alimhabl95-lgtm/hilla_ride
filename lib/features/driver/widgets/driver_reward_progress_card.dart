import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/reward_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:provider/provider.dart';

/// Live driver-reward progress. Hidden when no wallet campaign applies.
class DriverRewardProgressCard extends StatelessWidget {
  const DriverRewardProgressCard({super.key, required this.driverId});

  final String driverId;

  @override
  Widget build(BuildContext context) {
    if (driverId.isEmpty) return const SizedBox.shrink();
    final rewards = context.read<AppState>().rewardService;
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    return StreamBuilder<List<RewardCampaign>>(
      stream: rewards.watchActiveCampaigns(),
      builder: (context, campaignSnap) {
        final now = DateTime.now();
        final campaigns = (campaignSnap.data ?? const <RewardCampaign>[])
            .where((campaign) => _isLive(campaign, now))
            .where((campaign) =>
                campaign.reward.type == RewardType.walletCredit ||
                campaign.reward.type == RewardType.bonus)
            .where((campaign) =>
                campaign.eligibleDriverIds.isEmpty ||
                campaign.eligibleDriverIds.contains(driverId))
            .toList();
        return StreamBuilder<List<RewardProgress>>(
          stream: rewards.watchDriverProgress(driverId),
          builder: (context, progressSnap) {
            return StreamBuilder<List<RewardGrant>>(
              stream: rewards.watchDriverGrants(driverId),
              builder: (context, grantSnap) {
                final progress = progressSnap.data ?? const <RewardProgress>[];
                final grants = grantSnap.data ?? const <RewardGrant>[];
                return StreamBuilder<List<Announcement>>(
                  stream: context
                      .read<AppState>()
                      .announcementService
                      .watchDriverDashboardAnnouncements(),
                  builder: (context, adSnap) {
                    final livePromotionIds = {
                      for (final ad in adSnap.data ?? const <Announcement>[])
                        if ((ad.promotionId ?? '').trim().isNotEmpty)
                          ad.promotionId!.trim(),
                    };
                    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('promotionProgress')
                      .where('userId', isEqualTo: driverId)
                      .limit(20)
                      .snapshots(),
                  builder: (context, promoSnap) {
                    final promoRows = (promoSnap.data?.docs ?? const [])
                        .where((doc) {
                          final data = doc.data();
                          final promotionId = '${data['promotionId'] ?? ''}'.trim();
                          return data['audience'] == 'driver' &&
                              promotionId.isNotEmpty &&
                              livePromotionIds.contains(promotionId) &&
                              ((data['target'] as num?)?.toInt() ?? 0) > 0;
                        })
                        .toList();
                    if (campaigns.isEmpty && promoRows.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  child: Column(
                    children: [
                      for (final campaign in campaigns.take(2))
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _CampaignProgress(
                            campaign: campaign,
                            progress: progress
                                .where((item) => item.campaignId == campaign.id)
                                .firstOrNull,
                            pending: grants.any(
                              (grant) =>
                                  grant.campaignId == campaign.id &&
                                  grant.status == 'pending',
                            ),
                            isAr: isAr,
                          ),
                        ),
                      for (final doc in promoRows.take(2))
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _PromoProgress(data: doc.data(), isAr: isAr),
                        ),
                    ],
                  ),
                );
                  },
                );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  bool _isLive(RewardCampaign campaign, DateTime now) {
    if (campaign.startAt != null && now.isBefore(campaign.startAt!)) {
      return false;
    }
    if (campaign.endAt != null && now.isAfter(campaign.endAt!)) return false;
    return true;
  }
}

class _CampaignProgress extends StatelessWidget {
  const _CampaignProgress({
    required this.campaign,
    required this.progress,
    required this.pending,
    required this.isAr,
  });

  final RewardCampaign campaign;
  final RewardProgress? progress;
  final bool pending;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final target = campaign.conditions
        .where((condition) => condition.type == RewardConditionType.completedTrips)
        .map((condition) => condition.value.round())
        .firstOrNull;
    final done = progress?.tripsTowardNext ?? 0;
    final shown = target == null || target <= 0
        ? done
        : done > target
            ? target
            : done;
    final fraction = target == null || target <= 0 ? 0.0 : (shown / target).clamp(0.0, 1.0);
    final amount = const FareService().formatIqd(
      campaign.reward.amountIqd,
      locale: isAr ? 'ar' : 'en',
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            campaign.titleForLocale(isAr).isEmpty
                ? (isAr ? 'مكافأة السائق' : 'Driver reward')
                : campaign.titleForLocale(isAr),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppBrandAssets.brandNavy,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            target == null
                ? (isAr ? 'المكافأة $amount' : 'Reward $amount')
                : (isAr
                    ? '$shown / $target مشاوير مكتملة • $amount'
                    : '$shown / $target completed rides • $amount'),
          ),
          if (target != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 8,
                backgroundColor: AppBrandAssets.brandGold.withValues(alpha: 0.25),
                color: AppBrandAssets.brandTeal,
              ),
            ),
          ],
          if (pending) ...[
            const SizedBox(height: 8),
            Text(
              isAr ? 'بانتظار موافقة الإدارة' : 'Waiting for admin approval',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}

class _PromoProgress extends StatelessWidget {
  const _PromoProgress({required this.data, required this.isAr});

  final Map<String, dynamic> data;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final target = (data['target'] as num?)?.toInt() ?? 0;
    final windowRides = (data['windowRides'] as num?)?.toInt() ?? 0;
    final pendingAmount = (data['pendingRewardIqd'] as num?)?.toInt() ?? 0;
    final toward = target <= 0
        ? windowRides
        : pendingAmount > 0
            ? target
            : windowRides % target;
    final shown = target <= 0 ? toward : (toward > target ? target : toward);
    final fraction = target <= 0 ? 0.0 : (shown / target).clamp(0.0, 1.0);
    final title = '${data['titleAr'] ?? data['pendingTitleAr'] ?? ''}'.trim();
    final rewardAmount = (data['rewardAmountIqd'] as num?)?.toInt() ?? pendingAmount;
    final amount = rewardAmount > 0
        ? const FareService().formatIqd(rewardAmount, locale: isAr ? 'ar' : 'en')
        : '';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title.isEmpty ? (isAr ? 'مكافأة السائق' : 'Driver reward') : title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppBrandAssets.brandNavy,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? '$shown / $target مشاوير مكتملة${amount.isEmpty ? '' : ' • $amount'}'
                : '$shown / $target completed rides${amount.isEmpty ? '' : ' • $amount'}',
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              backgroundColor: AppBrandAssets.brandGold.withValues(alpha: 0.25),
              color: AppBrandAssets.brandTeal,
            ),
          ),
          if (pendingAmount > 0) ...[
            const SizedBox(height: 8),
            Text(
              isAr ? 'بانتظار موافقة الإدارة' : 'Waiting for admin approval',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}
