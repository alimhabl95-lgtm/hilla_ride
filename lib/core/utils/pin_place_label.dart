const mapPinSelectedAr = 'موقع محدد على الخريطة';
const mapPinSelectedEn = 'Location selected on the map';

/// A manual pin keeps a nearby saved place name. Anything farther away, or a
/// name that is only a Plus Code, stays a map selection. The coordinates
/// themselves are never moved to that place.
String pinPlaceLabel({
  required bool arabic,
  required String? nearestName,
}) {
  final name = nearestName?.trim() ?? '';
  if (name.isNotEmpty) return name;
  return arabic ? mapPinSelectedAr : mapPinSelectedEn;
}
