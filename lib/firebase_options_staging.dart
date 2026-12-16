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
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return web;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAT9eypC2IcLhnEzWN_Ezcch2X3fRZ7p8Q',
    appId: '1:654285435204:android:6f3d3f59b4e010aa23a711',
    messagingSenderId: '654285435204',
    projectId: 'hilla-ride-stg-209',
    storageBucket: 'hilla-ride-stg-209.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyB3by3Yu_kGe6ipFCtXg2aB3e8Tz_6gq8E',
    appId: '1:654285435204:ios:c8bc5c323d589e3f23a711',
    messagingSenderId: '654285435204',
    projectId: 'hilla-ride-stg-209',
    storageBucket: 'hilla-ride-stg-209.firebasestorage.app',
    iosBundleId: 'com.hillaride.hillaRide',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCJcDvhzAKbLK5L8pzxQPIY87l3LFEN-os',
    appId: '1:654285435204:web:e287741b108ffd0923a711',
    messagingSenderId: '654285435204',
    projectId: 'hilla-ride-stg-209',
    authDomain: 'hilla-ride-stg-209.web.app',
    storageBucket: 'hilla-ride-stg-209.firebasestorage.app',
  );
}
