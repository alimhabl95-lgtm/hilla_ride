import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/commercial_ad_cache.dart';
import 'package:hilla_ride/core/services/commercial_ad_policy.dart';
import 'package:hilla_ride/core/services/commercial_ads_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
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
  var _picking = false;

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
    if (_picking) return;
    _picking = true;
    unawaited(_pick().whenComplete(() => _picking = false));
  }

  String get _province {
    return ServiceAreaCatalog.instance.provinceIdForDistrict(widget.districtId) ?? '';
  }

  Future<void> _pick() async {
    CommercialAd? chosen;
    for (final ad in _ads.ads) {
      if (_ads.dismissed.contains(ad.id)) continue;
      final count = await _ads.baselineImpressions(widget.userId, ad.id);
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
    if (!mounted) return;
    if (chosen?.id != _ad?.id) setState(() => _ad = chosen);
    final ad = chosen;
    if (ad != null && _ads.visibleBanners.add(ad.id)) {
      unawaited(_ads.noteImpression(widget.userId, ad));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return const SizedBox.shrink();
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            InkWell(
              onTap: () => openCommercialAdLink(ad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 148,
                    child: _CommercialImage(ad: ad),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 44, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ad.title(isAr: isAr),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ad.advertiserName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFF4B5563)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              top: 8,
              end: 8,
              child: _CloseButton(
                tooltip: isAr ? 'إغلاق' : 'Close',
                onPressed: () => _ads.noteDismissal(ad.id),
              ),
            ),
          ],
        ),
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
    if (!widget.blocked && oldWidget.blocked) _schedule();
  }

  @override
  void dispose() {
    _ads.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (widget.blocked || _opening) return;
    unawaited(_open());
  }

  Future<void> _open() async {
    if (widget.blocked || _opening || !mounted) return;
    _opening = true;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || widget.blocked || ModalRoute.of(context)?.isCurrent != true) {
      _opening = false;
      return;
    }
    final province = ServiceAreaCatalog.instance.provinceIdForDistrict(widget.districtId) ?? '';
    CommercialAd? chosen;
    for (final ad in _ads.ads) {
      if (_ads.shownPopups.contains(ad.id) || _ads.dismissed.contains(ad.id)) continue;
      final count = await _ads.baselineImpressions(widget.userId, ad.id);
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
    final ad = chosen;
    if (ad == null || !mounted || widget.blocked || ModalRoute.of(context)?.isCurrent != true) {
      _opening = false;
      return;
    }
    _ads.shownPopups.add(ad.id);
    unawaited(_ads.noteImpression(widget.userId, ad));
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                InkWell(
                  onTap: () => openCommercialAdLink(ad),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: _CommercialImage(ad: ad),
                  ),
                ),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: _CloseButton(
                    tooltip: isAr ? 'إغلاق' : 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ad.title(isAr: isAr),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(ad.advertiserName),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await _ads.notePopupClosed(ad.id);
    _opening = false;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black87,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: const Icon(Icons.close, color: Colors.white, size: 26),
      ),
    );
  }
}

class _CommercialImage extends StatefulWidget {
  const _CommercialImage({required this.ad});

  final CommercialAd ad;

  @override
  State<_CommercialImage> createState() => _CommercialImageState();
}

class _CommercialImageState extends State<_CommercialImage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final bytes = await readCachedCommercialAdImage(widget.ad.id, widget.ad.imageUrl);
    if (!mounted || bytes == null) return;
    setState(() => _bytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(bytes, fit: BoxFit.cover, width: double.infinity);
    }
    return Image.network(
      widget.ad.imageUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      errorBuilder: (_, _, _) => const SizedBox(height: 120),
    );
  }
}

Future<void> openCommercialAdLink(CommercialAd ad) async {
  final uri = commercialAdLink(ad);
  if (uri == null) return;
  CommercialAdsController.instance.noteClick(ad.id);
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
