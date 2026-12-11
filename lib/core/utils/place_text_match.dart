/// Shared Arabic and English matching for place names.
String normalizePlaceText(String value) {
  return value
      .trim()
      .toLowerCase()
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[\u064B-\u0652]'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
}

/// True when [query] is empty or appears in any of [fields].
bool placeTextMatches(String query, Iterable<String> fields) {
  final needle = normalizePlaceText(query);
  if (needle.isEmpty) return true;
  for (final field in fields) {
    if (normalizePlaceText(field).contains(needle)) return true;
  }
  return false;
}
