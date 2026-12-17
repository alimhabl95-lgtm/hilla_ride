import 'package:hilla_ride/core/models/app_models.dart';
import 'package:latlong2/latlong.dart';

const rideOfferTtl = Duration(minutes: 2);

/// Straight-line pickup distance. This is not the booked road distance.
double? estimatedPickupKm({
  required double? driverLat,
  required double? driverLng,
  required double pickupLat,
  required double pickupLng,
}) {
  if (driverLat == null || driverLng == null) return null;
  if (!driverLat.isFinite || !driverLng.isFinite) return null;
  return const Distance().as(
    LengthUnit.Kilometer,
    LatLng(driverLat, driverLng),
    LatLng(pickupLat, pickupLng),
  );
}

DateTime? offerExpiry(Ride ride) {
  final matched = ride.matchedAt ?? ride.createdAt;
  if (matched == null) return null;
  return matched.add(rideOfferTtl);
}

Duration? offerRemaining(Ride ride, DateTime now) {
  final expiry = offerExpiry(ride);
  if (expiry == null) return null;
  return expiry.difference(now);
}

bool offerStillOpen(Ride ride, DateTime now, {String? viewerDriverId}) {
  if (ride.status != RideStatus.matched && ride.status != RideStatus.searching) {
    return false;
  }
  final assigned = (ride.driverId ?? '').trim();
  final viewer = (viewerDriverId ?? '').trim();
  if (assigned.isNotEmpty && assigned != viewer) return false;
  final remaining = offerRemaining(ride, now);
  if (remaining == null) return true;
  return remaining > Duration.zero;
}

/// Nearest pickup first. Equal distance keeps the older request.
List<Ride> sortIncomingOffers(
  List<Ride> rides, {
  required double? driverLat,
  required double? driverLng,
  DateTime? now,
  String? viewerDriverId,
}) {
  final clock = now ?? DateTime.now();
  final open = rides
      .where((ride) => offerStillOpen(ride, clock, viewerDriverId: viewerDriverId))
      .toList();
  open.sort((a, b) {
    final aKm = estimatedPickupKm(
      driverLat: driverLat,
      driverLng: driverLng,
      pickupLat: a.pickupLat,
      pickupLng: a.pickupLng,
    );
    final bKm = estimatedPickupKm(
      driverLat: driverLat,
      driverLng: driverLng,
      pickupLat: b.pickupLat,
      pickupLng: b.pickupLng,
    );
    if (aKm != null && bKm != null) {
      final delta = aKm - bKm;
      if (delta.abs() > 0.05) return delta < 0 ? -1 : 1;
    } else if (aKm != null) {
      return -1;
    } else if (bKm != null) {
      return 1;
    }
    final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return aTime.compareTo(bTime);
  });
  return open;
}
