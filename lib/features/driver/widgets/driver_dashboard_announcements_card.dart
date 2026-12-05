import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/utils/announcement_icon.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Android driver idle dashboard — announcement carousel (no admin label).
class DriverDashboardAnnouncementsCard extends StatefulWidget {
  const DriverDashboardAnnouncementsCard({super.key});

  static bool get isSupported => true;

  @override
  State<DriverDashboardAnnouncementsCard> createState() =>
      _DriverDashboardAnnouncementsCardState();
}

class _DriverDashboardAnnouncementsCardState
    extends State<DriverDashboardAnnouncementsCard> {
  final PageController _pageController = PageController();
  Timer? _autoAdvance;
  int _page = 0;
  int _lastSlideCount = 0;

  @override
  void dispose() {
    _autoAdvance?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _scheduleAutoAdvance(int count) {
    _autoAdvance?.cancel();
    if (count <= 1) return;
    _autoAdvance = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_pageController.hasClients) return;
      final next = (_page + 1) % count;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!DriverDashboardAnnouncementsCard.isSupported) {
      return const SizedBox.shrink();
    }

    final appState = context.read<AppState>();
    final service = appState.announcementService;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return StreamBuilder<DriverProfile?>(
      stream: uid.isEmpty
          ? Stream.value(null)
          : appState.driverService.watchDriver(uid),
      builder: (context, driverSnap) {
        final driver = driverSnap.data;
        return StreamBuilder<List<Announcement>>(
          stream: service.watchDriverDashboardAnnouncements(),
          builder: (context, snapshot) {
            final items = snapshot.data ?? const [];
            final rewards = <Announcement>[
              if (driver != null && driver.homeRewardTitle.trim().isNotEmpty)
                Announcement(
                  id: 'home_reward_snippet',
                  audience: 'drivers',
                  title: driver.homeRewardTitle.trim(),
                  body: driver.homeRewardBody.trim(),
                  showOnDriverDashboard: true,
                ),
              ...items.where((item) => (item.promotionId ?? '').trim().isNotEmpty),
            ];
            final notices = items
                .where((item) => (item.promotionId ?? '').trim().isEmpty)
                .take(3)
                .toList();
            final slides = [...rewards, ...notices];
        if (slides.isEmpty) {
          return const SizedBox.shrink();
        }
        if (_lastSlideCount != slides.length) {
          _lastSlideCount = slides.length;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scheduleAutoAdvance(slides.length);
          });
        }

        return Column(
          children: [
            SizedBox(
              height: 132,
              child: PageView.builder(
                controller: _pageController,
                itemCount: slides.length,
                onPageChanged: (index) => setState(() => _page = index),
                itemBuilder: (context, index) {
                  return _AnnouncementSlide(item: slides[index]);
                },
              ),
            ),
            if (slides.length > 1) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < slides.length; i++)
                    Container(
                      width: i == _page ? 10 : 7,
                      height: i == _page ? 10 : 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _page
                            ? AppBrandAssets.brandTeal
                            : AppBrandAssets.brandMuted
                                .withValues(alpha: 0.35),
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
          },
        );
      },
    );
  }
}

class _AnnouncementSlide extends StatelessWidget {
  const _AnnouncementSlide({required this.item});

  final Announcement item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final imageUrl = item.imageUrl?.trim();
    final hasText = item.title.trim().isNotEmpty || item.body.trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        gradient: (item.promotionId ?? '').isNotEmpty || item.id == 'home_reward_snippet'
            ? const LinearGradient(
                colors: [Color(0xFF10243F), Color(0xFF1E3A5F)],
              )
            : LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  const Color(0xFFFFF4E5),
                  AppBrandAssets.brandGold.withValues(alpha: 0.22),
                ],
              ),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          if (imageUrl != null && imageUrl!.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.md),
              child: Image.network(
                imageUrl!,
                width: 88,
                height: 88,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _MegaphoneVisual(iconKey: item.iconKey),
              ),
            )
          else
            _MegaphoneVisual(iconKey: item.iconKey),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: hasText
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if ((item.promotionId ?? '').isNotEmpty ||
                          item.id == 'home_reward_snippet')
                        Text(
                          isAr ? 'مكافآت السائق' : 'Driver rewards',
                          style: const TextStyle(
                            color: Color(0xFFF2C14B),
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      if (item.title.trim().isNotEmpty)
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: (item.promotionId ?? '').isNotEmpty ||
                                    item.id == 'home_reward_snippet'
                                ? Colors.white
                                : AppBrandAssets.brandNavy,
                          ),
                        ),
                      if (item.body.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: (item.promotionId ?? '').isNotEmpty ||
                                    item.id == 'home_reward_snippet'
                                ? const Color(0xFFE7EEF6)
                                : AppBrandAssets.brandNavy.withValues(alpha: 0.85),
                            height: 1.3,
                          ),
                        ),
                      ],
                      if (item.ridesRequired > 0)
                        Text(
                          isAr
                              ? 'الهدف: ${item.ridesRequired} مشوار'
                              : 'Target: ${item.ridesRequired} rides',
                          style: const TextStyle(
                            color: Color(0xFFF2C14B),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          if (item.id != '_placeholder')
            Icon(
              Icons.chevron_right,
              color: AppBrandAssets.brandGoldDark.withValues(alpha: 0.85),
              size: 28,
            ),
        ],
      ),
    );
  }
}

class _DefaultAnnouncementCarousel extends StatelessWidget {
  const _DefaultAnnouncementCarousel();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    return SizedBox(
      height: 132,
      child: _AnnouncementSlide(
        item: Announcement(
          id: '_placeholder',
          audience: 'drivers',
          title: isAr ? 'تنبيهات مهمة' : 'Important updates',
          body: isAr
              ? 'ستظهر هنا الرسائل الجديدة عند نشرها.'
              : 'New messages will show here when they are published.',
          iconKey: 'campaign',
        ),
      ),
    );
  }
}

class _MegaphoneVisual extends StatelessWidget {
  const _MegaphoneVisual({this.iconKey});

  final String? iconKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 88,
      height: 88,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.campaign_rounded,
            size: 72,
            color: AppBrandAssets.brandDanger.withValues(alpha: 0.92),
          ),
          Positioned(
            right: 6,
            top: 18,
            child: Icon(
              announcementIconData(iconKey),
              size: 22,
              color: AppBrandAssets.brandGoldDark,
            ),
          ),
        ],
      ),
    );
  }
}
