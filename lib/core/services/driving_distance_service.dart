import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/config/maps_config.dart';
import 'package:hilla_ride/core/services/web_driving_route_stub.dart'
    if (dart.library.js_interop) 'package:hilla_ride/core/services/web_driving_route_web.dart';
import 'package:hilla_ride/core/services/turn_by_turn_guide.dart';
import 'package:hilla_ride/core/utils/driving_route_select.dart';
import 'package:hilla_ride/core/utils/polyline_codec.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class DrivingRouteInfo {
  const DrivingRouteInfo({
    required this.distanceKm,
    required this.durationMinutes,
    this.isEstimated = false,
    this.polylinePoints = const [],
    this.steps = const [],
  });

  final double distanceKm;
  final int durationMinutes;

  /// True when Google route APIs were unavailable and distance was estimated.
  final bool isEstimated;

  /// Decoded road geometry when available (empty for estimate-only results).
  final List<LatLng> polylinePoints;

  /// Turn-by-turn steps when the route came from Directions.
  final List<NavigationStep> steps;

  /// Distance and ETA came from a road API, not a straight-line guess.
  bool get hasRoadMetrics => !isEstimated && distanceKm >= 0.05;

  /// Geometry the map may draw. A two-point connector is not a road route.
  bool get isRoadRoute => hasRoadMetrics && polylinePoints.length >= 3;
}

/// Driving distance via Firebase Cloud Function / Google APIs, with fallback.
class DrivingDistanceService {
  DrivingDistanceService({
    http.Client? client,
    FirebaseFunctions? functions,
  })  : _client = client ?? http.Client(),
        _functions = functions ?? FirebaseFunctions.instance;

  final http.Client _client;
  final FirebaseFunctions _functions;
  static final Map<String, ({DrivingRouteInfo info, DateTime at})> _routeCache =
      {};
  static const Duration _timeout = Duration(seconds: 8);
  static const Duration _cloudTimeout = Duration(seconds: 8);
  static const _roadFactor = 1.3;

  Future<DrivingRouteInfo> getDrivingRoute(
    LatLng origin,
    LatLng destination, {
    Map<String, Object>? fareGuard,
  }) async {
    final detailed = await getDrivingRouteDetails(
      origin,
      destination,
      fareGuard: fareGuard,
    );
    return detailed;
  }

  /// Single call that returns ETA/distance plus road polyline when possible.
  Future<DrivingRouteInfo> getDrivingRouteDetails(
    LatLng origin,
    LatLng destination, {
    String languageCode = 'ar',
    Map<String, Object>? fareGuard,
  }) async {
    if (!MapsConfig.useGooglePlacesHttp) {
      return _estimateFromStraightLine(origin, destination);
    }

    final routeMode = MapsConfig.useWalkingRouteTest ? 'walking' : 'driving';
    final cacheKey =
        '${origin.latitude.toStringAsFixed(3)},${origin.longitude.toStringAsFixed(3)}|'
        '${destination.latitude.toStringAsFixed(3)},${destination.longitude.toStringAsFixed(3)}|'
        '$languageCode|$routeMode';
    final cached = _routeCache[cacheKey];
    // Longer TTL cuts duplicate Directions/callable load when many users
    // refresh maps during the same trip without stale fare quotes (fare uses
    // a separate booking call path).
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(seconds: 45) &&
        cached.info.isRoadRoute) {
      return cached.info;
    }

    // 1.1.4 test builds only: walking Directions on-device. Production
    // getDrivingRoute stays driving for published 1.1.3. Fare-area checks
    // still call the cloud function when fareGuard is set; metrics come from walking.
    if (MapsConfig.useWalkingRouteTest && !kIsWeb) {
      if (fareGuard != null) {
        try {
          await _tryCloudFunctionRouteDetails(
            origin,
            destination,
            languageCode: languageCode,
            fareGuard: fareGuard,
          );
        } catch (error) {
          if (_isServiceAreaBlock(error)) rethrow;
        }
      }
      final key = MapsConfig.placesWebApiKey;
      final walking = await _tryDirectionsRouteDetails(
        origin,
        destination,
        key,
        languageCode: languageCode,
        mode: 'walking',
      );
      if (walking != null && walking.hasRoadMetrics) {
        if (walking.isRoadRoute) {
          _routeCache[cacheKey] = (info: walking, at: DateTime.now());
        }
        return walking;
      }
      return _estimateFromStraightLine(origin, destination);
    }

    DrivingRouteInfo? cloudRoute;
    if (!kIsWeb) {
      cloudRoute = await _tryCloudFunctionRouteDetails(
        origin,
        destination,
        languageCode: languageCode,
        fareGuard: fareGuard,
      );
      if (cloudRoute != null && cloudRoute.hasRoadMetrics) {
        if (cloudRoute.isRoadRoute) {
          _routeCache[cacheKey] = (info: cloudRoute, at: DateTime.now());
        }
        return cloudRoute;
      }
      if (fareGuard != null) {
        return _estimateFromStraightLine(origin, destination);
      }
    }

    if (kIsWeb) {
      try {
        final webRoute = await fetchWebDrivingRoute(origin, destination)
            .timeout(_timeout, onTimeout: () => null);
        if (webRoute != null) {
          final points = await fetchWebDrivingPolyline(origin, destination);
          return DrivingRouteInfo(
            distanceKm: webRoute.distanceKm,
            durationMinutes: webRoute.durationMinutes,
            isEstimated: webRoute.isEstimated,
            polylinePoints: points != null && points.length >= 3
                ? points
                : const [],
          );
        }
      } catch (error) {
        if (kDebugMode) debugPrint('Web driving route failed: $error');
      }
      return _estimateFromStraightLine(origin, destination);
    }

