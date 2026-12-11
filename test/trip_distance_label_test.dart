import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/utils/trip_distance_label.dart';

void main() {
  test('a short gap is shown in metres and marked approximate', () {
    final shown = TripDistanceLabel.between(
      fromLat: 32.37,
      fromLng: 44.65,
      toLat: 32.371,
      toLng: 44.65,
      arabic: true,
    );

    expect(shown, isNotNull);
    expect(shown!.approximate, isTrue);
    expect(shown.distanceText, contains('م'));
    expect(shown.distanceKm, greaterThan(0.05));
    expect(shown.durationMinutes, greaterThan(0));
  });

  test('a road result is not labelled as a straight line', () {
    final shown = TripDistanceLabel.between(
      fromLat: 32.37,
      fromLng: 44.65,
      toLat: 32.40,
      toLng: 44.70,
      arabic: false,
      roadKm: 4.2,
      roadMinutes: 11,
    );

    expect(shown!.approximate, isFalse);
    expect(shown.distanceText, '4.2 km');
    expect(shown.durationMinutes, 11);
  });

  test('the same point is not shown as 0.0 km', () {
    final shown = TripDistanceLabel.between(
      fromLat: 32.37,
      fromLng: 44.65,
      toLat: 32.37,
      toLng: 44.65,
      arabic: true,
    );

    expect(shown, isNull);
  });
}
