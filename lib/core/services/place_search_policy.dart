import 'dart:math' as math;

import 'package:hilla_ride/core/models/region_search_context.dart';
import 'package:hilla_ride/core/utils/plus_code.dart';
import 'package:latlong2/latlong.dart';

/// Hard Places search window for one selected service area.
///
/// Autocomplete can restrict to a circle or a rectangle. Text Search can
/// restrict only to a rectangle, so a circular area keeps its circle for
/// Autocomplete and sends the circle's bounding rectangle for Text Search.
/// A stored polygon uses the rectangle around that boundary for both.
class PlacesAreaRestriction {
  const PlacesAreaRestriction({
    required this.useCircle,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final bool useCircle;
  final double latitude;
  final double longitude;
  final double radiusMeters;
  final double south;
  final double west;
  final double north;
  final double east;

  Map<String, dynamic> toPayload() {
    return {
      'restriction': useCircle ? 'circle' : 'rectangle',
      'latitude': latitude,
      'longitude': longitude,
      'radiusMeters': radiusMeters,
      'south': south,
      'west': west,
      'north': north,
      'east': east,
    };
  }

  static PlacesAreaRestriction fromRegion(RegionSearchContext region) {
    if (!region.hasSubDistrict) {
      final subs = region.district.subDistricts;
      if (subs.isEmpty) {
        return circle(region.searchCenter, region.searchRadiusKm);
      }
      var box = _forArea(
        center: subs.first.center,
        radiusKm: subs.first.searchRadiusKm,
        boundary: subs.first.boundary,
      );
      for (final sub in subs.skip(1)) {
        box = union(
          box,
          _forArea(
            center: sub.center,
            radiusKm: sub.searchRadiusKm,
            boundary: sub.boundary,
          ),
        );
      }
      return box;
    }
    final sub = region.subDistrict;
    return _forArea(
      center: sub.center,
      radiusKm: sub.searchRadiusKm,
      boundary: sub.boundary,
    );
  }

  static PlacesAreaRestriction _forArea({
    required LatLng center,
    required double radiusKm,
    required List<LatLng>? boundary,
  }) {
    if (boundary != null && boundary.length >= 3) {
      return rectangle(boundary, center: center, radiusKm: radiusKm);
    }
    return circle(center, radiusKm);
  }

  static PlacesAreaRestriction circle(LatLng center, double radiusKm) {
    final radiusMeters = (radiusKm * 1000).clamp(1000, 50000).toDouble();
    final box = _circleBounds(center, radiusMeters / 1000);
    return PlacesAreaRestriction(
      useCircle: true,
      latitude: center.latitude,
      longitude: center.longitude,
      radiusMeters: radiusMeters,
      south: box.south,
      west: box.west,
      north: box.north,
      east: box.east,
    );
  }

  static PlacesAreaRestriction rectangle(
    List<LatLng> points, {
    required LatLng center,
    required double radiusKm,
  }) {
    var south = points.first.latitude;
    var north = points.first.latitude;
    var west = points.first.longitude;
    var east = points.first.longitude;
    for (final point in points) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }
    if (north - south < 0.0001) {
      south -= 0.0001;
      north += 0.0001;
    }
    if (east - west < 0.0001) {
      west -= 0.0001;
      east += 0.0001;
    }
    final radiusMeters = (radiusKm * 1000).clamp(1000, 50000).toDouble();
    return PlacesAreaRestriction(
      useCircle: false,
      latitude: center.latitude,
      longitude: center.longitude,
      radiusMeters: radiusMeters,
      south: south,
      west: west,
      north: north,
      east: east,
    );
  }

  static PlacesAreaRestriction union(
    PlacesAreaRestriction a,
    PlacesAreaRestriction b,
  ) {
    return PlacesAreaRestriction(
      useCircle: false,
      latitude: (a.latitude + b.latitude) / 2,
      longitude: (a.longitude + b.longitude) / 2,
      radiusMeters: math.max(a.radiusMeters, b.radiusMeters),
      south: math.min(a.south, b.south),
      west: math.min(a.west, b.west),
      north: math.max(a.north, b.north),
      east: math.max(a.east, b.east),
    );
  }

  static ({double south, double west, double north, double east}) _circleBounds(
    LatLng center,
    double radiusKm,
  ) {
    final latDelta = radiusKm / 110.574;
    final cosLat = math.cos(center.latitude * math.pi / 180).abs();
    final lngDelta = radiusKm / (111.320 * (cosLat < 0.01 ? 0.01 : cosLat));
    return (
      south: center.latitude - latDelta,
      west: center.longitude - lngDelta,
      north: center.latitude + latDelta,
      east: center.longitude + lngDelta,
    );
  }
}

/// Place search cost policy.
///
/// Autocomplete (New) is the normal Google call. Place Details (Essentials
/// fields only) runs after the customer picks a suggestion, using the same
/// session token. Text Search Pro runs once, and only when Autocomplete
/// returned nothing.
///
/// Google Maps Platform terms allow storing place IDs indefinitely and
/// latitude/longitude for up to 30 days. They do not allow a cache of
/// Autocomplete predictions or other Places content. This policy therefore
/// does not cache Google result lists.
class PlaceSearchPolicy {
  const PlaceSearchPolicy._();

