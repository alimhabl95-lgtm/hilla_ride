import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// iOS Google Maps zooms toward the fingers, which moves the camera center.
/// The pin picker turns that off natively so zoom keeps the center fixed.
class IosMapPinMode {
  IosMapPinMode._();

  static const _channel = MethodChannel('hilla/map_pin_mode');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<Map<String, Object?>> setCenterZoom(bool enabled) async {
    if (!supported) return const {};
    try {
      final status = await _channel.invokeMethod<Map<Object?, Object?>>(
        'setCenterZoom',
        enabled,
      );
      return _clean(status);
    } catch (error) {
      return {'error': '$error'};
    }
  }

  static Future<Map<String, Object?>> status() async {
    if (!supported) return const {};
    try {
      final status = await _channel.invokeMethod<Map<Object?, Object?>>('status');
      return _clean(status);
    } catch (error) {
      return {'error': '$error'};
    }
  }

  /// True when every attached map keeps the center fixed while zooming.
  static bool centerZoomActive(Map<String, Object?> status) {
    final maps = status['maps'];
    if (status['centerZoom'] != true || maps is! List || maps.isEmpty) {
      return false;
    }
    return maps.every((map) =>
        map is Map && map['allowScrollDuringZoom'] == false);
  }

  static Map<String, Object?> _clean(Map<Object?, Object?>? raw) {
    if (raw == null) return const {};
    return {for (final entry in raw.entries) '${entry.key}': entry.value};
  }
}
