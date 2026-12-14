import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/home_banner_config.dart';
import 'package:hilla_ride/core/models/reward_progress.dart';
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
    this.imageUrl = '',
    this.ready = false,
    this.startsAt,
    this.expiresAt,
  });

  final String title;
  final String body;
  final String reward;
  final int toward;
  final int target;
  final int remaining;
  final bool earned;
  final String imageUrl;
  final bool ready;
  final DateTime? startsAt;
  final DateTime? expiresAt;

  bool get hasProgress => target > 0;
}

/// Home-screen offers with remaining rides. Replaces the old alerts banner.
class CustomerDashboardAdsBar extends StatefulWidget {
  const CustomerDashboardAdsBar({super.key, this.navyCompact = false});

  final bool navyCompact;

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

  /// Progress cards need the badge, two title lines, the bar, and the counter,
  /// with room under the counter when several offers share the carousel.
  double _cardHeight(BuildContext context, List<_OfferSlide> slides) {
    if (widget.navyCompact) {
      return slides.any((slide) => slide.hasProgress) ? 132 : 104;
    }
    if (!slides.any((slide) => slide.hasProgress)) return 128;
    final scaler = MediaQuery.textScalerOf(context);
    final badge = scaler.scale(14) + 22;
    final title = scaler.scale(18) * 1.35 * 2;
    final counter = scaler.scale(12) * 1.45;
    final height = 12 + badge + 8 + title + 8 + 5 + 8 + counter + 22;
    if (height < 188) return 188;
    if (height > 280) return 280;
    return height;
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
    var windowRides = 0;
    var target = ad.ridesRequired;
    var rewardReady = false;

    final promoId = (ad.promotionId ?? '').trim();
    if (promoId.isNotEmpty) {
      for (final doc in progressDocs) {
        final data = doc.data();
        if ('${data['promotionId'] ?? ''}' != promoId) continue;
        windowRides = (data['windowRides'] as num?)?.toInt() ?? 0;
        rewardReady = data['rewardReady'] == true;
        if (target <= 0) target = (data['target'] as num?)?.toInt() ?? target;
        break;
      }
    }

    final type = ad.promotionType;
    final mentionsFree = ad.localizedReward(isAr).contains('مجاني') ||
        ad.localizedTitle(isAr).contains('مجاني') ||
        ad.localizedBody(isAr).contains('مجاني') ||
        ad.localizedReward(isAr).toLowerCase().contains('free');
    final isFree = target > 0 && (type == 'free_ride_every_n' || (type.isEmpty && mentionsFree));
    final isCash = target > 0 && (type == 'ride_count_cash' || type == 'ride_bonus');
    final progress = rewardProgressView(
      windowRides: windowRides,
      target: target,
      freeRidesRemaining: isFree ? (user?.loyaltyFreeRidesRemaining ?? 0) : 0,
      rewardReady: isFree && rewardReady,
    );
    final toward = progress.toward;
    final remaining = progress.remaining;
    target = progress.target;
    final earned = progress.ready && isFree;
    String title;
    if (earned) {
      title = isAr ? 'مشوارك القادم مجاني' : 'Your next ride is free';
    } else if (target > 0 && remaining > 0 && (isFree || isCash)) {
      title = _remainingLine(
        isAr: isAr,
        remaining: remaining,
        cash: isCash ? ad.localizedReward(isAr) : '',
      );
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
    if (earned) {
      body = isAr ? 'احجز الآن مجاناً' : 'Book now for free.';
    }

    return _OfferSlide(
      title: title,
      body: body,
      reward: ad.localizedReward(isAr),
      toward: toward,
      target: target,
      remaining: remaining,
      earned: earned,
      imageUrl: (ad.imageUrl ?? '').trim(),
      ready: earned && isFree,
      startsAt: ad.startsAt,
      expiresAt: ad.expiresAt,
    );
  }

  String _remainingLine({
    required bool isAr,
    required int remaining,
    required String cash,
  }) {
    if (!isAr) {
      final rides = remaining == 1 ? 'paid ride' : 'paid rides';
      if (cash.isNotEmpty) return '$remaining more $rides to earn $cash';
      return '$remaining more $rides for a free ride';
    }
    final rides = remaining == 1 ? 'مشوار' : 'مشاوير';
    final left = remaining == 1 ? 'باقيلك مشوار واحد' : 'باقيلك $remaining $rides';
    if (cash.isNotEmpty) return '$left وتحصل على $cash';
    return '$left وتحصل على مشوار مجاني';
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

    for (final ad in ads.where((ad) => (ad.promotionId ?? '').trim().isNotEmpty)) {
      if (user != null &&
          !ad.visibleToCustomer(user.createdAt, user.completedRidesCount)) {
        continue;
      }
      if (slides.length >= 6) break;
      final promoId = (ad.promotionId ?? '').trim();
      usedPromo.add(promoId);
      final slide = _progressFor(
        ad: ad,
        user: user,
        progressDocs: progressDocs,
        isAr: isAr,
      );
      slides.add(slide);
    }

    final readySlides = slides.where((slide) => slide.ready).toList();
    if (readySlides.isNotEmpty) {
      slides.removeWhere((slide) => slide.ready);
      slides.insert(0, readySlides.first);
    }
    final hasReady = readySlides.isNotEmpty;
    if (!hasReady && user != null && user.loyaltyFreeRidesRemaining > 0) {
      slides.insert(
        0,
        _OfferSlide(
          title: isAr ? 'مشوارك القادم مجاني' : 'Your next ride is free',
          body: isAr ? 'احجز الآن مجاناً' : 'Book now for free.',
          ready: true,
          earned: true,
        ),
      );
    }

    for (final ad in ads.where((ad) => (ad.promotionId ?? '').trim().isEmpty)) {
      if (slides.length >= 6) break;
      final title = ad.localizedTitle(isAr);
      if (title.isEmpty) continue;
      slides.add(_OfferSlide(
        title: title,
        body: ad.localizedBody(isAr),
        imageUrl: (ad.imageUrl ?? '').trim(),
      ));
    }

    return slides;
  }

  bool _hasPromotionalContent({
    required AppUser? user,
    required List<_OfferSlide> slides,
  }) {
    if (user != null && user.loyaltyFreeRidesRemaining > 0) return true;
    return slides.isNotEmpty;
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
                    final ads = announcementSnap.data ?? const [];
                    final slides = _slides(
                      user: user,
                      ads: ads,
                      progressDocs: progressDocs,
                      isAr: isAr,
                      theme: theme,
                    );
                    if (!_hasPromotionalContent(
                      user: user,
                      slides: slides,
                    )) {
                      return const SizedBox.shrink();
                    }
                    if (_lastSlideCount != slides.length) {
                      _lastSlideCount = slides.length;
                      if (_page >= slides.length) _page = 0;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        if (_pageController.hasClients &&
                            _pageController.page?.round() != _page) {
                          _pageController.jumpToPage(_page);
                        }
                        _scheduleAutoAdvance(slides.length);
                      });
                    }

