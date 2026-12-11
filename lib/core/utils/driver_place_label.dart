/// Arabic drivers see an Arabic name when one was stored.
/// An English-only source name is kept as returned and paired with the pin.
String driverPlaceLabel({
  required String label,
  required double latitude,
  required double longitude,
  required bool isAr,
}) {
  final text = label.trim();
  final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
  if (!isAr || hasArabic || text.isEmpty) return text;
  return '$text\n${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}
