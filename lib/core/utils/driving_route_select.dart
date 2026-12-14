/// Picks the shortest Google Directions route by summed leg distance.
class DrivingRouteSelect {
  DrivingRouteSelect._();

  static Map<String, dynamic>? shortestRouteMap(Map<String, dynamic> body) {
    if (body['status'] != 'OK') return null;
    final routes = body['routes'] as List<dynamic>? ?? const [];
    if (routes.isEmpty) return null;

    Map<String, dynamic>? best;
    var bestMeters = 0x7fffffff;
    for (final raw in routes) {
      if (raw is! Map<String, dynamic>) continue;
      final meters = _totalLegMeters(raw);
      if (meters > 0 && meters < bestMeters) {
        bestMeters = meters;
        best = raw;
      }
    }
    return best;
  }

  static int totalLegMeters(Map<String, dynamic> route) {
    final legs = route['legs'] as List<dynamic>? ?? const [];
    var meters = 0;
    for (final raw in legs) {
      if (raw is! Map<String, dynamic>) continue;
      final value = (raw['distance'] as Map?)?['value'] as num?;
      if (value != null && value > 0) meters += value.round();
    }
    return meters;
  }

  static int totalLegSeconds(Map<String, dynamic> route) {
    final legs = route['legs'] as List<dynamic>? ?? const [];
    var seconds = 0;
    for (final raw in legs) {
      if (raw is! Map<String, dynamic>) continue;
      final value = (raw['duration'] as Map?)?['value'] as num?;
      if (value != null && value > 0) seconds += value.round();
    }
    return seconds;
  }

  static int _totalLegMeters(Map<String, dynamic> route) => totalLegMeters(route);
}