  static const debounce = Duration(milliseconds: 700);
  static const usesAutocompleteSession = true;

  /// Essentials only. `displayName` is a Pro field and would bill the whole
  /// Autocomplete session at Place Details Enterprise + Atmosphere.
  static const detailsFieldMask =
      'formattedAddress,location,shortFormattedAddress,types';

  /// Pro fields required to show a name and a coordinate. No Enterprise fields.
  static const textSearchFieldMask =
      'places.id,places.displayName,places.formattedAddress,places.location';

  static const autocompleteFieldMask =
      'suggestions.placePrediction.placeId,suggestions.placePrediction.text,suggestions.placePrediction.structuredFormat';

  /// Arabic place names are often short; English needs a slightly longer query.
  static int minGoogleQueryLength(String languageCode) {
    return languageCode.toLowerCase().startsWith('ar') ? 2 : 3;
  }

  static bool shouldQueryGoogle(
    String query,
    String languageCode, {
    bool localMiss = false,
  }) {
    if (query.trim().isEmpty && languageCode.trim().isEmpty && localMiss) {
      return false;
    }
    return false;
  }

  /// A native Places response, including an empty one, is already billed.
  /// HTTP runs only when the native call did not run or was rejected.
  static bool shouldCallHttpAfterNative({
    required bool nativeAttempted,
    required bool nativeFailed,
  }) {
    if (!nativeAttempted) return true;
    return nativeFailed;
  }

  /// Text Search is not part of typing. It runs once, only after the customer
  /// submits a query that Autocomplete answered with an empty success.
  static bool shouldIssueTextSearch({
    required int autocompleteCount,
    required bool autocompleteFailed,
    required bool allowTextFallback,
    required String query,
    required Set<String> alreadyTried,
  }) {
    if (!allowTextFallback || autocompleteFailed || autocompleteCount > 0) {
      return false;
    }
    final key = query.trim().toLowerCase();
    if (key.length < 2 || alreadyTried.contains(key)) return false;
    return true;
  }

  static bool shouldFallbackToTextSearch(int autocompleteCount) {
    return shouldIssueTextSearch(
      autocompleteCount: autocompleteCount,
      autocompleteFailed: false,
      allowTextFallback: true,
      query: 'query',
      alreadyTried: const {},
    );
  }

  /// The label the customer already saw. Details supplies coordinates, not a
  /// second paid name.
  /// A dropped pin is a customer-chosen coordinate. A Places or Geocoding
  /// outage must not block the booking, so the area name and coordinates
  /// remain a usable label.
  static String pinBookingLabel({
    required String? lookedUp,
    required String areaLabel,
    required double latitude,
    required double longitude,
  }) {
    final trimmed = lookedUp?.trim() ?? '';
    if (trimmed.isNotEmpty &&
        !_looksLikeRawCoordinate(trimmed) &&
        !PlusCode.looksLike(trimmed) &&
        latitude.isFinite &&
        longitude.isFinite) {
      return trimmed;
    }
    return areaLabel.trim();
  }

  static bool _looksLikeRawCoordinate(String value) {
    return RegExp(r'-?\d+\.\d{3,}\s*,\s*-?\d+\.\d{3,}').hasMatch(value);
  }

  static String selectionLabel({
    required String suggestion,
    String? formattedAddress,
    String? shortFormattedAddress,
  }) {
    final seen = suggestion.trim();
    if (seen.isNotEmpty) return seen;
    final formatted = formattedAddress?.trim() ?? '';
    if (formatted.isNotEmpty) return formatted;
    return shortFormattedAddress?.trim() ?? '';
  }
}
