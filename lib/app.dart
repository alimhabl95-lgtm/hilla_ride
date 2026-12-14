import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/theme/app_theme.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/admin/widgets/admin_profile_button.dart';
import 'package:hilla_ride/features/auth/screens/app_shell.dart';
import 'package:hilla_ride/features/business/screens/business_portal_shell.dart';
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:hilla_ride/core/navigation/app_navigator.dart';
import 'package:hilla_ride/features/shared/widgets/app_gate.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class HillaRideApp extends StatefulWidget {
  const HillaRideApp({
    super.key,
    required this.variant,
    required this.firebaseReady,
    this.firebaseStarting = false,
    this.firebaseError = '',
  });

  final AppVariant variant;
  final bool firebaseReady;
  final bool firebaseStarting;
  final String firebaseError;

  @override
  State<HillaRideApp> createState() => _HillaRideAppState();
}

class _HillaRideAppState extends State<HillaRideApp> {
  late final _appTheme = AppTheme.light;
  late final _customerTheme = CustomerTheme.light;
  Stream<User?>? _authStream;
  String? _profileUid;
  Stream<AppUser?>? _profileStream;

  Stream<AppUser?>? _profileFor(String? uid) {
    if (_profileUid != uid) {
      _profileUid = uid;
      _profileStream = uid == null
          ? Stream<AppUser?>.value(null)
          : context.read<AppState>().authService.watchUser(uid);
    }
    return _profileStream;
  }

  void _retryAuth() => setState(() => _authStream = null);

  void _retryProfile() => setState(() => _profileUid = null);

  Widget _mobileNavigator(BuildContext context, Widget? child) {
    final stream = widget.firebaseReady
        ? _authStream ??= context
              .read<AppState>()
              .authService
              .authStateChanges()
              .distinct((previous, next) => previous?.uid == next?.uid)
        : null;
    return StreamBuilder<User?>(
      stream: stream,
      builder: (context, auth) {
        final uid =
            auth.connectionState == ConnectionState.waiting ||
                auth.connectionState == ConnectionState.none
            ? null
            : auth.data?.uid;
        return StreamBuilder<AppUser?>(
          stream: _profileFor(uid),
          builder: (context, profile) {
            // StreamBuilder retains old data during a stream change. Do not
            // use it for the old account's theme or to unblock the new account.
            final currentProfile =
                profile.connectionState == ConnectionState.waiting ||
                    profile.data?.uid != uid
                ? null
                : profile.data;
            return Provider<_MobileIdentity>.value(
              value: _MobileIdentity(
                auth: auth,
                profile: currentProfile,
                profilePending:
                    uid != null &&
                    profile.connectionState == ConnectionState.waiting,
                profileFailed:
                    uid != null &&
                    profile.connectionState != ConnectionState.waiting &&
                    profile.hasError,
                retryAuth: _retryAuth,
                retryProfile: _retryProfile,
              ),
              child: Theme(
                data: currentProfile?.role == UserRole.customer
                    ? _customerTheme
                    : Theme.of(context),
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final localeProvider = context.watch<LocaleProvider>();
    final locale = localeProvider.locale ?? const Locale('ar');
    final variant = widget.variant;

    return MaterialApp(
      navigatorKey: appRootNavigatorKey,
      title: variant.appTitle,
      debugShowCheckedModeBanner: false,
      theme: _appTheme,
      builder: variant.isWebPortal ? null : _mobileNavigator,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeResolutionCallback: (deviceLocale, supported) {
        if (localeProvider.locale != null) return localeProvider.locale;
        if (deviceLocale != null) {
          for (final supportedLocale in supported) {
            if (supportedLocale.languageCode == deviceLocale.languageCode) {
              return supportedLocale;
            }
          }
        }
        return const Locale('ar');
      },
      home: widget.firebaseStarting || widget.firebaseReady
          ? (variant.isWebPortal
                ? _PortalScaffold(variant: variant)
                : WelcomeSplashGate(
                    child: widget.firebaseReady
                        ? const _MobileHome()
                        : const StartupSurface(),
                  ))
          : FirebaseSetupScreen(error: widget.firebaseError),
    );
  }
}

class _MobileIdentity {
  const _MobileIdentity({
    required this.auth,
    required this.profile,
    required this.profilePending,
    required this.profileFailed,
    required this.retryAuth,
    required this.retryProfile,
  });

  final AsyncSnapshot<User?> auth;
  final AppUser? profile;
  final bool profilePending;
  final bool profileFailed;
  final VoidCallback retryAuth;
  final VoidCallback retryProfile;

  bool get authPending =>
      auth.connectionState == ConnectionState.none ||
      auth.connectionState == ConnectionState.waiting;
}

class _MobileHome extends StatelessWidget {
  const _MobileHome();

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<_MobileIdentity>();
    final uid = identity.auth.data?.uid;
    final Widget destination;
    if (identity.authPending || identity.profilePending) {
      destination = const StartupSurface();
    } else if (identity.auth.hasError || identity.profileFailed) {
      destination = StartupSurface(
        onRetry: identity.auth.hasError
            ? identity.retryAuth
            : identity.retryProfile,
      );
    } else if (uid == null) {
      destination = const _SignedOutHome();
    } else {
      destination = Scaffold(
        body: AppShell(userId: uid, profile: identity.profile),
      );
    }

    return AppGate(
      profile: identity.profile,
      useSharedProfile: true,
      waitForInitialPolicy:
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS),
      profilePending: identity.authPending || identity.profilePending,
      child: destination,
    );
  }
}

class _SignedOutHome extends StatelessWidget {
  const _SignedOutHome();

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<AppModeProvider>();
    if (!mode.hasRestored || WelcomeSplashGate.isShowing(context)) {
      return const StartupSurface();
    }

    return Scaffold(
      appBar: mode.selectedMode == null
          ? null
          : AppBar(
              title: Text(AppLocalizations.of(context)!.appTitle),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.read<AppModeProvider>().clearMode(),
              ),
              actions: const [LanguageToggle()],
            ),
      body: AppShell(selectedMode: mode.selectedMode),
    );
  }
}

class _PortalScaffold extends StatelessWidget {
  const _PortalScaffold({required this.variant});

  final AppVariant variant;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(variant.appTitle),
        automaticallyImplyLeading: false,
        actions: [
          if (variant.isWebAdmin) const AdminProfileButton(),
          const LanguageToggle(),
          const LogoutButton(),
        ],
      ),
      body: variant.isWebAdmin ? const AppShell() : const _BusinessGate(),
    );
  }
}

class _BusinessGate extends StatefulWidget {
  const _BusinessGate();

  @override
  State<_BusinessGate> createState() => _BusinessGateState();
}

class _BusinessGateState extends State<_BusinessGate> {
  late final _authStream = context
      .read<AppState>()
      .authService
      .authStateChanges();

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: _authStream,
    builder: (context, snapshot) => AppGate(
      legacyProfileUid: snapshot.data?.uid,
      child: const BusinessPortalShell(),
    ),
  );
}
