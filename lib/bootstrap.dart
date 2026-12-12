import 'dart:async';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:hilla_ride/app.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:provider/provider.dart';

Future<void> _initAndroidMapsRenderer() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final impl = GoogleMapsFlutterPlatform.instance;
  if (impl is! GoogleMapsFlutterAndroid) return;
  // Texture view. Hybrid composition left a grey surface on phones while
  // markers still drew, which hid the same Google tiles iOS already shows.
  impl.useAndroidViewSurface = false;
  try {
    await impl.initializeWithRenderer(AndroidMapRenderer.latest);
  } catch (error) {
    debugPrint('Android Maps renderer init failed: $error');
  }
}

void _useAndroidSystemPhotoPicker() {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) {
    picker.useAndroidPhotoPicker = true;
  }
}

const _placesDebugCheck = bool.fromEnvironment('PLACES_DEBUG_CHECK');

Future<void> _activateAppCheck() async {
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode || _placesDebugCheck
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
      providerApple: kDebugMode
          ? const AppleDebugProvider()
          : const AppleAppAttestProvider(),
    );
  } catch (error) {
    debugPrint('App Check activation failed: $error');
  }
}

Future<({bool ready, String error})> _initializeFirebase() async {
  var firebaseReady = false;
  var firebaseError = '';

  try {
    if (!FirebaseConfig.isConfigured) {
      firebaseError =
          'Firebase is not linked yet. Run flutterfire configure in the project folder.';
    } else {
      await FirebaseConfig.ensureInitialized();
      firebaseReady = true;
      if (!kIsWeb) {
        await _activateAppCheck();
      }
    }
  } catch (error, stackTrace) {
    // Native Android may already have created [DEFAULT]; treat that as ready.
    if (error.toString().contains('duplicate-app') &&
        Firebase.apps.isNotEmpty) {
      firebaseReady = true;
      if (!kIsWeb) {
        await _activateAppCheck();
      }
    } else {
      firebaseError = error.toString();
      debugPrint('Firebase.initializeApp failed: $error\n$stackTrace');
    }
  }

  return (ready: firebaseReady, error: firebaseError);
}

void _scheduleNotifications(AppVariant variant, bool firebaseReady) {
  if (firebaseReady && !variant.isWebPortal) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(() async {
        try {
          await NotificationService.initialize();
        } catch (error, stackTrace) {
          debugPrint(
            'NotificationService.initialize failed: $error\n$stackTrace',
          );
        }
      }());
    });
  }
}

Future<void> bootstrapApp(AppVariant variant) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppConfig.variant = variant;

  // Configure the Android plugins before any view can use them, but let
  // Maps renderer warmup run alongside Firebase and the phone's first frame.
  _useAndroidSystemPhotoPicker();
  final mapsWarmup = _initAndroidMapsRenderer();
  final nativeMobile =
      !kIsWeb &&
      variant == AppVariant.mobile &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  if (!nativeMobile) await mapsWarmup;
  final initialization = _initializeFirebase();
  final result = nativeMobile ? null : await initialization;
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState.create()),
        ChangeNotifierProvider(
          lazy: !nativeMobile,
          create: (_) => AppModeProvider(),
        ),
        ChangeNotifierProvider(create: (_) => LocaleProvider()..loadSaved()),
      ],
      child: nativeMobile
          ? FutureBuilder<({bool ready, String error})>(
              future: initialization,
              builder: (context, snapshot) => HillaRideApp(
                variant: variant,
                firebaseStarting:
                    snapshot.connectionState != ConnectionState.done,
                firebaseReady: snapshot.data?.ready ?? false,
                firebaseError:
                    snapshot.data?.error ?? snapshot.error?.toString() ?? '',
              ),
            )
          : HillaRideApp(
              variant: variant,
              firebaseReady: result!.ready,
              firebaseError: result.error,
            ),
    ),
  );
  _scheduleNotifications(variant, (result ?? await initialization).ready);
}
