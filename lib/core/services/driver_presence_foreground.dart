import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the Android process and network awake while a driver is online.
///
/// The 75-second heartbeat and 90-second GPS refresh are Dart timers. Android
/// freezes those timers after the screen locks unless a location foreground
/// service is running. The geolocator service posts that notification on a
/// hidden channel, so the system does not treat it as a foreground service.
class DriverPresenceForeground {
  static const _channel = MethodChannel('hilla_ride/presence');

  static Future<void> start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('start');
    } catch (error) {
      debugPrint('driver presence service start failed: $error');
    }
  }

  static Future<void> stop() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (error) {
      debugPrint('driver presence service stop failed: $error');
    }
  }
}