                    return Padding(
                      padding: widget.navyCompact
                          ? EdgeInsets.zero
                          : const EdgeInsets.fromLTRB(12, 8, 12, 10),
                      child: Column(
                        children: [
                          SizedBox(
                            height: _cardHeight(context, slides),
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: slides.length,
                              onPageChanged: (index) =>
                                  setState(() => _page = index),
                              itemBuilder: (context, index) {
                                final slide = slides[index];
                                if (widget.navyCompact) {
                                  return _NavyOfferCard(slide: slide, isAr: isAr);
                                }
                                return _OfferCard(
                                  slide: slide,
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
                                          ? (widget.navyCompact
                                              ? const Color(0xFFF97316)
                                              : const Color(0xFFE8C872))
                                          : (widget.navyCompact
                                              ? const Color(0xFFFDE6D8)
                                              : const Color(0xFF8FB8B4)),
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
    final image = slide.imageUrl.trim().isNotEmpty
        ? slide.imageUrl.trim()
        : theme.imageUrl.trim();
    final gold = slide.title.trim().isNotEmpty ? slide.title.trim() : slide.body.trim();
    final detail = slide.title.trim().isNotEmpty &&
            slide.body.trim().isNotEmpty &&
            slide.body.trim() != gold
        ? slide.body.trim()
        : '';
    final end = Color.lerp(theme.background, const Color(0xFF06382C), 0.28) ??
        theme.background;
    final card = Container(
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
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 20),
              child: SingleChildScrollView(
                child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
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
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.accent,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      height: 1.2,
                    ),
                  ),
                  if (slide.hasProgress) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: (slide.toward / slide.target).clamp(0, 1),
                        backgroundColor: Colors.white24,
                        color: theme.accent,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${slide.toward}/${slide.target}',
                      maxLines: 1,
                      style: TextStyle(
                        color: theme.text.withValues(alpha: 0.9),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                  if (detail.isNotEmpty && (slide.ready || !slide.hasProgress)) ...[
                    const SizedBox(height: 4),
                    Text(
                      detail,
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
          ),
          _RewardArtwork(imageUrl: image, accent: theme.accent),
          const SizedBox(width: 4),
        ],
      ),
    );
    if (!slide.ready) return card;
    return GestureDetector(
      onTap: () {
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(slide.title),
            content: Text(
              isAr
                  ? 'مشوارك القادم مجاني. عند الحجز تظهر رحلتك الحالية مجانية والسعر صفر دينار. بعد الإكمال تصل أجرة السائق إلى رصيده القابل للسحب، وتتحملها Hello Tuk-Tuk.'
                  : 'Your next ride is free. The fare is 0 IQD. After the trip, Hello Tuk-Tuk pays the driver into their withdrawable balance.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(isAr ? 'حسناً' : 'OK'),
              ),
            ],
          ),
        );
      },
      child: card,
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

class _NavyOfferCard extends StatelessWidget {
  const _NavyOfferCard({required this.slide, required this.isAr});

  final _OfferSlide slide;
  final bool isAr;

  String _day(DateTime value) {
    final local = value.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final title = slide.title.trim().isNotEmpty ? slide.title.trim() : slide.body.trim();
    final detail = slide.body.trim().isNotEmpty && slide.body.trim() != title ? slide.body.trim() : '';
    final reward = slide.reward.trim();
    final start = slide.startsAt;
    final end = slide.expiresAt;
    final dates = [
      if (start != null) _day(start),
      if (end != null) _day(end),
    ].join(' – ');
    final progress = slide.hasProgress ? (slide.toward / slide.target).clamp(0, 1).toDouble() : 0.0;
    final percent = slide.hasProgress ? (progress * 100).round() : 0;
    final card = SizedBox.expand(
      child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF97316)),
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.card_giftcard, color: Color(0xFFF97316), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, height: 1.2),
                ),
              ),
              if (reward.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    reward,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFF97316), fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
          if (slide.hasProgress) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: progress,
                backgroundColor: const Color(0xFF1E293B),
                color: const Color(0xFFF97316),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isAr
                  ? '${slide.toward} / ${slide.target} · $percent%'
                  : '${slide.toward} / ${slide.target} · $percent%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFFDE6D8), fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
          if (dates.isNotEmpty)
            Text(
              dates,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFFDE6D8), fontSize: 12),
            ),
          if (detail.isNotEmpty)
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
        ],
      ),
      ),
    ),
    );
    if (!slide.ready) return card;
    return GestureDetector(
      onTap: () {
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(slide.title),
            content: Text(
              isAr
                  ? 'مشوارك القادم مجاني. عند الحجز تظهر رحلتك الحالية مجانية والسعر صفر دينار. بعد الإكمال تصل أجرة السائق إلى رصيده القابل للسحب، وتتحملها Hello Tuk-Tuk.'
                  : 'Your next ride is free. The fare is 0 IQD. After the trip, Hello Tuk-Tuk pays the driver into their withdrawable balance.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(isAr ? 'حسناً' : 'OK'),
              ),
            ],
          ),
        );
      },
      child: card,
    );
  }
}
