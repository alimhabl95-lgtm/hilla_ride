import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/home_banner_config.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class _OfferSlide {
  const _OfferSlide({
    required this.title,
    required this.body,
    this.reward = '',
    this.toward = 0,
    this.target = 0,
    this.remaining = 0,
    this.earned = false,
  });

  final String title;
  final String body;
  final String reward;
  final int toward;
  final int target;
  final int remaining;
  final bool earned;

  bool get hasProgress => target > 0;
}

/// Home-screen offers with remaining rides. Replaces the old alerts banner.
class CustomerDashboardAdsBar extends StatefulWidget {
  const CustomerDashboardAdsBar({super.key});

  static bool get isSupported => true;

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

  _OfferSlide _progressFor({
    required Announcement ad,
    required AppUser? user,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> progressDocs,
    required bool isAr,
  }) {
    var toward = 0;
    var target = ad.ridesRequired;
    var remaining = target;

    final promoId = (ad.promotionId ?? '').trim();
    if (promoId.isNotEmpty) {
      for (final doc in progressDocs) {
        final data = doc.data();
        if ('${data['promotionId'] ?? ''}' != promoId) continue;
        target = (data['target'] as num?)?.toInt() ?? target;
        final windowRides = (data['windowRides'] as num?)?.toInt() ?? 0;
        if (target > 0) {
          toward = windowRides % target;
          if (toward == 0 && windowRides > 0) toward = target;
          remaining = toward >= target ? 0 : (target - toward);
        }
        break;
      }
    }

    if (target <= 0 && user != null && user.homeRewardBody.trim().isNotEmpty) {
      return _OfferSlide(
        title: ad.title.trim().isNotEmpty ? ad.title.trim() : user.homeRewardTitle,
        body: user.homeRewardBody,
      );
    }

    final earned = target > 0 && remaining == 0 && toward > 0;
    final n = target > 0 ? target : ad.ridesRequired;
    final type = ad.promotionType;
    String title;
    final mentionsFree = ad.localizedReward(isAr).contains('مجاني') ||
        ad.localizedTitle(isAr).contains('مجاني') ||
        ad.localizedBody(isAr).contains('مجاني') ||
        ad.localizedReward(isAr).toLowerCase().contains('free');
    if (n > 0 && (type == 'free_ride_every_n' || (type.isEmpty && mentionsFree))) {
      title = isAr ? 'كل $n مشاوير، مشوار علينا!' : 'Every $n rides, one is on us!';
    } else if (n > 0 && type == 'ride_count_cash') {
      final reward = ad.localizedReward(isAr);
      title = isAr
          ? 'كل $n مشاوير، تربح $reward'
          : 'Every $n rides, earn $reward';
    } else if (type == 'discount' && ad.localizedReward(isAr).isNotEmpty) {
      final reward = ad.localizedReward(isAr);
      title = isAr ? 'خصم $reward' : reward;
    } else {
      title = ad.localizedTitle(isAr);
    }
    var body = ad.localizedBody(isAr);
    final first = ad.firstRegisteredCount ?? 0;
    if (body.isEmpty && first > 0) {
      body = isAr
          ? 'عرض خاص لأول $first زبون يسجل بالتطبيق'
          : 'A special offer for the first $first customers who register';
    }
    if (earned && user != null && user.loyaltyFreeRidesRemaining > 0) {
      body = isAr ? 'مكافأتك جاهزة للاستخدام.' : 'Your reward is ready to use.';
    }

    return _OfferSlide(
      title: title,
      body: body,
      reward: ad.localizedReward(isAr),
      toward: toward,
      target: target,
      remaining: remaining,
      earned: earned || (user != null && user.loyaltyFreeRidesRemaining > 0 && remaining == 0),
    );
  }

