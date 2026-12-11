import 'dart:math' as math;

/// Distance and duration shown to the customer and driver.
///
/// A road result uses the routing service. Otherwise the distance is the
/// straight-line Haversine length and is labelled approximate. Fare quotes
/// stay on their existing rules.
class TripDistanceLabel {
  const TripDistanceLabel({
    required this.distanceText,
    required this.durationMinutes,
    required this.approximate,
    required this.distanceKm,
  });

  final String distanceText;
  final int durationMinutes;
  final bool approximate;
  final double distanceKm;

  /// Town speed used only for the approximate duration label.
  static const double approximateKmh = 25;

  static TripDistanceLabel? between({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    required bool arabic,
    double? roadKm,
    int? roadMinutes,
  }) {
    final straightKm = haversineKm(fromLat, fromLng, toLat, toLng);
    final road = roadKm != null && roadKm >= 0.05 && (roadMinutes ?? 0) > 0;
    final km = road ? roadKm : straightKm;
    if (km < 0.015) return null;
    final minutes = road
        ? roadMinutes!
        : math.max(1, (km / approximateKmh * 60).ceil());
    return TripDistanceLabel(
      distanceText: formatKm(km, arabic: arabic),
      durationMinutes: minutes,
      approximate: !road,
      distanceKm: km,
    );
  }

  static double haversineKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthKm = 6371.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static String formatKm(double km, {required bool arabic}) {
    if (km < 1) {
      final meters = math.max(1, (km * 1000).round());
      return arabic ? '$meters م' : '$meters m';
    }
    final text = km >= 10 ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
    return arabic ? '$text كم' : '$text km';
  }

  static double _rad(double degrees) => degrees * math.pi / 180;
}
