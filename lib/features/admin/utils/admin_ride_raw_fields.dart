import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/utils/polyline_codec.dart';
import 'package:hilla_ride/features/admin/utils/admin_geo_coords.dart';
import 'package:latlong2/latlong.dart';

List<String> adminRideStringList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => '$e'.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

/// Route geometry stored on the ride document, when present. No live routing.
List<LatLng> adminRecordedRouteFromRaw(Map<String, dynamic> data) {
  final encoded = '${data['encodedPolyline'] ?? data['routeEncodedPolyline'] ?? ''}'
      .trim();
  if (encoded.isNotEmpty) {
    final decoded = decodePolyline(encoded);
    if (decoded.length >= 2) return decoded;
  }
  final points = data['routePoints'];
  if (points is List) {
    final out = <LatLng>[];
    for (final p in points) {
      if (p is! Map) continue;
      final lat = (p['lat'] as num?)?.toDouble();
      final lng = (p['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;
      if (!adminHasValidMapCoord(lat, lng)) continue;
      out.add(LatLng(lat, lng));
    }
    if (out.length >= 2) return out;
  }
  return const [];
}

LatLng? adminPickupFromRide(Ride ride) {
  return adminHasValidMapCoord(ride.pickupLat, ride.pickupLng)
      ? LatLng(ride.pickupLat, ride.pickupLng)
      : null;
}

LatLng? adminDestinationFromRide(Ride ride) {
  return adminHasValidMapCoord(ride.destinationLat, ride.destinationLng)
      ? LatLng(ride.destinationLat, ride.destinationLng)
      : null;
}