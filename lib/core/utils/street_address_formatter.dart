import 'dart:math' as math;

/// Builds a short street-focused label from geocoder address components.
class StreetAddressFormatter {
  StreetAddressFormatter._();

  static final RegExp _streetHintPattern = RegExp(
    r'شارع|ش\.|طريق|م\.|س\.|street|st\.|road|rd\.|avenue|ave\.',
    caseSensitive: false,
  );

  static String? fromGoogleGeocodeResults(
    List<dynamic>? results, {
    required bool isArabic,
    double? pinLatitude,
    double? pinLongitude,
  }) {
    if (results == null || results.isEmpty) return null;

    String? routeResultLabel;
    String? componentRouteLabel;
    String? formattedSegmentLabel;

    for (final item in results) {
      if (item is! Map<String, dynamic>) continue;
      final types = (item['types'] as List?)?.cast<String>() ?? const [];
      final formatted = item['formatted_address'] as String?;
      final components = item['address_components'] as List<dynamic>?;

      final label = fromGoogleAddressComponents(
        components,
        isArabic: isArabic,
        formattedAddressFallback: formatted,
      );

      final hasRouteComponent = _componentsHaveRoute(components);
      final isRouteResult =
          types.contains('route') || types.contains('street_address');

      if (label != null &&
          label.isNotEmpty &&
          (hasRouteComponent || isRouteResult) &&
          !isCoarseAdminLabel(label) &&
          isDisplayableAddress(label, isArabic: isArabic)) {
        return label;
      }

      if (isRouteResult && label != null && label.isNotEmpty) {
        routeResultLabel ??= label;
      }

      if (hasRouteComponent && label != null && label.isNotEmpty) {
        componentRouteLabel ??= label;
      }

      final segment = firstStreetLikeSegment(formatted, isArabic: isArabic);
      if (segment != null) {
        formattedSegmentLabel ??= segment;
      }
    }

    for (final candidate in [
      routeResultLabel,
      componentRouteLabel,
      formattedSegmentLabel,
    ]) {
      if (candidate != null &&
          candidate.isNotEmpty &&
          !isCoarseAdminLabel(candidate) &&
          looksLikeStreetName(candidate) &&
          isDisplayableAddress(candidate, isArabic: isArabic)) {
        return candidate;
      }
    }

    final landmark = _landmarkLabel(
      results,
      isArabic: isArabic,
      pinLatitude: pinLatitude,
      pinLongitude: pinLongitude,
    );
    if (landmark != null && !isCoarseAdminLabel(landmark)) return landmark;
    return null;
  }

  /// True when the text is only a governorate, district, or town name.
  static bool isCoarseAdminLabel(String value) {
    final parts = _splitAddressParts(value);
    if (parts.isEmpty) return true;
    if (_streetHintPattern.hasMatch(value)) return false;
    return parts.every(_isAdminToken);
  }

