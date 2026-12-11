import 'package:geolocator/geolocator.dart';
import 'package:hilla_ride/core/services/approved_service_areas.dart';
import 'package:latlong2/latlong.dart';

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
      if (accuracy != null) 'customerAccuracyM': accuracy,
      if (at != null) 'customerLocationAt': at.millisecondsSinceEpoch,
    };
  }
}

/// Fresh GPS check used before search, fare quotes, and ride creation.
class CustomerLocationGuard {
  CustomerLocationGuard._();

  static const maxAccuracyMeters = 150.0;
  static const maxAge = Duration(minutes: 2);
  static CustomerLocationFix? _cached;

  static Future<CustomerLocationFix> check({bool force = false}) async {
    final cached = _cached;
    if (!force &&
        cached != null &&
        cached.capturedAt != null &&
        DateTime.now().difference(cached.capturedAt!) < const Duration(seconds: 20)) {
      return cached;
    }
    final fix = await _read();
    _cached = fix;
    return fix;
  }

  static Future<CustomerLocationFix> requireBookable() async {
    final fix = await check(force: true);
    if (!fix.canBook) {
      throw StateError(fix.block.name);
    }
    return fix;
  }

  static Future<CustomerLocationFix> _read() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      return const CustomerLocationFix(block: CustomerLocationBlock.serviceDisabled);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return const CustomerLocationFix(block: CustomerLocationBlock.permissionDenied);
    }
    Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
    } catch (_) {
      return const CustomerLocationFix(block: CustomerLocationBlock.inaccurate);
    }
    final accuracy = position.accuracy;
    final point = LatLng(position.latitude, position.longitude);
    final area = await ApprovedServiceAreas.resolve(point);
    // A reported point inside the service area can book with a weaker fix.
    // A fix coarser than 1 km, or a point outside every area, still cannot.
    final accurateEnough = accuracy.isFinite &&
        accuracy > 0 &&
        accuracy <= (area == null ? maxAccuracyMeters : 1000);
    if (!accurateEnough) {
      return CustomerLocationFix(
        block: CustomerLocationBlock.inaccurate,
        point: point,
        accuracyMeters: accuracy,
        capturedAt: DateTime.now(),
      );
    }
    return CustomerLocationFix(
      block: area == null ? CustomerLocationBlock.outside : CustomerLocationBlock.none,
      area: area,
      point: point,
      accuracyMeters: accuracy,
      capturedAt: DateTime.now(),
    );
  }
}
