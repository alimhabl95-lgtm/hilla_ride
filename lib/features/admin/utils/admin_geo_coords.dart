import 'package:latlong2/latlong.dart';

bool adminHasValidMapCoord(double lat, double lng) {
  if (!lat.isFinite || !lng.isFinite) return false;
  if (lat.abs() < 1e-6 && lng.abs() < 1e-6) return false;
  return lat.abs() <= 90 && lng.abs() <= 180;
}

LatLng? adminLatLngFromData(Map<String, dynamic> data, String latKey, String lngKey) {
  final lat = (data[latKey] as num?)?.toDouble();
  final lng = (data[lngKey] as num?)?.toDouble();
  if (lat == null || lng == null) return null;
  if (!adminHasValidMapCoord(lat, lng)) return null;
  return LatLng(lat, lng);
}