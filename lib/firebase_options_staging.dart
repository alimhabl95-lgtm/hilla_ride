import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Isolated staging project `hilla-ride-stg-209`. Never used by the
/// production Android/iOS 209 APK.
class StagingFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return web;
      case TargetPlatform.iOS:
        return web;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os',
    appId: '1:654285435204:web:e287741b108ffd0923a711',
    messagingSenderId: '654285435204',
    projectId: 'hilla-ride-stg-209',
    authDomain: 'hilla-ride-stg-209.web.app',
    storageBucket: 'hilla-ride-stg-209.firebasestorage.app',
  );
}
