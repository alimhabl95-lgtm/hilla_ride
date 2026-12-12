import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/app.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/app_config_service.dart';
import 'package:hilla_ride/core/services/app_services.dart';
import 'package:hilla_ride/core/services/session_service.dart';
import 'package:hilla_ride/features/auth/screens/login_screen.dart';
import 'package:hilla_ride/features/auth/screens/missing_profile_recovery_screen.dart';
import 'package:hilla_ride/features/auth/screens/mode_chooser_screen.dart';
import 'package:hilla_ride/features/auth/widgets/session_guard.dart';
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    AppConfig.variant = AppVariant.mobile;
    SharedPreferences.setMockInitialValues({'last_user_mode': 'driver'});
    PackageInfo.setMockInitialValues(
      appName: 'Hello Tuk-Tuk',
      packageName: 'example',
      version: '1.0',
      buildNumber: '10',
      buildSignature: '',
    );
  });
  testWidgets('keeps the intro across Firebase init, then waits for auth', (
    tester,
  ) async {
    final app = _App();
    final ready = ValueNotifier(false);
    addTearDown(ready.dispose);
    await tester.pumpWidget(_appWidget(app, ready: ready));
    final intro = tester.state(find.byType(CustomerSplashScreen));
    expect(app.auth.authReads, 0);

    ready.value = true;
    await tester.pump();
    expect(tester.state(find.byType(CustomerSplashScreen)), same(intro));
    app.config.updates.add(AppRemoteConfig.defaults);
    await tester.pumpAndSettle();
    expect(find.byType(CustomerSplashScreen), findsNothing);
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(ModeChooserScreen), findsNothing);

    app.auth.emit(null);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      tester.widget<LoginScreen>(find.byType(LoginScreen)).selectedMode,
      UserRole.driver,
    );
    expect(app.auth.authReads, 1);
    expect(app.config.watchCalls, 1);
  });

  testWidgets('restored account keeps shared streams and stays gated', (
    tester,
  ) async {
    final app = _App();
    final user = _User('restored');
    app.auth.user = user;
    final locale = LocaleProvider();
    addTearDown(locale.dispose);
    await tester.pumpWidget(_appWidget(app, locale: locale));
    app.config.updates.add(AppRemoteConfig.defaults);
    await tester.pumpAndSettle();
    expect(app.auth.profileReads, isEmpty);
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);

    app.auth.emit(user);
    await tester.pumpAndSettle();
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.byType(MissingProfileRecoveryScreen), findsNothing);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(ModeChooserScreen), findsNothing);

    const profile = AppUser(
      uid: 'restored',
      phone: '',
      role: UserRole.driver,
      name: '',
      age: 20,
    );
    app.auth.profiles[user.uid]!.add(profile);
    await tester.pumpAndSettle();
    expect(find.byType(SessionGuard), findsOneWidget);
    expect(find.byType(StartupSurface), findsOneWidget);

    locale.setLocale(const Locale('en'));
    app.auth.profiles[user.uid]!.add(profile);
    await tester.pumpAndSettle();
    expect(app.auth.authReads, 1);
    expect(app.auth.profileReads, ['restored']);
    expect(app.config.watchCalls, 1);
    expect(app.sessions.validationCalls, ['restored']);

    app.sessions.initial.complete(false);
    await tester.pumpAndSettle();
    expect(app.auth.signOutCalls, 1);
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);

    app.auth.emit(null);
    app.auth.signOutResult.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('a late validation cannot sign out a different account', (
    tester,
  ) async {
    final app = _App();
    app.auth.user = _User('first');
    await tester.pumpWidget(_guardWidget(app));
    expect(app.sessions.validationCalls, ['first']);
    app.auth.user = _User('second');
    app.sessions.initial.complete(false);
    await tester.pump();
    expect(app.auth.signOutCalls, 0);
    expect(find.text('protected'), findsNothing);
  });

  testWidgets('session validation and remote revocation gate the child', (
    tester,
  ) async {
    final app = _App();
    app.auth.user = _User('first');
    await tester.pumpWidget(_guardWidget(app));
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.text('protected'), findsNothing);

    app.sessions.initial.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('protected'), findsOneWidget);
    app.sessions.remote.add('another-session');
    await tester.pumpAndSettle();
    expect(app.auth.signOutCalls, 1);
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.text('protected'), findsNothing);
    app.auth.signOutResult.complete();
  });

  testWidgets('maintenance and mandatory update never expose login first', (
    tester,
  ) async {
    final app = _App();
    await tester.pumpWidget(_appWidget(app));
    app.auth.emit(null);
    await tester.pumpAndSettle();
    expect(find.byType(StartupSurface), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);

    app.config.updates.add(const AppRemoteConfig(maintenanceMode: true));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.build_circle_outlined), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);

    app.config.updates.add(
      const AppRemoteConfig(
        androidUpdateMode: AppUpdateMode.mandatory,
        androidStoreConfirmed: true,
        minAndroidBuild: 11,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.system_update), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(app.config.watchCalls, 1);
  });

  testWidgets('an idle driver still sees a mandatory update', (tester) async {
    final app = _App();
    await tester.pumpWidget(_appWidget(app));
    app.config.updates.add(
      const AppRemoteConfig(
        androidUpdateMode: AppUpdateMode.mandatory,
        androidStoreConfirmed: true,
        minAndroidBuild: 11,
      ),
    );
    app.auth.emit(_User('idle'));
    await tester.pumpAndSettle();
    app.auth.profiles['idle']!.add(
      const AppUser(
        uid: 'idle',
        phone: '',
        role: UserRole.driver,
        name: '',
        age: 20,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.system_update), findsOneWidget);
    expect(find.byType(SessionGuard), findsNothing);
  });
}

