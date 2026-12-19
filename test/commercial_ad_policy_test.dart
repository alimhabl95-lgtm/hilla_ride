import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/commercial_ad.dart';
import 'package:hilla_ride/core/services/commercial_ad_policy.dart';

CommercialAd _ad({
  String status = 'active',
  String placement = 'both',
  bool allCustomers = true,
  List<String> areaIds = const [],
  int max = 2,
  int startMinute = 0,
  int endMinute = 1440,
  DateTime? startsAt,
  DateTime? endsAt,
}) {
  return CommercialAd(
    id: 'ad1',
    titleAr: 'عنوان',
    titleEn: 'Title',
    advertiserName: 'Shop',
    imageUrl: 'https://example.com/ad.jpg',
    status: status,
    placement: placement,
    allCustomers: allCustomers,
    areaIds: areaIds,
    maxImpressionsPerDay: max,
    dailyStartMinute: startMinute,
    dailyEndMinute: endMinute,
    startsAt: startsAt,
    endsAt: endsAt,
  );
}

void main() {
  final morning = DateTime.utc(2026, 12, 11, 6); // 09:00 in Iraq

  test('a paused or expired advertisement stays hidden', () {
    expect(
      commercialAdIsEligible(
        ad: _ad(status: 'paused'),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 0,
        popup: false,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
    expect(
      commercialAdIsEligible(
        ad: _ad(endsAt: DateTime.utc(2026, 12, 10)),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 0,
        popup: true,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
  });

  test('daily hours use Iraq time and the impression cap is enforced', () {
    expect(
      commercialAdIsEligible(
        ad: _ad(startMinute: 10 * 60, endMinute: 12 * 60),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 0,
        popup: false,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
    expect(
      commercialAdIsEligible(
        ad: _ad(max: 1),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 1,
        popup: false,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
  });

  test('targeting and the session popup rule', () {
    expect(
      commercialAdIsEligible(
        ad: _ad(allCustomers: false, areaIds: const ['shumali']),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'qasim',
        impressionsToday: 0,
        popup: true,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
    expect(
      commercialAdIsEligible(
        ad: _ad(placement: 'popup'),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 0,
        popup: true,
        popupSeenThisSession: true,
      ),
      isFalse,
    );
    expect(
      commercialAdIsEligible(
        ad: _ad(allCustomers: false, areaIds: const ['shumali'], placement: 'banner'),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'hashimiya',
        areaId: 'shumali',
        impressionsToday: 0,
        popup: false,
        popupSeenThisSession: false,
      ),
      isTrue,
    );
  });

  test('cached expired or paused advertisements cannot reappear', () {
    expect(
      commercialAdMayRemainCached(_ad(status: 'paused'), morning),
      isFalse,
    );
    expect(
      commercialAdMayRemainCached(
        _ad(endsAt: DateTime.utc(2026, 12, 10)),
        morning,
      ),
      isFalse,
    );
    expect(commercialAdMayRemainCached(_ad(), morning), isTrue);
  });

  test('all active service areas still require a resolved service area', () {
    final ad = CommercialAd(
      id: 'ad1',
      titleAr: 'عنوان',
      titleEn: 'Title',
      advertiserName: 'Shop',
      imageUrl: 'https://example.com/ad.jpg',
      allCustomers: false,
      allActiveAreas: true,
      status: 'active',
    );
    expect(
      commercialAdIsEligible(
        ad: ad,
        nowUtc: morning,
        governorateId: '',
        districtId: '',
        areaId: '',
        impressionsToday: 0,
        popup: false,
        popupSeenThisSession: false,
      ),
      isFalse,
    );
  });

  test('all active service areas include a newly activated area', () {
    final ad = _ad(allCustomers: false);
    expect(
      commercialAdIsEligible(
        ad: CommercialAd(
          id: ad.id,
          titleAr: ad.titleAr,
          titleEn: ad.titleEn,
          advertiserName: ad.advertiserName,
          imageUrl: ad.imageUrl,
          allCustomers: false,
          allActiveAreas: true,
          status: 'active',
        ),
        nowUtc: morning,
        governorateId: 'babil',
        districtId: 'new-district',
        areaId: 'new-area',
        impressionsToday: 0,
        popup: false,
        popupSeenThisSession: false,
      ),
      isTrue,
    );
  });

  test('banner sizes stay inside the approved heights', () {
    expect(commercialAdImageHeight('small', 0, popup: false), 75);
    expect(commercialAdImageHeight('medium', 0, popup: false), 110);
    expect(commercialAdImageHeight('large', 0, popup: false), 160);
    expect(commercialAdImageHeight('custom', 90, popup: false), 90);
    expect(commercialAdImageHeight('custom', 500, popup: false), 180);
    expect(commercialAdImageHeight('custom', 500, popup: true), 240);
    expect(commercialAdImageHeight('unknown', 0, popup: false), 75);
  });

  test('WhatsApp numbers are normalized for Iraq', () {
    final uri = commercialAdLink(
      const CommercialAd(
        id: 'ad',
        titleAr: '',
        titleEn: '',
        advertiserName: '',
        imageUrl: 'https://example.com/a.jpg',
        linkType: 'whatsapp',
        linkValue: '07801234567',
      ),
    );
    expect(uri.toString(), 'https://wa.me/9647801234567');
  });
}
