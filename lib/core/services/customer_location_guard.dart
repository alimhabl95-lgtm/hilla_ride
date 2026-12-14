import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hilla_ride/core/services/approved_service_areas.dart';
import 'package:latlong2/latlong.dart';

/// Default accuracy, in meters, required before a point outside every
/// service area is treated as truly outside. A coarser fix stays "weak GPS".
const double defaultCustomerGpsAccuracyMeters = 150;

/// A point already inside a service area can still book up to this accuracy.
const double insideAreaAccuracyMeters = 1000;

double normalizeCustomerGpsAccuracyMeters(Object? value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || !parsed.isFinite) return defaultCustomerGpsAccuracyMeters;
  if (parsed < 30) return 30;
  if (parsed > 1000) return 1000;
  return parsed;
}

CustomerLocationBlock classifyCustomerLocation({
  required bool serviceEnabled,
  required bool permissionGranted,
  required double? accuracyMeters,
  required bool insideArea,
  double trustAccuracyMeters = defaultCustomerGpsAccuracyMeters,
}) {
  if (!serviceEnabled) return CustomerLocationBlock.serviceDisabled;
  if (!permissionGranted) return CustomerLocationBlock.permissionDenied;
  final accuracy = accuracyMeters;
  if (accuracy == null || !accuracy.isFinite || accuracy <= 0) {
    return CustomerLocationBlock.inaccurate;
  }
  final trust = normalizeCustomerGpsAccuracyMeters(trustAccuracyMeters);
  final insideLimit = insideAreaAccuracyMeters > trust
      ? insideAreaAccuracyMeters
      : trust;
  if (insideArea) {
    return accuracy <= insideLimit
        ? CustomerLocationBlock.none
        : CustomerLocationBlock.inaccurate;
  }
  return accuracy <= trust
      ? CustomerLocationBlock.outside
      : CustomerLocationBlock.inaccurate;
}

enum CustomerLocationBlock {
  none,
  serviceDisabled,
  permissionDenied,
  inaccurate,
  outside,
}

class CustomerLocationFix {
  const CustomerLocationFix({
    required this.block,
    this.area,
    this.point,
    this.accuracyMeters,
    this.capturedAt,
  });

  final CustomerLocationBlock block;
  final ApprovedArea? area;
  final LatLng? point;
  final double? accuracyMeters;
  final DateTime? capturedAt;

  bool get canBook => block == CustomerLocationBlock.none && area != null;

  Map<String, Object> toRidePayload() {
    final point = this.point;
    final at = capturedAt;
    final accuracy = accuracyMeters;
    return {
      if (point != null) 'customerLat': point.latitude,
      if (point != null) 'customerLng': point.longitude,
      'customerAccuracyM': ?accuracy,
      if (at != null) 'customerLocationAt': at.millisecondsSinceEpoch,
    };
  }
}

/// Fresh GPS check used before search, fare quotes, and ride creation.
class CustomerLocationGuard {
  CustomerLocationGuard._();

  static const maxAccuracyMeters = defaultCustomerGpsAccuracyMeters;
  static const maxAge = Duration(minutes: 2);
  static CustomerLocationFix? _cached;
  static Future<CustomerLocationFix>? _inFlight;
  static double _trustMeters = defaultCustomerGpsAccuracyMeters;
  static DateTime? _trustReadAt;

  static Future<CustomerLocationFix> check({bool force = false}) {
    final cached = _cached;
    if (!force &&
        cached != null &&
        cached.capturedAt != null &&
        DateTime.now().difference(cached.capturedAt!) < const Duration(seconds: 20)) {
      return Future<CustomerLocationFix>.value(cached);
    }
    return _inFlight ??= _read().whenComplete(() => _inFlight = null);
  }

  static Future<CustomerLocationFix> requireBookable() async {
    final fix = await check(force: true);
    if (!fix.canBook) {
      throw StateError(fix.block.name);
    }
    return fix;
  }

  static Future<double> _trustAccuracyMeters() async {
    final readAt = _trustReadAt;
    if (readAt != null &&
        DateTime.now().difference(readAt) < const Duration(minutes: 10)) {
      return _trustMeters;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .doc('config/app')
          .get()
          .timeout(const Duration(seconds: 3));
      _trustMeters = normalizeCustomerGpsAccuracyMeters(
        snap.data()?['customerGpsAccuracyMeters'],
      );
    } catch (_) {}
    _trustReadAt = DateTime.now();
    return _trustMeters;
  }

  static Future<Position?> _freshPosition() async {
    const attempts = <LocationSettings>[
      LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 8),
      ),
      LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 8),
      ),
    ];
    for (final settings in attempts) {
      try {
        return await Geolocator.getCurrentPosition(locationSettings: settings);
      } catch (_) {}
    }
    return null;
  }

  static bool _recent(Position position) {
    return DateTime.now().difference(position.timestamp) <= maxAge;
  }

  static Future<CustomerLocationFix> _fromPosition(
    Position position,
    double trustMeters,
  ) async {
    final point = LatLng(position.latitude, position.longitude);
    final area = await ApprovedServiceAreas.resolve(point);
    final block = classifyCustomerLocation(
      serviceEnabled: true,
      permissionGranted: true,
      accuracyMeters: position.accuracy,
      insideArea: area != null,
      trustAccuracyMeters: trustMeters,
    );
    return CustomerLocationFix(
      block: block,
      area: block == CustomerLocationBlock.none ? area : null,
      point: point,
      accuracyMeters: position.accuracy,
      capturedAt: DateTime.now(),
    );
  }

  static Future<CustomerLocationFix> _read() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      final fix = const CustomerLocationFix(
        block: CustomerLocationBlock.serviceDisabled,
      );
      _cached = fix;
      return fix;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      final fix = const CustomerLocationFix(
        block: CustomerLocationBlock.permissionDenied,
      );
      _cached = fix;
      return fix;
    }

    final trustFuture = _trustAccuracyMeters();
    Position? lastKnown;
    try {
      lastKnown = await Geolocator.getLastKnownPosition();
    } catch (_) {}
    final fresh = await _freshPosition();
    final trust = await trustFuture;
    final chosen = fresh ?? (lastKnown != null && _recent(lastKnown) ? lastKnown : null);
    if (chosen == null) {
      final fix = const CustomerLocationFix(block: CustomerLocationBlock.inaccurate);
      _cached = fix;
      return fix;
    }
    final fix = await _fromPosition(chosen, trust);
    if (fix.block == CustomerLocationBlock.inaccurate &&
        fresh != null &&
        lastKnown != null &&
        !identical(fresh, lastKnown) &&
        _recent(lastKnown)) {
      final fallback = await _fromPosition(lastKnown, trust);
      if (fallback.canBook) {
        _cached = fallback;
        return fallback;
      }
    }
    _cached = fix;
    return fix;
  }
}