  static bool _isAdminToken(String value) {
    final key = value
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\-\.]+'), ' ')
        .trim();
    const tokens = {
      'babylon',
      'babil',
      'بابل',
      'محافظة بابل',
      'al shomali',
      'al shawmali',
      'al shumali',
      'shomali',
      'shawmali',
      'shumali',
      'الشوملي',
      'ناحية الشوملي',
      'al shawmali subdistrict',
      'al shomali subdistrict',
      'hashimiya',
      'al hashimiya',
      'al hashimiyah',
      'الهاشمية',
      'قضاء الهاشمية',
      'iraq',
      'العراق',
      'governorate',
      'district',
      'subdistrict',
      'محافظة',
      'قضاء',
      'ناحية',
    };
    return tokens.contains(key);
  }

  /// A label the customer can read. Arabic mode keeps Arabic names only.
  /// Bare coordinates and numbered roads without a place name are rejected.
  static bool isDisplayableAddress(String value, {required bool isArabic}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (RegExp(r'-?\d+\.\d{3,}\s*,\s*-?\d+\.\d{3,}').hasMatch(trimmed)) {
      return false;
    }
    if (RegExp(r'^\d+$').hasMatch(trimmed)) return false;
    if (RegExp(r'^(طريق|route|road)\s*\d+$', caseSensitive: false)
        .hasMatch(trimmed)) {
      return false;
    }
    if (RegExp(r'^[23456789CFGHJMPQRVWX]{4,8}\+').hasMatch(trimmed)) {
      return true;
    }
    if (isArabic && !RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) return false;
    return true;
  }

  static String? _landmarkLabel(
    List<dynamic> results, {
    required bool isArabic,
    double? pinLatitude,
    double? pinLongitude,
  }) {
    const preferred = {
      'point_of_interest',
      'establishment',
      'premise',
      'school',
      'hospital',
      'mosque',
      'place_of_worship',
      'restaurant',
      'store',
    };
    for (final item in results) {
      if (item is! Map<String, dynamic>) continue;
      final types = (item['types'] as List?)?.map((type) => '$type').toList() ??
          const <String>[];
      if (!types.any(preferred.contains)) continue;
      final components = item['address_components'] as List<dynamic>?;
      String? name;
      String? area;
      if (components != null) {
        for (final component in components) {
          if (component is! Map<String, dynamic>) continue;
          final componentTypes =
              (component['types'] as List?)?.map((type) => '$type').toList() ??
                  const <String>[];
          final longName = (component['long_name'] as String?)?.trim() ?? '';
          if (longName.isEmpty) continue;
          if (componentTypes.any(preferred.contains)) {
            name ??= longName;
          }
          if (componentTypes.contains('neighborhood') ||
              componentTypes.contains('sublocality') ||
              componentTypes.contains('locality')) {
            area ??= longName;
          }
        }
      }
      if (name == null) continue;
      final joined = _joinStreetAndArea(name, area, isArabic: isArabic);
      if (!isDisplayableAddress(joined, isArabic: isArabic)) {
        continue;
      }
      final metres = _metresFromPin(
        item,
        pinLatitude: pinLatitude,
        pinLongitude: pinLongitude,
      );
      if (metres != null && metres > 150) continue;
      if (metres != null && metres > 40 && isArabic) {
        return 'بالقرب من $joined';
      }
      if (metres != null && metres > 40) {
        return 'Near $joined';
      }
      return joined;
    }
    return null;
  }

  static double? _metresFromPin(
    Map<String, dynamic> result, {
    double? pinLatitude,
    double? pinLongitude,
  }) {
    if (pinLatitude == null || pinLongitude == null) return null;
    final geometry = result['geometry'];
    if (geometry is! Map) return null;
    final location = geometry['location'];
    if (location is! Map) return null;
    final lat = (location['lat'] as num?)?.toDouble();
    final lng = (location['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    const earth = 6371000.0;
    final dLat = _rad(lat - pinLatitude);
    final dLng = _rad(lng - pinLongitude);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(pinLatitude)) *
            math.cos(_rad(lat)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return earth * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _rad(double degrees) => degrees * math.pi / 180;

  static String? fromGoogleAddressComponents(
    List<dynamic>? components, {
    required bool isArabic,
    String? formattedAddressFallback,
  }) {
    if (components == null || components.isEmpty) {
      return firstStreetLikeSegment(
        formattedAddressFallback,
        isArabic: isArabic,
      );
    }

    String? streetNumber;
    String? route;
    String? neighborhood;
    String? sublocality;
    String? locality;

    for (final item in components) {
      if (item is! Map<String, dynamic>) continue;
      final types = (item['types'] as List?)?.cast<String>() ?? const [];
      final name = (item['long_name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;

      if (types.contains('street_number')) streetNumber = name;
      if (types.contains('route')) route = name;
      if (types.contains('neighborhood')) neighborhood = name;
      if (types.contains('sublocality') ||
          types.contains('sublocality_level_1') ||
          types.contains('sublocality_level_2')) {
        sublocality ??= name;
      }
      if (types.contains('locality')) locality = name;
    }

    final area = neighborhood ?? sublocality ?? locality;
    final street = _formatStreetLine(
      route: route,
      streetNumber: streetNumber,
      isArabic: isArabic,
    );

    if (street != null && street.isNotEmpty) {
      return _joinStreetAndArea(street, area, isArabic: isArabic);
    }

    return firstStreetLikeSegment(
      formattedAddressFallback,
      isArabic: isArabic,
    );
  }

  static String? fromNominatimAddress(Map<String, dynamic>? address) {
    if (address == null || address.isEmpty) return null;

    final road = _firstNonEmpty([
      address['road'],
      address['pedestrian'],
      address['footway'],
      address['residential'],
      address['path'],
      address['hamlet'],
    ]);
    final streetNumber = _firstNonEmpty([address['house_number']]);
    final area = _firstNonEmpty([
      address['neighbourhood'],
      address['suburb'],
      address['quarter'],
      address['village'],
      address['town'],
      address['city'],
    ]);

    final street = _formatStreetLine(
      route: road,
      streetNumber: streetNumber,
      isArabic: _looksArabic('$road$streetNumber$area'),
    );
    if (street == null || street.isEmpty) return null;

    return _joinStreetAndArea(
      street,
      area,
      isArabic: _looksArabic('$street$area'),
    );
  }

  static bool looksLikeStreetName(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (isCoarseAdminLabel(trimmed)) return false;
    if (_streetHintPattern.hasMatch(trimmed)) return true;

    final parts = _splitAddressParts(trimmed);
    if (parts.length >= 2) {
      return looksLikeStreetName(parts.first);
    }
    return false;
  }

  static String? firstStreetLikeSegment(
    String? formatted, {
    required bool isArabic,
  }) {
    final parts = _splitAddressParts(formatted);
    if (parts.isEmpty) return null;

    for (final part in parts) {
      if (looksLikeStreetName(part)) {
        final area = parts.length > 1 ? parts[1] : null;
        return _joinStreetAndArea(part, area, isArabic: isArabic);
      }
    }

    return null;
  }

  static bool _componentsHaveRoute(List<dynamic>? components) {
    if (components == null) return false;
    for (final item in components) {
      if (item is! Map<String, dynamic>) continue;
      final types = (item['types'] as List?)?.cast<String>() ?? const [];
      if (types.contains('route')) return true;
    }
    return false;
  }

  static List<String> _splitAddressParts(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return const [];

    final separator = trimmed.contains('،') ? '،' : ',';
    return trimmed
        .split(separator)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  static String? _formatStreetLine({
    required String? route,
    required String? streetNumber,
    required bool isArabic,
  }) {
    final street = route?.trim();
    if (street == null || street.isEmpty) return null;

    final number = streetNumber?.trim();
    if (number == null || number.isEmpty) return street;

    return isArabic ? '$street، $number' : '$number $street';
  }

  static String _joinStreetAndArea(
    String street,
    String? area, {
    required bool isArabic,
  }) {
    final trimmedArea = area?.trim();
    if (trimmedArea == null ||
        trimmedArea.isEmpty ||
        street.contains(trimmedArea)) {
      return street;
    }
    return isArabic ? '$street، $trimmedArea' : '$street, $trimmedArea';
  }

  static String? _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = value?.toString().trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  static bool _looksArabic(String value) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(value);
}
