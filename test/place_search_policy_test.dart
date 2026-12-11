import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/services/place_search_policy.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('google search waits for a useful query length', () {
    expect(PlaceSearchPolicy.shouldQueryGoogle('ا', 'ar'), isFalse);
    expect(PlaceSearchPolicy.shouldQueryGoogle('سي', 'ar'), isTrue);
    expect(PlaceSearchPolicy.shouldQueryGoogle('hi', 'en'), isFalse);
    expect(
      PlaceSearchPolicy.shouldQueryGoogle('hi', 'en', localMiss: true),
      isTrue,
    );
    expect(PlaceSearchPolicy.shouldQueryGoogle('hilla', 'en'), isTrue);
    expect(PlaceSearchPolicy.usesAutocompleteSession, isTrue);
    expect(PlaceSearchPolicy.shouldFallbackToTextSearch(0), isTrue);
    expect(PlaceSearchPolicy.shouldFallbackToTextSearch(3), isFalse);
    expect(PlaceSearchPolicy.detailsFieldMask.contains('displayName'), isFalse);
    expect(PlaceSearchPolicy.detailsFieldMask.contains('location'), isTrue);
    expect(
      PlaceSearchPolicy.selectionLabel(
        suggestion: 'مدرسة السياحي',
        formattedAddress: 'English street',
      ),
      'مدرسة السياحي',
    );
    expect(
      PlaceSearchPolicy.shouldCallHttpAfterNative(
        nativeAttempted: true,
        nativeFailed: false,
      ),
      isFalse,
    );
    expect(
      PlaceSearchPolicy.shouldCallHttpAfterNative(
        nativeAttempted: true,
        nativeFailed: true,
      ),
      isTrue,
    );
    expect(PlaceSearchPolicy.debounce.inMilliseconds, greaterThanOrEqualTo(600));
    expect(
      PlaceSearchPolicy.pinBookingLabel(
        lookedUp: null,
        areaLabel: 'الهاشمية',
        latitude: 32.37599,
        longitude: 44.65152,
      ),
      'الهاشمية (32.37599, 44.65152)',
    );
    expect(
      PlaceSearchPolicy.pinBookingLabel(
        lookedUp: 'شارع المدرسة',
        areaLabel: 'الهاشمية',
        latitude: 32.37599,
        longitude: 44.65152,
      ),
      'شارع المدرسة',
    );
    final hashimiya = PlacesAreaRestriction.fromRegion(
      const RegionSearchContext(
        districtId: 'hashimiya',
        subDistrictId: 'hashimiya_center',
      ),
    );
    expect(hashimiya.useCircle, isTrue);
    expect(hashimiya.radiusMeters, 22000);
    expect(hashimiya.north, greaterThan(hashimiya.latitude));
    final polygon = PlacesAreaRestriction.rectangle(
      const [
        LatLng(32.30, 44.60),
        LatLng(32.40, 44.60),
        LatLng(32.40, 44.70),
        LatLng(32.30, 44.70),
      ],
      center: const LatLng(32.35, 44.65),
      radiusKm: 12,
    );
    expect(polygon.useCircle, isFalse);
    expect(polygon.south, 32.30);
    expect(polygon.east, 44.70);
  });
}
