import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/utils/native_mobile_platform.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class _AdSlide {
  const _AdSlide({required this.title, required this.body});
  final String title;
  final String body;
}

/// Compact management ads / notices bar on the customer home card.
/// Shows management offers and the customer's own award progress.
class CustomerDashboardAdsBar extends StatefulWidget {
  const CustomerDashboardAdsBar({super.key});

  static bool get isSupported => isNativeMobileApp;

  @override
  State<CustomerDashboardAdsBar> createState() =>
      _CustomerDashboardAdsBarState();
}

class _CustomerDashboardAdsBarState extends State<CustomerDashboardAdsBar> {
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

  List<_AdSlide> _awardSlides(AppUser? user, List<QueryDocumentSnapshot<Map<String, dynamic>>> progressDocs, bool isAr) {
    if (user == null) return const [];
    final slides = <_AdSlide>[];

    if (user.loyaltyFreeRidesRemaining > 0) {
      final n = user.loyaltyFreeRidesRemaining;
      slides.add(_AdSlide(
        title: isAr ? 'مشاويرك المجانية' : 'Your free rides',
        body: isAr
            ? (n == 1 ? 'لديك مشوار مجاني واحد جاهز للاستخدام.' : 'لديك $n مشاوير مجانية جاهزة للاستخدام.')
            : (n == 1 ? 'You have 1 free ride ready to use.' : 'You have $n free rides ready to use.'),
      ));
    }

    if (user.hasActivePromo) {
      final left = (user.promoRidesLimit - user.promoRidesUsed).clamp(0, 999);
      slides.add(_AdSlide(
        title: isAr ? 'خصمك الحالي' : 'Your current discount',
        body: isAr
            ? 'كود ${user.promoCode} — متبقّى $left مشوار.'
            : 'Code ${user.promoCode} — $left ride${left == 1 ? '' : 's'} left.',
      ));
    }

    for (final doc in progressDocs) {
      final data = doc.data();
      final target = (data['target'] as num?)?.toInt() ?? 0;
      if (target <= 0) continue;
      final windowRides = (data['windowRides'] as num?)?.toInt() ?? 0;
      final current = windowRides % target;
      final remaining = current == 0 && windowRides > 0 ? 0 : (target - current);
      if (remaining <= 0) continue;
      slides.add(_AdSlide(
        title: isAr ? 'تقدّمك نحو المكافأة' : 'Your reward progress',
        body: isAr
            ? 'أكملت $current من $target مشوار. باقي $remaining.'
            : '$current of $target rides done. $remaining to go.',
      ));
    }

    return slides;
  }

  @override
  Widget build(BuildContext context) {
    if (!CustomerDashboardAdsBar.isSupported) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final appState = context.read<AppState>();
    final service = appState.announcementService;

    return StreamBuilder<AppUser?>(
      stream: appState.authService.watchCurrentProfile(),
      builder: (context, userSnap) {
        final user = userSnap.data;
        return StreamBuilder<List<Announcement>>(
          stream: service.watchCustomerDashboardAnnouncements(),
          builder: (context, announcementSnap) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: user == null
                  ? null
                  : FirebaseFirestore.instance
                      .collection('promotionProgress')
                      .where('userId', isEqualTo: user.uid)
                      .limit(10)
                      .snapshots(),
              builder: (context, progressSnap) {
                final progressDocs = (progressSnap.data?.docs ?? const [])
                    .where((d) => d.data()['audience'] == 'customer')
                    .toList();
                final awards = _awardSlides(user, progressDocs, isAr);
                final ads = (announcementSnap.data ?? const [])
                    .take(5)
                    .map((a) => _AdSlide(title: a.title, body: a.body))
                    .toList();
                final slides = [...awards, ...ads];

                if (slides.isEmpty) {
                  return _AdsCard(
                    title: isAr ? 'تنبيهات الإدارة' : 'Management updates',
                    body: isAr
                        ? 'ستظهر هنا عروض وخصومات الإدارة ومكافآتك.'
                        : 'Offers from management and your rewards appear here.',
                  );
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
                      height: 78,
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: slides.length,
                        onPageChanged: (index) => setState(() => _page = index),
                        itemBuilder: (context, index) {
                          final item = slides[index];
                          return _AdsCard(title: item.title, body: item.body);
                        },
                      ),
                    ),
                    if (slides.length > 1) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < slides.length; i++)
                            Container(
                              width: i == _page ? 14 : 6,
                              height: 6,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: i == _page
                                    ? AppBrandAssets.brandTeal
                                    : AppBrandAssets.brandBorder,
                                borderRadius: BorderRadius.circular(99),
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
      },
    );
  }
}

class _AdsCard extends StatelessWidget {
  const _AdsCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF3E8), Color(0xFFFFE8D6)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppBrandAssets.brandNavy,
              fontSize: 14,
            ),
          ),
          if (body.trim().isNotEmpty)
            Text(
              body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppBrandAssets.brandMuted,
                fontSize: 12,
                height: 1.25,
              ),
            ),
        ],
      ),
    );
  }
}
