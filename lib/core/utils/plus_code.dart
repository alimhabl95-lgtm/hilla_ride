/// Open Location Code for a pin. Computed locally, so it does not call Google.
class PlusCode {
  PlusCode._();

  static const _alphabet = '23456789CFGHJMPQRVWX';

  /// Ten-digit code, about 14 metres on a side. Example: `8FVC2222+22`.
  static String encode(double latitude, double longitude) {
    var lat = latitude.clamp(-90.0, 90.0);
    var lng = longitude;
    if (lng < -180 || lng >= 180) {
      lng = ((lng + 180) % 360) - 180;
    }
    if (lat == 90) lat -= 0.000001;
    lat += 90;
    lng += 180;

    final chars = StringBuffer();
    var latRes = 20.0;
    var lngRes = 20.0;
    for (var i = 0; i < 5; i++) {
      final latDigit = (lat / latRes).floor().clamp(0, 19);
      final lngDigit = (lng / lngRes).floor().clamp(0, 19);
      chars
        ..write(_alphabet[latDigit])
        ..write(_alphabet[lngDigit]);
      lat -= latDigit * latRes;
      lng -= lngDigit * lngRes;
      latRes /= 20;
      lngRes /= 20;
    }
    final raw = chars.toString();
    return '${raw.substring(0, 8)}+${raw.substring(8)}';
  }

  static final RegExp _codePattern = RegExp(
    r'[23456789CFGHJMPQRVWX]{4,}\+',
    caseSensitive: false,
  );

  /// True when [value] is a raw Plus Code or starts with one.
  static bool looksLike(String value) => _codePattern.hasMatch(value);

  /// Plus Code, with the selected area appended when it is already known.
  static String label({
    required double latitude,
    required double longitude,
    String area = '',
  }) {
    final code = encode(latitude, longitude);
    final trimmed = area.trim();
    if (trimmed.isEmpty) return code;
    return '$code، $trimmed';
  }
}
