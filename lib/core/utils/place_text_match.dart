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

/// Higher scores are closer to the typed name.
/// An exact name ranks above a name that only shares a word such as "شارع".
int rankPlaceName(String query, String name) {
  final normalizedQuery = normalizePlaceText(query);
  final normalizedName = normalizePlaceText(name);
  if (normalizedQuery.isEmpty || normalizedName.isEmpty) return 0;
  if (normalizedName == normalizedQuery) return 100;
  if (normalizedName.startsWith(normalizedQuery)) return 90;
  if (normalizedName.contains(normalizedQuery)) return 80;
  final tokens = normalizedQuery
      .split(' ')
      .where((part) => part.length >= 2)
      .toList();
  if (tokens.length >= 2 && tokens.every(normalizedName.contains)) return 70;
  return 0;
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
