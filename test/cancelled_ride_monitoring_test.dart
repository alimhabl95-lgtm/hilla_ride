import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';

void main() {
  test('missing monitoring fields stay unavailable and elapsed uses snapshots', () {
    final ride = Ride(
      id: 'r1',
      customerId: 'c1',
      pickupLabel: 'A',
      destinationLabel: 'B',
      pickupLat: 32.5,
      pickupLng: 44.4,
      destinationLat: 32.52,
      destinationLng: 44.42,
      status: RideStatus.cancelled,
      acceptedAt: DateTime.utc(2026, 12, 13, 9),
      cancelledAt: DateTime.utc(2026, 12, 13, 9, 5),
      cancelNearDestinationReview: true,
    );

    expect(ride.acceptanceDistanceToPickupM, isNull);
    expect(ride.cancelDistanceToPickupM, isNull);
    expect(ride.acceptanceToCancelElapsed, const Duration(minutes: 5));
    expect(ride.cancelNearDestinationReview, isTrue);
  });

  test('fromMap reads cancellation monitoring snapshots without inventing values', () {
    final ride = Ride.fromMap('r2', {
      'customerId': 'c1',
      'pickupLabel': 'A',
      'destinationLabel': 'B',
      'pickupLat': 32.5,
      'pickupLng': 44.4,
      'destinationLat': 32.52,
      'destinationLng': 44.42,
      'status': 'cancelled',
      'distanceKm': 4.2,
      'statusBeforeCancel': 'accepted',
      'cancelDistanceToPickupM': 180,
      'cancelDistanceToDestinationM': 40,
      'cancelNearDestinationReview': true,
    });

    expect(ride.distanceKm, 4.2);
    expect(ride.statusBeforeCancel, 'accepted');
    expect(ride.cancelDistanceToPickupM, 180);
    expect(ride.cancelDistanceToDestinationM, 40);
    expect(ride.cancelDistanceToCustomerM, isNull);
    expect(ride.cancelNearDestinationReview, isTrue);
  });
}