    final key = MapsConfig.placesWebApiKey;

    try {
      final directions = await _tryDirectionsRouteDetails(
        origin,
        destination,
        key,
        languageCode: languageCode,
        mode: routeMode,
      );
      if (directions != null) {
        if (directions.isRoadRoute) {
          _routeCache[cacheKey] = (info: directions, at: DateTime.now());
        }
        return directions;
      }
    } catch (error) {
      if (kDebugMode) debugPrint('Directions route details failed: $error');
    }

    if (kDebugMode) {
      debugPrint(
        'All route sources failed. Using straight-line estimate.',
      );
    }
    return _estimateFromStraightLine(origin, destination);
  }

  Future<List<LatLng>> getRoutePolylinePoints(
    LatLng origin,
    LatLng destination,
  ) async {
    final detailed = await getDrivingRouteDetails(origin, destination);
    if (detailed.isRoadRoute) return detailed.polylinePoints;
    return const [];
  }

  Future<DrivingRouteInfo?> _tryCloudFunctionRouteDetails(
    LatLng origin,
    LatLng destination, {
    String languageCode = 'ar',
    Map<String, Object>? fareGuard,
  }) async {
    try {
      final callable = _functions.httpsCallable('getDrivingRoute');
      final result = await callable
          .call({
            'originLat': origin.latitude,
            'originLng': origin.longitude,
            'destLat': destination.latitude,
            'destLng': destination.longitude,
            'language': languageCode,
            if (fareGuard != null) 'purpose': 'fare',
            if (fareGuard != null) ...fareGuard,
          })
          .timeout(_cloudTimeout);
      final data = Map<String, dynamic>.from(result.data as Map);
      final distanceKm = (data['distanceKm'] as num?)?.toDouble();
      final durationMinutes = (data['durationMinutes'] as num?)?.toInt();
      if (distanceKm == null || durationMinutes == null) return null;

      final encoded = data['encodedPolyline'] as String? ?? '';
      final decoded = encoded.isEmpty ? const <LatLng>[] : decodePolyline(encoded);
      final points = decoded.length >= 3 ? decoded : const <LatLng>[];
      final steps = TurnByTurnGuide.parseDirectionSteps(
        data['steps'] as List<dynamic>?,
      );

      return DrivingRouteInfo(
        distanceKm: distanceKm,
        durationMinutes: durationMinutes,
        isEstimated: false,
        polylinePoints: points,
        steps: steps,
      );
    } catch (error) {
      if (fareGuard != null && _isServiceAreaBlock(error)) rethrow;
      if (kDebugMode) debugPrint('Cloud driving route failed: $error');
      return null;
    }
  }

  bool _isServiceAreaBlock(Object error) {
    final text = error.toString();
    return text.contains('outside_area') ||
        text.contains('location_required') ||
        text.contains('location_inaccurate') ||
        text.contains('location_stale') ||
        text.contains('area_mismatch') ||
        text.contains('duplicate_request');
  }

  Future<DrivingRouteInfo?> _tryDirectionsRouteDetails(
    LatLng origin,
    LatLng destination,
    String key, {
    String languageCode = 'ar',
    String mode = 'driving',
  }) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${origin.latitude},${origin.longitude}',
      'destination': '${destination.latitude},${destination.longitude}',
      'mode': mode,
      'key': key,
      'region': 'iq',
      'language': languageCode,
      'alternatives': 'true',
    });

    final response = await _client.get(uri).timeout(_timeout);
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final route = DrivingRouteSelect.shortestRouteMap(data);
    if (route == null) return null;

    final legs = route['legs'] as List<dynamic>? ?? const [];
    if (legs.isEmpty) return null;
    final leg = legs.first as Map<String, dynamic>;
    final distanceMeters = DrivingRouteSelect.totalLegMeters(route);
    final durationSeconds = DrivingRouteSelect.totalLegSeconds(route);
    if (distanceMeters <= 0 || durationSeconds <= 0) return null;

    final polyline = route['overview_polyline'] as Map<String, dynamic>?;
    final encoded = polyline?['points'] as String?;
    final decoded = (encoded == null || encoded.isEmpty)
        ? const <LatLng>[]
        : decodePolyline(encoded);
    final points = decoded.length >= 3 ? decoded : const <LatLng>[];
    final steps = TurnByTurnGuide.parseDirectionSteps(
      leg['steps'] as List<dynamic>?,
    );

    return DrivingRouteInfo(
      distanceKm: distanceMeters / 1000.0,
      durationMinutes: (durationSeconds / 60).ceil().clamp(1, 9999),
      isEstimated: false,
      polylinePoints: points,
      steps: steps,
    );
  }

  DrivingRouteInfo estimateRouteSync(LatLng origin, LatLng destination) {
    return _estimateFromStraightLine(origin, destination);
  }

  DrivingRouteInfo _estimateFromStraightLine(LatLng origin, LatLng destination) {
    const distance = Distance();
    final straightKm = distance.as(LengthUnit.Kilometer, origin, destination);
    final estimatedKm = ((straightKm * _roadFactor) * 100).round() / 100;
    final durationMinutes = (estimatedKm * 3).ceil().clamp(3, 45);

    return DrivingRouteInfo(
      distanceKm: estimatedKm,
      durationMinutes: durationMinutes,
      isEstimated: true,
    );
  }
}