Widget _appWidget(
  _App app, {
  LocaleProvider? locale,
  ValueNotifier<bool>? ready,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AppState>.value(value: app),
      ChangeNotifierProvider(create: (_) => AppModeProvider()),
      if (locale == null)
        ChangeNotifierProvider(create: (_) => LocaleProvider())
      else
        ChangeNotifierProvider<LocaleProvider>.value(value: locale),
    ],
    child: ready == null
        ? const HillaRideApp(variant: AppVariant.mobile, firebaseReady: true)
        : ValueListenableBuilder<bool>(
            valueListenable: ready,
            builder: (_, ready, _) => HillaRideApp(
              variant: AppVariant.mobile,
              firebaseReady: ready,
              firebaseStarting: !ready,
            ),
          ),
  );
}

Widget _guardWidget(_App app) {
  return ChangeNotifierProvider<AppState>.value(
    value: app,
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SessionGuard(userId: 'first', child: Text('protected')),
      ),
    ),
  );
}

class _App extends ChangeNotifier implements AppState {
  final auth = _Auth();
  final config = _Config();
  final sessions = _Sessions();
  final rides = _Rides();

  @override
  AuthService get authService => auth;
  @override
  AppConfigService get appConfigService => config;
  @override
  SessionService get sessionService => sessions;
  @override
  RideService get rideService => rides;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends Fake implements AuthService {
  final states = StreamController<User?>.broadcast(sync: true);
  final profiles = <String, StreamController<AppUser?>>{};
  final profileReads = <String>[];
  final signOutResult = Completer<void>();
  int authReads = 0;
  int signOutCalls = 0;
  User? user;

  void emit(User? value) {
    user = value;
    states.add(value);
  }

  @override
  User? get currentUser => user;

  @override
  Stream<User?> authStateChanges() {
    authReads++;
    return states.stream;
  }

  @override
  Stream<AppUser?> watchUser(String uid) {
    profileReads.add(uid);
    return profiles
        .putIfAbsent(
          uid,
          () => StreamController<AppUser?>.broadcast(sync: true),
        )
        .stream;
  }

  @override
  Future<void> signOut() {
    signOutCalls++;
    return signOutResult.future;
  }
}

class _User extends Fake implements User {
  _User(this.uid);

  @override
  final String uid;
}

class _Config extends Fake implements AppConfigService {
  final updates = StreamController<AppRemoteConfig>.broadcast();
  int watchCalls = 0;

  @override
  Stream<AppRemoteConfig> watchConfig() {
    watchCalls++;
    return updates.stream;
  }
}

class _Sessions extends Fake implements SessionService {
  final initial = Completer<bool>();
  final remote = StreamController<String?>.broadcast();
  final validationCalls = <String>[];

  @override
  Future<bool> validateLocalSession(String uid) {
    validationCalls.add(uid);
    return initial.future;
  }

  @override
  Stream<String?> watchRemoteSession(String uid) => remote.stream;

  @override
  Future<bool> isSessionValid(String uid) async => false;
}

class _Rides extends Fake implements RideService {
  final driverRides = StreamController<Ride?>.broadcast();

  @override
  Stream<Ride?> watchAssignedRideForDriver(String driverId) =>
      driverRides.stream;
}
