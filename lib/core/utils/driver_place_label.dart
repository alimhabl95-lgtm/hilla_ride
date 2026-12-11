/// The name the customer selected. Coordinates stay on the ride for navigation.
String driverPlaceLabel({
  required String label,
  required double latitude,
  required double longitude,
  required bool isAr,
}) {
  final text = label.trim();
  if (text.isEmpty) return isAr ? '' : '';
  if (!latitude.isFinite || !longitude.isFinite) return text;
  return text;
}
