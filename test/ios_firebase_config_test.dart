import 'package:firebase_core/firebase_core.dart';
// Use FlutterFire's test host so the real Dart initializeApp logic runs.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/firebase_options.dart';

class _NativeFirebase extends TestFirebaseCoreHostApi {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final options = DefaultFirebaseOptions.ios;
    return [
      CoreInitializeResponse(
        name: '[DEFAULT]',
        options: CoreFirebaseOptions(
          apiKey: 'native-plist-test-key',
          appId: options.appId,
          messagingSenderId: options.messagingSenderId,
          projectId: options.projectId,
          iosBundleId: options.iosBundleId,
        ),
        pluginConstants: {},
      ),
    ];
  }

  @override
  Future<CoreInitializeResponse> initializeApp(
    String appName,
    CoreFirebaseOptions options,
  ) async => throw StateError('The native app should be reused');

  @override
  Future<CoreFirebaseOptions> optionsFromResource() async =>
      throw StateError('Use the native iOS default app');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'iOS app bootstrap reuses the native default app despite different keys',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestFirebaseCoreHostApi.setUp(_NativeFirebase());
      addTearDown(() {
        TestFirebaseCoreHostApi.setUp(null);
        debugDefaultTargetPlatformOverride = null;
      });

      expect(Firebase.apps, isEmpty);
      final app = await FirebaseConfig.ensureInitialized();
      expect(app.options.projectId, DefaultFirebaseOptions.ios.projectId);
      expect(app.options.apiKey, 'native-plist-test-key');
      expect((await FirebaseConfig.ensureInitialized()).name, app.name);

      // Build 188's setUpAll provided Dart options unconditionally.
      await expectLater(
        Firebase.initializeApp(options: DefaultFirebaseOptions.ios),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'duplicate-app',
          ),
        ),
      );
    },
  );
}
