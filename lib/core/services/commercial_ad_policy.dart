import 'package:hilla_ride/core/models/commercial_ad.dart';

/// Iraq has no daylight-saving change. Advertisement hours use this offset.
const commercialAdIraqOffset = Duration(hours: 3);

DateTime commercialAdIraqNow(DateTime nowUtc) {
  return nowUtc.toUtc().add(commercialAdIraqOffset);
}

String commercialAdIraqDay(DateTime nowUtc) {
  final local = commercialAdIraqNow(nowUtc);
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
}

bool commercialAdWithinHours({
  required int minuteOfDay,
  required int startMinute,
  required int endMinute,
}) {
  final start = startMinute.clamp(0, 1440);
  final end = endMinute.clamp(0, 1440);
  if (start == end || (start == 0 && end >= 1440)) return true;
  if (end > start) return minuteOfDay >= start && minuteOfDay < end;
  return minuteOfDay >= start || minuteOfDay < end;
}

bool commercialAdMatchesTarget({
  required CommercialAd ad,
  required String governorateId,
  required String districtId,
  required String areaId,
}) {
  if (ad.allCustomers) return true;
  if (ad.allActiveAreas &&
      (areaId.isNotEmpty || districtId.isNotEmpty || governorateId.isNotEmpty)) {
    return true;
  }
  if (governorateId.isNotEmpty && ad.governorateIds.contains(governorateId)) {
    return true;
  }
  if (districtId.isNotEmpty && ad.districtIds.contains(districtId)) return true;
  if (areaId.isNotEmpty && ad.areaIds.contains(areaId)) return true;
  return false;
}

/// True when this advertisement may be shown on the requested surface.
bool commercialAdIsEligible({
  required CommercialAd ad,
  required DateTime nowUtc,
  required String governorateId,
  required String districtId,
  required String areaId,
  required int impressionsToday,
  required bool popup,
  required bool popupSeenThisSession,
}) {
  if (!ad.isActive || ad.imageUrl.isEmpty) return false;
  if (popup && !ad.showsPopup) return false;
  if (!popup && !ad.showsBanner) return false;
  if (popup && popupSeenThisSession) return false;
  final start = ad.startsAt?.toUtc();
  final end = ad.endsAt?.toUtc();
  final now = nowUtc.toUtc();
  if (start != null && now.isBefore(start)) return false;
  if (end != null && now.isAfter(end)) return false;
  final local = commercialAdIraqNow(now);
  final minute = local.hour * 60 + local.minute;
  if (!commercialAdWithinHours(
    minuteOfDay: minute,
    startMinute: ad.dailyStartMinute,
    endMinute: ad.dailyEndMinute,
  )) {
    return false;
  }
  if (!commercialAdMatchesTarget(
    ad: ad,
    governorateId: governorateId,
    districtId: districtId,
    areaId: areaId,
  )) {
    return false;
  }
  final limit = ad.maxImpressionsPerDay <= 0 ? 1 : ad.maxImpressionsPerDay;
  return impressionsToday < limit;
}

/// Cached catalog rows that may still be shown after a restart.
/// Expired or disabled campaigns are dropped so a stale cache cannot revive them.
bool commercialAdMayRemainCached(CommercialAd ad, DateTime nowUtc) {
  if (!ad.isActive || ad.imageUrl.isEmpty) return false;
  final end = ad.endsAt?.toUtc();
  if (end != null && nowUtc.toUtc().isAfter(end)) return false;
  return true;
}

/// Image height in logical pixels. Small is the default.
int commercialAdImageHeight(
  String size,
  int customHeight, {
  required bool popup,
}) {
  switch (size) {
    case 'medium':
      return 110;
    case 'large':
      return 160;
    case 'custom':
      final fallback = popup ? 160 : 75;
      final value = customHeight <= 0 ? fallback : customHeight;
      final max = popup ? 240 : 180;
      if (value < 48) return 48;
      if (value > max) return max;
      return value;
    default:
      return 75;
  }
}

/// Opens WhatsApp, a phone dialer, or a website. Empty when there is no link.
Uri? commercialAdLink(CommercialAd ad) {
  final raw = ad.linkValue.trim();
  if (raw.isEmpty || ad.linkType == 'none') return null;
  if (ad.linkType == 'phone') {
    final digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return null;
    return Uri.parse('tel:$digits');
  }
  if (ad.linkType == 'whatsapp') {
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.startsWith('0')) digits = '964${digits.substring(1)}';
    if (digits.length == 10 && digits.startsWith('7')) digits = '964$digits';
    if (digits.isEmpty) return null;
    return Uri.parse('https://wa.me/$digits');
  }
  final withScheme = raw.contains('://') ? raw : 'https://$raw';
  return Uri.tryParse(withScheme);
}
