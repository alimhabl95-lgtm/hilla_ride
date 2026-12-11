import 'package:hilla_ride/core/utils/plus_code.dart';

/// Arabic drivers see an Arabic name when one was stored.
/// An English-only source name is kept and paired with a Plus Code.
String driverPlaceLabel({
  required String label,
  required double latitude,
  required double longitude,
  required bool isAr,
}) {
  final text = label.trim();
  final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
  if (!isAr || hasArabic || text.isEmpty) return text;
  return '$text\n${PlusCode.encode(latitude, longitude)}';
}
