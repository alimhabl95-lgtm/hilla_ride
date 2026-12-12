import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/reward_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/driver/screens/driver_rewards_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_reward_data.dart';
import 'package:provider/provider.dart';

class DriverRewardProgressCard extends StatefulWidget {
  const DriverRewardProgressCard({super.key, required this.driver});

  final DriverProfile driver;

  @override
  State<DriverRewardProgressCard> createState() =>
      _DriverRewardProgressCardState();
}

class _DriverRewardProgressCardState extends State<DriverRewardProgressCard> {
  late final _firestore = FirebaseFirestore.instance;
  late final Stream<List<RewardCampaign>> _campaigns;
  late final Stream<List<Announcement>> _announcements;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _competitions;
  late Stream<List<RewardProgress>> _progress;
  late Stream<List<RewardGrant>> _grants;
  late Stream<QuerySnapshot<Map<String, dynamic>>> _promotions;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _campaigns = app.rewardService.watchActiveCampaigns();
    _announcements = app.announcementService
        .watchDriverDashboardAnnouncements();
    _competitions = _firestore
        .collection('competitions')
        .where('audienceKey', isEqualTo: 'driver_visible')
        .limit(20)
        .snapshots();
    _bindDriver();
  }

  @override
  void didUpdateWidget(covariant DriverRewardProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.driver.uid != widget.driver.uid) _bindDriver();
  }

  void _bindDriver() {
    final rewards = context.read<AppState>().rewardService;
    final uid = widget.driver.uid;
    _progress = rewards.watchDriverProgress(uid);
    _grants = rewards.watchDriverGrants(uid);
    _promotions = _firestore
        .collection('promotionProgress')
        .where('userId', isEqualTo: uid)
        .limit(20)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    final driver = widget.driver;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<List<RewardCampaign>>(
      stream: _campaigns,
      builder: (context, campaigns) => StreamBuilder<List<RewardProgress>>(
        stream: _progress,
        builder: (context, progress) => StreamBuilder<List<RewardGrant>>(
          stream: _grants,
          builder: (context, grants) => StreamBuilder<List<Announcement>>(
            stream: _announcements,
            builder: (context, announcements) => StreamBuilder(
              stream: _promotions,
              builder: (context, promotions) {
                final now = DateTime.now();
                final rows =
                    (campaigns.data ?? const <RewardCampaign>[]).toList()
                      ..sort((a, b) => b.priority.compareTo(a.priority));
                final livePromotionIds = {
                  for (final ad in announcements.data ?? const <Announcement>[])
                    if ((ad.promotionId ?? '').trim().isNotEmpty)
                      ad.promotionId!.trim(),
                };
                final rewards = [
                  ...rows
                      .map(
                        (campaign) => DriverDashboardRewardData.fromCampaign(
                          campaign: campaign,
                          driver: driver,
                          progress: progress.data
                              ?.where((p) => p.campaignId == campaign.id)
                              .firstOrNull,
                          progressLoaded: progress.hasData,
                          pending:
                              grants.data?.any(
                                (g) =>
                                    g.campaignId == campaign.id &&
                                    g.status == 'pending',
                              ) ??
                              false,
                          now: now,
                          isAr: isAr,
                        ),
                      )
                      .whereType<DriverDashboardRewardData>()
                      .take(2),
                  ...(promotions.data?.docs ?? const [])
                      .map(
                        (doc) =>
                            DriverDashboardRewardData.fromPromotionProgress(
                              doc.data(),
                              livePromotionIds: livePromotionIds,
                              isAr: isAr,
                            ),
                      )
                      .whereType<DriverDashboardRewardData>()
                      .take(2),
                ];
                final catalog = ServiceAreaCatalog.instance;
                return ListenableBuilder(
                  listenable: catalog,
                  builder: (context, _) => StreamBuilder(
                    stream: _competitions,
                    builder: (context, competitions) {
                      final weekly =
                          (competitions.data?.docs ?? const [])
                              .map(
                                (doc) =>
                                    DriverWeeklyRewardConfig.fromActiveCompetition(
                                      doc.id,
                                      doc.data(),
                                      driver: driver,
                                      provinceId:
                                          catalog.provinceIdForDistrict(
                                            driver.assignedDistrictId,
                                          ) ??
                                          '',
                                      now: DateTime.now(),
                                    ),
                              )
                              .whereType<DriverWeeklyRewardConfig>()
                              .toList()
                            ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

                      return DriverDashboardRewards(
                        rewards: rewards,
                        weekly: weekly.isEmpty
                            ? null
                            : _WeeklyRewardEntry(
                                key: ValueKey((weekly.first.id, driver.uid)),
                                config: weekly.first,
                                driverId: driver.uid,
                              ),
                        onDetails: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => DriverRewardsScreen(driver: driver),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _WeeklyRewardEntry extends StatefulWidget {
  const _WeeklyRewardEntry({
    super.key,
    required this.config,
    required this.driverId,
  });

  final DriverWeeklyRewardConfig config;
  final String driverId;

  @override
  State<_WeeklyRewardEntry> createState() => _WeeklyRewardEntryState();
}

class _WeeklyRewardEntryState extends State<_WeeklyRewardEntry> {
  late final _entry = FirebaseFirestore.instance
      .collection('competitions')
      .doc(widget.config.id)
      .collection('entries')
      .doc(widget.driverId)
      .snapshots();

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _entry,
      builder: (context, snapshot) => _RewardRow(
        data: widget.config.reward(
          isAr: isAr,
          paidRideCount: snapshot.hasData
              ? (snapshot.data?.data()?['paidRideCount'] as num?)?.toInt() ?? 0
              : null,
        ),
      ),
    );
  }
}

class DriverDashboardRewards extends StatelessWidget {
  const DriverDashboardRewards({
    super.key,
    required this.rewards,
    this.weekly,
    required this.onDetails,
  });

  final List<DriverDashboardRewardData> rewards;
  final Widget? weekly;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    if (rewards.isEmpty && weekly == null) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Material(
        color: CustomerPalette.navy,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.emoji_events_outlined,
                    color: CustomerPalette.orange,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr ? 'المكافآت' : 'Rewards',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: onDetails,
                    child: Text(isAr ? 'التفاصيل' : 'Details'),
                  ),
                ],
              ),
              for (final reward in rewards) _RewardRow(data: reward),
              ?weekly,
            ],
          ),
        ),
      ),
    );
  }
}

class _RewardRow extends StatelessWidget {
  const _RewardRow({required this.data});

  final DriverDashboardRewardData data;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    const fare = FareService();
    final amount = data.amountsIqd
        .map((amount) => fare.formatIqd(amount, locale: isAr ? 'ar' : 'en'))
        .join(' · ');
    final muted = Colors.white.withValues(alpha: 0.8);
    final hasProgress = data.fraction != null;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.isWeeklyCompetition)
            Text(
              isAr ? 'مسابقة أسبوعية' : 'Weekly competition',
              style: const TextStyle(color: CustomerPalette.orange),
            ),
          if (data.title.isNotEmpty)
            Text(data.title, style: const TextStyle(color: Colors.white)),
          Text(
            data.isWeeklyCompetition
                ? (isAr ? 'الجوائز: $amount' : 'Prizes: $amount')
                : amount,
            style: TextStyle(color: muted, fontWeight: FontWeight.w700),
          ),
          if (data.target != null)
            Text(
              data.isWeeklyCompetition
                  ? (isAr
                        ? '${data.completed ?? '—'} / ${data.target} رحلات مدفوعة للتأهل'
                        : '${data.completed ?? '—'} / ${data.target} paid rides to qualify')
                  : (isAr
                        ? '${data.completed ?? '—'} / ${data.target} رحلات مكتملة'
                        : '${data.completed ?? '—'} / ${data.target} completed rides'),
              style: TextStyle(color: muted),
            ),
          if (hasProgress) ...[
            const SizedBox(height: 5),
            LinearProgressIndicator(
              value: data.fraction,
              minHeight: 5,
              borderRadius: BorderRadius.circular(99),
              color: CustomerPalette.orange,
              backgroundColor: CustomerPalette.navySecondary,
            ),
          ],
          if (data.pending)
            Text(
              isAr ? 'بانتظار موافقة الإدارة' : 'Waiting for admin approval',
              style: TextStyle(color: muted),
            ),
        ],
      ),
    );
  }
}