  List<_OfferSlide> _slides({
    required AppUser? user,
    required List<Announcement> ads,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> progressDocs,
    required bool isAr,
    required HomeBannerSide theme,
  }) {
    final slides = <_OfferSlide>[];
    final usedPromo = <String>{};

    if (user != null && user.loyaltyFreeRidesRemaining > 0) {
      final n = user.loyaltyFreeRidesRemaining;
      slides.add(_OfferSlide(
        title: isAr ? 'مشوارك المجاني جاهز' : 'Your free ride is ready',
        body: isAr
            ? (n == 1
                ? 'احجز الآن — هذه الرحلة مجانية.'
                : 'لديك $n مشاوير مجانية. احجز الآن.')
            : (n == 1
                ? 'Book now — this trip is free.'
                : 'You have $n free rides. Book now.'),
      ));
    }

    for (final ad in ads.where((ad) => (ad.promotionId ?? '').trim().isNotEmpty)) {
      if (user != null &&
          !ad.visibleToCustomer(user.createdAt, user.completedRidesCount)) {
        continue;
      }
      if (slides.length >= 6) break;
      final promoId = (ad.promotionId ?? '').trim();
      usedPromo.add(promoId);
      slides.add(_progressFor(
        ad: ad,
        user: user,
        progressDocs: progressDocs,
        isAr: isAr,
      ));
    }

    if (slides.isEmpty && user != null && user.homeRewardTitle.trim().isNotEmpty) {
      slides.add(_OfferSlide(
        title: user.homeRewardTitle.trim(),
        body: user.homeRewardBody.trim(),
      ));
    }

    for (final ad in ads.where((ad) => (ad.promotionId ?? '').trim().isEmpty)) {
      if (slides.length >= 6) break;
      final title = ad.localizedTitle(isAr);
      if (title.isEmpty) continue;
      slides.add(_OfferSlide(title: title, body: ad.localizedBody(isAr)));
    }

    for (final doc in progressDocs) {
      final data = doc.data();
      final promoId = '${data['promotionId'] ?? ''}';
      if (promoId.isNotEmpty && usedPromo.contains(promoId)) continue;
      final target = (data['target'] as num?)?.toInt() ?? 0;
      if (target <= 0) continue;
      final windowRides = (data['windowRides'] as num?)?.toInt() ?? 0;
      var toward = windowRides % target;
      if (toward == 0 && windowRides > 0) toward = target;
      final remaining = toward >= target ? 0 : (target - toward);
      if (remaining <= 0) continue;
      slides.add(_OfferSlide(
        title: isAr ? 'عرض الإدارة' : 'Management offer',
        body: isAr
            ? 'أكملت $toward من $target مشوار — باقي $remaining'
            : '$toward of $target rides — $remaining left',
        toward: toward,
        target: target,
        remaining: remaining,
      ));
    }

    if (slides.isEmpty) {
      slides.add(_OfferSlide(
        title: theme.title(isAr),
        body: theme.body(isAr),
      ));
    }

    return slides;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final appState = context.read<AppState>();
    final service = appState.announcementService;

    return Material(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: StreamBuilder<AppUser?>(
          stream: appState.authService.watchCurrentProfile(),
          builder: (context, userSnap) {
            final user = userSnap.data;
            return StreamBuilder<List<Announcement>>(
              stream: service.watchCustomerDashboardAnnouncements(),
              builder: (context, announcementSnap) {
                return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .doc('config/homeBanners')
                      .snapshots(),
                  builder: (context, bannerSnap) {
                    final theme = bannerSnap.hasError
                        ? HomeBannerConfig.defaults().customer
                        : HomeBannerConfig.fromMap(bannerSnap.data?.data()).customer;
                    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: user == null
                      ? null
                      : FirebaseFirestore.instance
                          .collection('promotionProgress')
                          .where('userId', isEqualTo: user.uid)
                          .limit(20)
                          .snapshots(),
                  builder: (context, progressSnap) {
                    final progressDocs = (progressSnap.data?.docs ?? const [])
                        .where((d) {
                          final audience = '${d.data()['audience'] ?? ''}';
                          return audience.isEmpty || audience == 'customer';
                        })
                        .toList();
                    final slides = _slides(
                      user: user,
                      ads: announcementSnap.data ?? const [],
                      progressDocs: progressDocs,
                      isAr: isAr,
                      theme: theme,
                    );
                    if (_lastSlideCount != slides.length) {
                      _lastSlideCount = slides.length;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _scheduleAutoAdvance(slides.length);
                      });
                    }

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 210,
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: slides.length,
                              onPageChanged: (index) =>
                                  setState(() => _page = index),
                              itemBuilder: (context, index) {
                                return _OfferCard(
                                  slide: slides[index],
                                  isAr: isAr,
                                  theme: theme,
                                );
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
                                          ? const Color(0xFFE8C872)
                                          : const Color(0xFF8FB8B4),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                              ],
                            ),
                          ],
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
        ),
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.slide,
    required this.isAr,
    required this.theme,
  });

  final _OfferSlide slide;
  final bool isAr;
  final HomeBannerSide theme;

  @override
  Widget build(BuildContext context) {
    final progress = slide.hasProgress
        ? (slide.toward / slide.target).clamp(0.0, 1.0)
        : 0.0;
    final count = '${slide.toward} / ${slide.target}';
    final track = Color.lerp(theme.background, Colors.white, 0.35) ?? theme.accent;
    final image = theme.imageUrl.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        color: theme.background,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          Row(
            textDirection: TextDirection.ltr,
            children: [
              Expanded(
                child: Text(
                  theme.brand(isAr),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (image.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    image,
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.card_giftcard, color: theme.accent, size: 28),
                  ),
                )
              else
                Icon(Icons.card_giftcard, color: theme.accent, size: 28),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            slide.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.accent,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          if (slide.body.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              slide.body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ],
          const Spacer(),
          if (slide.hasProgress) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: track,
                  color: theme.accent,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              textDirection: TextDirection.ltr,
              children: [
                Text(
                  slide.earned
                      ? (isAr ? 'مكافأتك جاهزة' : 'Reward ready')
                      : (isAr
                          ? 'باقيلك ${slide.remaining} مشوار'
                          : '${slide.remaining} rides left'),
                  style: TextStyle(
                    color: theme.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  count,
                  style: TextStyle(
                    color: theme.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
