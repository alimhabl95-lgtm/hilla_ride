import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/commercial_ad_cache.dart';
import 'package:hilla_ride/core/services/commercial_ad_policy.dart';
import 'package:hilla_ride/core/services/commercial_ads_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:url_launcher/url_launcher.dart';

class CommercialAdBanner extends StatefulWidget {
  const CommercialAdBanner({
    super.key,
    required this.userId,
    required this.districtId,
    required this.areaId,
  });

  final String userId;
  final String districtId;
  final String areaId;

  @override
  State<CommercialAdBanner> createState() => _CommercialAdBannerState();
}

class _CommercialAdBannerState extends State<CommercialAdBanner> {
  final _ads = CommercialAdsController.instance;
  CommercialAd? _ad;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    _ads.addListener(_schedulePick);
    _schedulePick();
  }

  @override
  void didUpdateWidget(CommercialAdBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedulePick();
  }

  @override
  void dispose() {
    _ads.removeListener(_schedulePick);
    super.dispose();
  }

  void _schedulePick() {
    final generation = ++_generation;
    unawaited(_pick(generation));
  }

  String get _province {
    return ServiceAreaCatalog.instance.provinceIdForDistrict(widget.districtId) ?? '';
  }

  Future<void> _pick(int generation) async {
    CommercialAd? chosen;
    for (final ad in _ads.ads) {
      if (_ads.dismissed.contains(ad.id)) continue;
      final count = await _ads.baselineImpressions(widget.userId, ad.id);
      if (generation != _generation) return;
      final eligible = commercialAdIsEligible(
        ad: ad,
        nowUtc: DateTime.now().toUtc(),
        governorateId: _province,
        districtId: widget.districtId,
        areaId: widget.areaId,
        impressionsToday: count,
        popup: false,
        popupSeenThisSession: false,
      );
      if (!eligible) continue;
      chosen = ad;
      break;
    }
    if (!mounted || generation != _generation) return;
    final previous = _ad;
    if (chosen?.presentationKey != previous?.presentationKey || chosen?.id != previous?.id) {
      setState(() => _ad = chosen);
    }
  }

  void _dismiss(CommercialAd ad) {
    _generation++;
    setState(() {
      if (_ad?.id == ad.id) _ad = null;
    });
    unawaited(_ads.noteDismissal(ad.id));
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null || _ads.dismissed.contains(ad.id)) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final height = commercialAdImageHeight(
      ad.bannerSize,
      ad.bannerCustomHeight,
      popup: false,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _AdCard(
        ad: ad,
        isAr: isAr,
        imageHeight: height.toDouble(),
        fit: ad.bannerFit == 'cover' ? BoxFit.cover : BoxFit.contain,
        onClose: () => _dismiss(ad),
        onVisible: () {
          if (_ads.visibleBanners.add(ad.id)) {
            unawaited(_ads.noteImpression(widget.userId, ad));
          }
        },
        onUnavailable: () {
          if (!mounted || _ad?.id != ad.id) return;
          setState(() => _ad = null);
        },
      ),
    );
  }
}

class CommercialAdPopup extends StatefulWidget {
  const CommercialAdPopup({
    super.key,
    required this.userId,
    required this.districtId,
    required this.areaId,
    required this.blocked,
  });

  final String userId;
  final String districtId;
  final String areaId;
  final bool blocked;

  @override
  State<CommercialAdPopup> createState() => _CommercialAdPopupState();
}

class _CommercialAdPopupState extends State<CommercialAdPopup> {
  final _ads = CommercialAdsController.instance;
  CommercialAd? _ad;
  var _generation = 0;
  var _opening = false;

  @override
  void initState() {
    super.initState();
    _ads.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(CommercialAdPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.blocked && _ad != null) {
      setState(() => _ad = null);
    }
    if (!widget.blocked && oldWidget.blocked) _schedule();
  }

  @override
  void dispose() {
    _ads.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (widget.blocked || _opening || _ad != null) return;
    final generation = ++_generation;
    unawaited(_open(generation));
  }

