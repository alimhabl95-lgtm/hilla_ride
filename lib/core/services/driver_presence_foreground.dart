import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native background presence. Android uses a location foreground service.
/// iOS uses Core Location background updates. Both publish independently of
/// Flutter timers while the operating system still allows execution.
class DriverPresenceForeground {
  static const _channel = MethodChannel('hilla_ride/presence');

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> start({required String driverId}) async {
    if (!supported) return;
    if (driverId.isEmpty) {
      throw StateError('missing_driver');
    }
    await _channel.invokeMethod<void>('start', {'driverId': driverId});
  }

  static Future<void> stop() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (error) {
      debugPrint('driver presence service stop failed: $error');
    }
  }
}
