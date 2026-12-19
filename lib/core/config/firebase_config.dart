import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/firebase_options.dart';
import 'package:hilla_ride/firebase_options_staging.dart';

class FirebaseConfig {
  FirebaseConfig._();

  static var _firestoreSettingsApplied = false;

  /// Compile-time switch for the isolated admin/backend staging project.
  /// Production Android/iOS 209 must not pass this define.
  static const useStaging = bool.fromEnvironment('HILLA_STAGING');

  static FirebaseOptions get options => useStaging
      ? StagingFirebaseOptions.currentPlatform
      : DefaultFirebaseOptions.currentPlatform;

  static bool get isConfigured {
    final current = options;
    return current.apiKey != 'REPLACE_ME' &&
        current.appId != 'REPLACE_ME' &&
        current.messagingSenderId != 'REPLACE_ME';
  }

  /// Safe init for Android/iOS where the native Google Services plugin may
  /// already have created the `[DEFAULT]` Firebase app.
  static Future<FirebaseApp> ensureInitialized() async {
    if (Firebase.apps.isNotEmpty) {
      _configureFirestore();
      return Firebase.app();
    }
    try {
      final app = await Firebase.initializeApp(
        options: options,
      );
      _configureFirestore();
      return app;
    } on FirebaseException catch (error) {
      if (error.code == 'duplicate-app' && Firebase.apps.isNotEmpty) {
        _configureFirestore();
        return Firebase.app();
      }
      rethrow;
    }
  }

  /// Bound persistence so low-end phones do not keep an unbounded cache.
  /// Android and iOS apply these settings once in native code before first use.
  static void _configureFirestore() {
    if (_firestoreSettingsApplied) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      _firestoreSettingsApplied = true;
      return;
    }
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: 20 * 1024 * 1024,
    );
    _firestoreSettingsApplied = true;
  }
}