  Future<void> _open(int generation) async {
    if (widget.blocked || _opening || !mounted) return;
    _opening = true;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || widget.blocked || generation != _generation) {
      _opening = false;
      return;
    }
    final province = ServiceAreaCatalog.instance.provinceIdForDistrict(widget.districtId) ?? '';
    CommercialAd? chosen;
    for (final ad in _ads.ads) {
      if (_ads.shownPopups.contains(ad.id) || _ads.dismissed.contains(ad.id)) continue;
      final count = await _ads.baselineImpressions(widget.userId, ad.id);
      if (!mounted || generation != _generation || widget.blocked) {
        _opening = false;
        return;
      }
      if (!commercialAdIsEligible(
        ad: ad,
        nowUtc: DateTime.now().toUtc(),
        governorateId: province,
        districtId: widget.districtId,
        areaId: widget.areaId,
        impressionsToday: count,
        popup: true,
        popupSeenThisSession: false,
      )) {
        continue;
      }
      chosen = ad;
      break;
    }
    _opening = false;
    if (chosen == null || !mounted || widget.blocked || generation != _generation) return;
    _ads.shownPopups.add(chosen.id);
    setState(() => _ad = chosen);
  }

  void _close() {
    final ad = _ad;
    _generation++;
    setState(() => _ad = null);
    if (ad != null) unawaited(_ads.noteDismissal(ad.id));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.blocked) return const SizedBox.shrink();
    final ad = _ad;
    if (ad == null || _ads.dismissed.contains(ad.id)) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final height = commercialAdImageHeight(
      ad.popupSize,
      ad.popupCustomHeight,
      popup: true,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: _AdCard(
        ad: ad,
        isAr: isAr,
        imageHeight: height.toDouble(),
        fit: ad.popupFit == 'cover' ? BoxFit.cover : BoxFit.contain,
        onClose: _close,
        onVisible: () {
          if (_ads.visibleBanners.add('popup:${ad.id}')) {
            unawaited(_ads.noteImpression(widget.userId, ad));
          }
        },
        onUnavailable: () {
          if (!mounted || _ad?.id != ad.id) return;
          setState(() => _ad = null);
        },
      ),
    );
  }
}

class _AdCard extends StatelessWidget {
  const _AdCard({
    required this.ad,
    required this.isAr,
    required this.imageHeight,
    required this.fit,
    required this.onClose,
    required this.onVisible,
    required this.onUnavailable,
  });

  final CommercialAd ad;
  final bool isAr;
  final double imageHeight;
  final BoxFit fit;
  final VoidCallback onClose;
  final VoidCallback onVisible;
  final VoidCallback onUnavailable;

  @override
  Widget build(BuildContext context) {
    final description = ad.description(isAr: isAr);
    return Material(
      color: CustomerPalette.card,
      elevation: 2,
      shadowColor: CustomerPalette.navy.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          InkWell(
            onTap: () => openCommercialAdLink(ad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CommercialImage(
                  key: ValueKey('${ad.id}:${ad.imageUrl}:$imageHeight:${fit.name}'),
                  ad: ad,
                  height: imageHeight,
                  fit: fit,
                  onVisible: onVisible,
                  onUnavailable: onUnavailable,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 56, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ad.title(isAr: isAr),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: CustomerPalette.text,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: CustomerPalette.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        ad.advertiserName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: CustomerPalette.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          PositionedDirectional(
            top: 4,
            end: 4,
            child: _CloseButton(
              tooltip: isAr ? 'إغلاق' : 'Close',
              onPressed: onClose,
            ),
          ),
        ],
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: CustomerPalette.navy,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Tooltip(
          message: tooltip,
          child: const SizedBox(
            width: 48,
            height: 48,
            child: Icon(Icons.close, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _CommercialImage extends StatefulWidget {
  const _CommercialImage({
    super.key,
    required this.ad,
    required this.height,
    required this.fit,
    required this.onVisible,
    required this.onUnavailable,
  });

  final CommercialAd ad;
  final double height;
  final BoxFit fit;
  final VoidCallback onVisible;
  final VoidCallback onUnavailable;

  @override
  State<_CommercialImage> createState() => _CommercialImageState();
}

class _CommercialImageState extends State<_CommercialImage> {
  Uint8List? _bytes;
  var _generation = 0;
  var _reported = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_CommercialImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ad.id != widget.ad.id || oldWidget.ad.imageUrl != widget.ad.imageUrl) {
      _bytes = null;
      _reported = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final bytes = await readCachedCommercialAdImage(widget.ad.id, widget.ad.imageUrl);
    if (!mounted || generation != _generation) return;
    if (bytes == null) {
      widget.onUnavailable();
      return;
    }
    setState(() => _bytes = bytes);
    if (!_reported) {
      _reported = true;
      widget.onVisible();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: ColoredBox(
        color: CustomerPalette.background,
        child: bytes == null
            ? const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : Image.memory(
                bytes,
                fit: widget.fit,
                width: double.infinity,
                height: widget.height,
                alignment: Alignment.center,
              ),
      ),
    );
  }
}

Future<void> openCommercialAdLink(CommercialAd ad) async {
  final uri = commercialAdLink(ad);
  if (uri == null) return;
  CommercialAdsController.instance.noteClick(ad.id);
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
