import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const countries = [
    ServiceCountry(id: 'iq', nameEn: 'Iraq', nameAr: 'العراق'),
  ];
  const provinces = [
    ServiceProvince(
      id: 'babil',
      countryId: 'iq',
      nameEn: 'Babil',
      nameAr: 'بابل',
    ),
  ];
  const districts = [
    ServiceDistrict(
      id: 'hashimiya',
      provinceId: 'babil',
      countryId: 'iq',
      nameEn: 'Hashimiyah',
      nameAr: 'الهاشمية',
    ),
    ServiceDistrict(
      id: 'madhatiya_district',
      provinceId: 'babil',
      countryId: 'iq',
      nameEn: 'Madhatiya',
      nameAr: 'المدحتية',
    ),
  ];

  final hashimiyah = ServiceSubDistrict(
    id: 'hashimiyah',
    districtId: 'hashimiya',
    provinceId: 'babil',
    countryId: 'iq',
    nameEn: 'Hashimiyah',
    nameAr: 'الهاشمية',
    center: const LatLng(32.45, 44.45),
    searchRadiusKm: 20,
    boundary: const [
      LatLng(32.40, 44.40),
      LatLng(32.40, 44.50),
      LatLng(32.50, 44.50),
      LatLng(32.50, 44.40),
    ],
  );
  final madhatiya = ServiceSubDistrict(
    id: 'madhatiya',
    districtId: 'madhatiya_district',
    provinceId: 'babil',
    countryId: 'iq',
    nameEn: 'Madhatiya',
    nameAr: 'المدحتية',
    center: const LatLng(32.65, 44.65),
    searchRadiusKm: 20,
    boundary: const [
      LatLng(32.60, 44.60),
      LatLng(32.60, 44.70),
      LatLng(32.70, 44.70),
      LatLng(32.70, 44.60),
    ],
  );
  final inactive = ServiceSubDistrict(
    id: 'closed_town',
    districtId: 'hashimiya',
    provinceId: 'babil',
    countryId: 'iq',
    nameEn: 'Closed',
    nameAr: 'مغلقة',
    center: const LatLng(32.85, 44.85),
    status: ServiceAreaStatus.inactive,
    boundary: const [
      LatLng(32.80, 44.80),
      LatLng(32.80, 44.90),
      LatLng(32.90, 44.90),
      LatLng(32.90, 44.80),
    ],
  );

  const hashimiyahPoint = LatLng(32.45, 44.45);
  const madhatiyaPoint = LatLng(32.65, 44.65);
  const outsidePoint = LatLng(33.20, 45.20);
  const inactivePoint = LatLng(32.85, 44.85);

  setUp(() {
    ServiceAreaCatalog.instance.replaceFromFirestore(
      countries: countries,
      provinces: provinces,
      districts: districts,
      subs: [hashimiyah, madhatiya, inactive],
    );
  });

  String? validate({
    required String districtId,
    required String subDistrictId,
    required LatLng pickup,
    required LatLng destination,
  }) {
    return ServiceAreaCatalog.instance.validateForNewRide(
      districtId: districtId,
      subDistrictId: subDistrictId,
      pickup: pickup,
      destination: destination,
    );
  }

  test('allows a destination in another active area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: hashimiyahPoint,
        destination: madhatiyaPoint,
      ),
      isNull,
    );
    expect(
      validate(
        districtId: 'madhatiya_district',
        subDistrictId: 'madhatiya',
        pickup: madhatiyaPoint,
        destination: hashimiyahPoint,
      ),
      isNull,
    );
  });

  test('allows pickup and destination inside the same area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: hashimiyahPoint,
        destination: const LatLng(32.46, 44.46),
      ),
      isNull,
    );
  });

  test('rejects a destination outside every active area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: hashimiyahPoint,
        destination: outsidePoint,
      ),
      'outside_area',
    );
  });

  test('rejects a destination that is only inside an inactive area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: hashimiyahPoint,
        destination: inactivePoint,
      ),
      'outside_area',
    );
  });

  test('rejects a pickup outside the selected area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: madhatiyaPoint,
        destination: hashimiyahPoint,
      ),
      'outside_area',
    );
  });

  test('rejects an inactive pickup area', () {
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'closed_town',
        pickup: inactivePoint,
        destination: hashimiyahPoint,
      ),
      'area_inactive',
    );
  });

  test('the existing fare maximum allows the exact distance', () {
    const config = PricingConfig(
      maxDistanceKm: 20,
      brackets: [
        PricingBracket(minKm: 0, maxKm: 20, priceIqd: 5000),
      ],
    );

    expect(quoteForDistance(15, config).canBook, isTrue);
    expect(quoteForDistance(19.9, config).canBook, isTrue);
    final atLimit = quoteForDistance(20, config);
    expect(atLimit.canBook, isTrue);
    expect(atLimit.fareIqd, 5000);

    final overRoadDistance = quoteForDistance(20.01, config);
    expect(overRoadDistance.canBook, isFalse);
    expect(overRoadDistance.block, RideQuoteBlock.distanceLimit);
  });

  test('a maximum above the fare brackets is rejected and is not priced', () {
    const hashimiyahBrackets = [
      PricingBracket(minKm: 0, maxKm: 20, priceIqd: 5000),
    ];
    const shomaliBrackets = [
      PricingBracket(minKm: 0, maxKm: 15, priceIqd: 3500),
    ];
    final tables = {
      'pricing_hashimiyah': hashimiyahBrackets,
      'pricing_shomali': shomaliBrackets,
    };

    final tooHigh = uncoveredPricingTables(
      maxTripDistanceKm: 25,
      tables: tables,
    );
    expect(
      tooHigh.map((gap) => gap.tableId),
      containsAll(['pricing_hashimiyah', 'pricing_shomali']),
    );

    final atShortestCoverage = uncoveredPricingTables(
      maxTripDistanceKm: 15,
      tables: tables,
    );
    expect(atShortestCoverage, isEmpty);

    final aboveOneTable = uncoveredPricingTables(
      maxTripDistanceKm: 20,
      tables: tables,
    );
    expect(aboveOneTable.single.tableId, 'pricing_shomali');
    expect(aboveOneTable.single.coveredKm, 15);

    const area = PricingConfig(
      maxDistanceKm: 20,
      brackets: hashimiyahBrackets,
    );
    final raisedWithoutBrackets = applyEffectiveMaxTripDistance(
      area,
      globalMaxTripDistanceKm: 25,
    );
    expect(quoteForDistance(22, raisedWithoutBrackets).canBook, isFalse);

    const covered = PricingConfig(
      maxDistanceKm: 25,
      brackets: [
        PricingBracket(minKm: 0, maxKm: 25, priceIqd: 6000),
      ],
    );
    expect(
      uncoveredPricingTables(
        maxTripDistanceKm: 25,
        tables: {'pricing_hashimiyah': covered.brackets},
      ),
      isEmpty,
    );
    expect(quoteForDistance(22, covered).canBook, isTrue);
    expect(quoteForDistance(22, covered).fareIqd, 6000);
    expect(quoteForDistance(25, covered).canBook, isTrue);
    expect(quoteForDistance(25.01, covered).canBook, isFalse);
  });

  test('service-area coverage radius is not the trip maximum', () {
    expect(hashimiyah.searchRadiusKm, 20);
    expect(
      validate(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiyah',
        pickup: hashimiyahPoint,
        destination: madhatiyaPoint,
      ),
      isNull,
    );
    expect(
      resolveMaxTripDistanceKm(areaMaxDistanceKm: 20, globalMaxTripDistanceKm: 25),
      25,
    );
  });
}
