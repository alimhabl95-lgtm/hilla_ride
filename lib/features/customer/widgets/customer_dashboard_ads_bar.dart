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

    return StreamBuilder<AppUser?>(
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
                            height: 118,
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
    final image = theme.imageUrl.trim();
    final gold = slide.title.trim().isNotEmpty ? slide.title.trim() : slide.body.trim();
    final detail = slide.title.trim().isNotEmpty &&
            slide.body.trim().isNotEmpty &&
            slide.body.trim() != gold
        ? slide.body.trim()
        : '';
    final end = Color.lerp(theme.background, const Color(0xFF06382C), 0.28) ??
        theme.background;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: [theme.background, end],
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: theme.background.withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white, width: 1.4),
                    ),
                    child: Text(
                      theme.brand(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    gold,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.accent,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                  if (detail.isNotEmpty || slide.hasProgress) ...[
                    const SizedBox(height: 4),
                    Text(
                      slide.hasProgress
                          ? (slide.earned
                              ? (isAr ? 'مكافأتك جاهزة' : 'Reward ready')
                              : (isAr
                                  ? 'باقيلك ${slide.remaining} مشوار · ${slide.toward}/${slide.target}'
                                  : '${slide.remaining} rides left · ${slide.toward}/${slide.target}'))
                          : detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.text.withValues(alpha: 0.92),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _RewardArtwork(imageUrl: image, accent: theme.accent),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _RewardArtwork extends StatelessWidget {
  const _RewardArtwork({required this.imageUrl, required this.accent});

  final String imageUrl;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    if (imageUrl.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.network(
            imageUrl,
            width: 78,
            height: 78,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _GiftArt(accent: accent),
          ),
        ),
      );
    }
    return _GiftArt(accent: accent);
  }
}

class _GiftArt extends StatelessWidget {
  const _GiftArt({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 92,
      height: 108,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 14,
            right: 10,
            child: Icon(Icons.auto_awesome, color: accent, size: 16),
          ),
          Positioned(
            top: 28,
            left: 8,
            child: Icon(Icons.auto_awesome, color: accent.withValues(alpha: 0.85), size: 12),
          ),
          Icon(Icons.card_giftcard_rounded, size: 62, color: accent),
        ],
      ),
    );
  }
}
