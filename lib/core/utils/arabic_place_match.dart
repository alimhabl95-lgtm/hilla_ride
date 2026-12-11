import 'package:latlong2/latlong.dart';

class CatalogPlaceName {
  const CatalogPlaceName({
    required this.nameEn,
    required this.nameAr,
    required this.keywords,
    required this.latitude,
    required this.longitude,
  });

  final String nameEn;
  final String nameAr;
  final List<String> keywords;
  final double latitude;
  final double longitude;
}

/// Returns a catalog Arabic name only when the English label matches a known
/// place near the same coordinates. Unknown names are left unchanged.
String arabicPlaceMatch({
  required String label,
  required double latitude,
  required double longitude,
  required List<CatalogPlaceName> places,
  double maxMeters = 2000,
}) {
  final text = label.trim();
  if (text.isEmpty) return '';
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) return text;
  final query = _normalize(text);
  CatalogPlaceName? best;
  var bestMeters = maxMeters;
  const distance = Distance();
  final pin = LatLng(latitude, longitude);
  for (final place in places) {
    final names = <String>[
      place.nameEn,
      ...place.keywords.where((word) => !RegExp(r'[\u0600-\u06FF]').hasMatch(word)),
    ];
    final matched = names.any((name) => _normalize(name) == query);
    if (!matched || place.nameAr.trim().isEmpty) continue;
    final meters = distance.as(
      LengthUnit.Meter,
      pin,
      LatLng(place.latitude, place.longitude),
    );
    if (meters <= bestMeters) {
      best = place;
      bestMeters = meters;
    }
  }
  return best?.nameAr.trim() ?? '';
}

String _normalize(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), '');
}
