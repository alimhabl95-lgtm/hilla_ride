import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iOS Firestore settings are applied once without swallowing exceptions', () {
    final source = File('ios/Runner/HillaFirestoreSettingsGuard.m').readAsStringSync();
    expect(source.contains('firestore.settings = HillaMakeFirestoreSettings()'), isTrue);
    expect(source.contains('gSettingsApplied = YES'), isTrue);
    expect(source.contains('@catch'), isFalse);
    expect(source.contains('method_setImplementation'), isFalse);
    expect(source.contains('ignored late settings'), isFalse);
  });

  test('Android Firestore settings helper assigns once and does not catch failures', () {
    final source = File(
      'android/app/src/main/kotlin/com/hillaride/hilla_ride/HillaFirestoreSettings.kt',
    ).readAsStringSync();
    expect(source.contains('firestoreSettings = settings'), isTrue);
    expect(source.contains('if (applied) return'), isTrue);
    expect(source.contains('catch'), isFalse);
  });

  test('Dart mobile startup does not reassign Firestore settings', () {
    final source = File('lib/core/config/firebase_config.dart').readAsStringSync();
    expect(source.contains('TargetPlatform.android'), isTrue);
    expect(source.contains('catch (_) {}'), isFalse);
  });

  test('cloud_firestore settings patch skips a second assignment after host apply', () {
    final source =
        File('scripts/patch_cloud_firestore_settings.py').readAsStringSync();
    expect(source.contains('HillaApplyFirestoreSettingsIfNeeded'), isTrue);
    expect(source.contains('HillaFirestoreSettingsAlreadyApplied'), isTrue);
    expect(source.contains('assignFirestoreSettingsOnce'), isTrue);
  });
}
