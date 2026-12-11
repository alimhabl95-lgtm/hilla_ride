import 'package:firebase_auth/firebase_auth.dart';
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
import 'package:hilla_ride/features/shared/widgets/app_gate.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class HillaRideApp extends StatelessWidget {
  const HillaRideApp({
    super.key,
    required this.variant,
    required this.firebaseReady,
    this.firebaseError = '',
  });

  final AppVariant variant;
  final bool firebaseReady;
  final String firebaseError;

  @override
  Widget build(BuildContext context) {
    final localeProvider = context.watch<LocaleProvider>();
    final locale = localeProvider.locale ?? const Locale('ar');

    return MaterialApp(
      title: variant.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) {
        final page = child ?? const SizedBox.shrink();
        return StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snapshot) {
            final signedIn = snapshot.data != null;
            final customer = context.watch<AppModeProvider>().selectedMode == UserRole.customer;
            if (signedIn && customer && !variant.isWebPortal) {
              return Theme(data: CustomerTheme.light, child: page);
            }
            return page;
          },
        );
      },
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
      home: firebaseReady
          ? _RootScaffold(variant: variant)
          : FirebaseSetupScreen(error: firebaseError),
    );
  }
}

class _RootScaffold extends StatelessWidget {
  const _RootScaffold({required this.variant});

  final AppVariant variant;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final selectedMode = context.watch<AppModeProvider>().selectedMode;
    final authService = context.read<AppState>().authService;
    final title = variant.isWebPortal ? variant.appTitle : l10n.appTitle;

    return StreamBuilder<User?>(
      stream: authService.authStateChanges(),
      builder: (context, authSnapshot) {
        final isLoggedIn = authSnapshot.data != null;
        final onChooser =
            !variant.isWebPortal && !isLoggedIn && selectedMode == null;
        final showBackToChooser =
            !variant.isWebPortal && !isLoggedIn && selectedMode != null;
        // Logged-in customer/driver use their own immersive chrome (map/dashboard).
        final hideRootAppBar = !variant.isWebPortal && isLoggedIn;

        return Scaffold(
          appBar: (onChooser || hideRootAppBar)
              ? null
              : AppBar(
                  title: Text(title),
                  leading: showBackToChooser
                      ? IconButton(
                          icon: const Icon(Icons.arrow_back),
                          onPressed: () =>
                              context.read<AppModeProvider>().clearMode(),
                        )
                      : null,
                  automaticallyImplyLeading: showBackToChooser,
                  actions: [
                    if (variant.isWebAdmin) const AdminProfileButton(),
                    if (!variant.isWebPortal) const MobileAppBarActions(),
                    const LanguageToggle(),
                    if (isLoggedIn || variant.isWebPortal) const LogoutButton(),
                  ],
                ),
          body: variant.isWebAdmin
              ? const AppShell()
              : AppGate(
                  bypassGate: false,
                  child: variant.isWebBusiness
                      ? const BusinessPortalShell()
                      : const WelcomeSplashGate(child: AppShell()),
                ),
        );
      },
    );
  }
}
