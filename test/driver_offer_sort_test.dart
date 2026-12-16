import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/driver_offer_sort.dart';

Ride _ride({
  required String id,
  required double lat,
  required double lng,
  required DateTime created,
}) {
  return Ride(
    id: id,
    customerId: 'c',
    pickupLabel: 'a',
    destinationLabel: 'b',
    pickupLat: lat,
    pickupLng: lng,
    destinationLat: lat,
    destinationLng: lng,
    status: RideStatus.matched,
    createdAt: created,
    matchedAt: created,
    distanceKm: 3,
  );
}

void main() {
  test('nearest pickup sorts first and ties keep the older request', () {
    final now = DateTime.utc(2026, 12, 16, 12);
    final near = _ride(
      id: 'near',
      lat: 32.4701,
      lng: 44.4301,
      created: now.subtract(const Duration(minutes: 1)),
    );
    final farOlder = _ride(
      id: 'far',
      lat: 32.49,
      lng: 44.45,
      created: now.subtract(const Duration(seconds: 90)),
    );
    final sorted = sortIncomingOffers(
      [farOlder, near],
      driverLat: 32.47,
      driverLng: 44.43,
      now: now,
    );
    expect(sorted.map((ride) => ride.id).toList(), ['near', 'far']);
  });

  test('expired offers drop without resetting another ride timer', () {
    final now = DateTime.utc(2026, 12, 16, 12);
    final fresh = _ride(
      id: 'fresh',
      lat: 32.47,
      lng: 44.43,
      created: now.subtract(const Duration(seconds: 30)),
    );
    final expired = _ride(
      id: 'old',
      lat: 32.4702,
      lng: 44.4302,
      created: now.subtract(const Duration(minutes: 3)),
    );
    final sorted = sortIncomingOffers(
      [expired, fresh],
      driverLat: 32.47,
      driverLng: 44.43,
      now: now,
    );
    expect(sorted.map((ride) => ride.id), ['fresh']);
    expect(offerRemaining(fresh, now)!.inSeconds, greaterThan(60));
  });
}
