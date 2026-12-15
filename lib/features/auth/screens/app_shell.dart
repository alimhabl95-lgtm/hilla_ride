import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/commercial_ads_service.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/services/places_catalog_sync.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/admin/screens/admin_dashboard_screen.dart';
import 'package:hilla_ride/features/auth/screens/missing_profile_recovery_screen.dart';
import 'package:hilla_ride/features/auth/screens/mode_chooser_screen.dart';
import 'package:hilla_ride/features/auth/screens/admin_login_screen.dart';
import 'package:hilla_ride/features/auth/widgets/admin_web_credentials.dart';
import 'package:hilla_ride/features/auth/screens/login_screen.dart';
import 'package:hilla_ride/features/auth/screens/required_password_change_screen.dart';
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:hilla_ride/features/customer/widgets/customer_app_entry.dart';
import 'package:hilla_ride/features/customer/screens/customer_profile_screen.dart';
import 'package:hilla_ride/features/customer/screens/customer_rewards_screen.dart';
import 'package:hilla_ride/features/customer/screens/customer_saved_places_screen.dart';
import 'package:hilla_ride/features/customer/screens/invite_friend_screen.dart';
import 'package:hilla_ride/core/config/legal_config.dart';
import 'package:hilla_ride/features/shared/screens/legal_content_screen.dart';
import 'package:hilla_ride/features/driver/screens/driver_home_screen.dart';
import 'package:hilla_ride/features/driver/screens/driver_registration_screen.dart';
import 'package:hilla_ride/features/manager/screens/manager_home_screen.dart';
import 'package:hilla_ride/features/shared/screens/ride_history_screen.dart';
import 'package:hilla_ride/features/shared/screens/help_support_screen.dart';
import 'package:hilla_ride/features/shared/screens/user_profile_screen.dart';
import 'package:hilla_ride/features/shared/screens/announcements_screen.dart';
import 'package:hilla_ride/core/auth/app_logout.dart';
import 'package:hilla_ride/features/auth/widgets/session_guard.dart';
import 'package:hilla_ride/features/shared/widgets/announcement_icon_button.dart';
import 'package:hilla_ride/features/shared/widgets/current_ride_icon_button.dart';
import 'package:hilla_ride/features/shared/widgets/legal_documents_button.dart';
import 'package:hilla_ride/features/shared/widgets/chat_alert_sync.dart';
import 'package:hilla_ride/features/shared/widgets/ride_alert_overlay.dart';
import 'package:hilla_ride/features/shared/widgets/ride_feedback_host.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, this.userId, this.profile, this.selectedMode});

  final String? userId;
  final AppUser? profile;
  final UserRole? selectedMode;

  @override
  Widget build(BuildContext context) {
    if (AppConfig.variant.isWebAdmin) {
      return const _AdminShell();
    }
    final uid = userId;
    if (uid == null) {
      final mode = selectedMode;
      return mode == null
          ? const ModeChooserScreen()
          : LoginScreen(selectedMode: mode);
    }

    return SessionGuard(
      key: ValueKey(uid),
      userId: uid,
      child: RideAlertOverlay(
        child: FcmTokenSync(
          userId: uid,
          role: profile?.role,
          child: RideFeedbackHost(child: _LoggedInMobileShell(profile: profile)),
        ),
      ),
    );
  }
}

class _LoggedInMobileShell extends StatelessWidget {
  const _LoggedInMobileShell({required this.profile});

  final AppUser? profile;

  @override
  Widget build(BuildContext context) {
    final profile = this.profile;
    if (profile == null) return const MissingProfileRecoveryScreen();

    if (profile.role == UserRole.customer || profile.role == UserRole.driver) {
      final mode = context.watch<AppModeProvider>();
      if (mode.hasRestored && mode.selectedMode != profile.role) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              context.read<AppState>().authService.currentUser?.uid !=
                  profile.uid ||
              context.widget != this) {
            return;
          }
          unawaited(mode.selectMode(profile.role));
        });
      }
    }

    if (profile.role == UserRole.driver) {
      return AnnouncementSync(
        audience: 'drivers',
        child: RideAlertSync(
          mode: UserRole.driver,
          child: ChatAlertSync(
            mode: UserRole.driver,
            child: _DriverFlow(uid: profile.uid, phone: profile.phone),
          ),
        ),
      );
    }

    if (profile.role == UserRole.customer) {
      if (!profile.isProfileComplete) return const CustomerProfileScreen();
      if (profile.isBlocked) return const CustomerBlockedScreen();
      return AnnouncementSync(
        audience: 'customers',
        child: RideAlertSync(
          mode: UserRole.customer,
          child: ChatAlertSync(
            mode: UserRole.customer,
            child: CustomerAppEntry(user: profile),
          ),
        ),
      );
    }

    return const ModeChooserScreen();
  }
}

class _AdminShell extends StatelessWidget {
  const _AdminShell();

  @override
  Widget build(BuildContext context) {
    final authService = context.read<AppState>().authService;

    return StreamBuilder<User?>(
      stream: authService.authStateChanges(),
      builder: (context, authSnapshot) {
        final firebaseUser = authSnapshot.data;
        if (firebaseUser == null) {
          if (authSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          return const AdminLoginScreen();
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          AdminWebCredentials.hideNativeOverlay();
        });

        return StreamBuilder<AppUser?>(
          stream: authService.watchCurrentProfile(),
          builder: (context, profileSnapshot) {
            final profile = profileSnapshot.data;
            if (profile == null) {
              if (profileSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              return const MissingProfileRecoveryScreen();
            }
            if (profile.isPendingAssistant) {
              return const _AssistantPendingApproval();
            }
            if (profile.isBlocked) {
              return const _ManagerAccessDenied();
            }
            if (profile.role == UserRole.manager && !profile.isProfileComplete) {
              return const ManagerProfileSetupScreen();
            }
            if (!profile.isAdminUser) {
              return const _ManagerAccessDenied();
            }
            return AdminDashboardScreen(adminUser: profile);
          },
        );
      },
    );
  }
}

class _AssistantPendingApproval extends StatelessWidget {
  const _AssistantPendingApproval();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.hourglass_top, size: 64),
              const SizedBox(height: 16),
              Text(
                l10n.assistantPendingApprovalMessage,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.read<AppState>().authService.signOut(),
                child: Text(l10n.logout),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManagerAccessDenied extends StatelessWidget {
  const _ManagerAccessDenied();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, size: 64),
            const SizedBox(height: 16),
            Text(l10n.managerAccessDenied, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.read<AppState>().authService.signOut(),
              child: Text(l10n.logout),
            ),
          ],
        ),
      ),
    );
  }
}

class FcmTokenSync extends StatefulWidget {
  const FcmTokenSync({
    super.key,
    required this.userId,
    required this.role,
    required this.child,
  });

  final String userId;
  final UserRole? role;
  final Widget child;

  @override
  State<FcmTokenSync> createState() => _FcmTokenSyncState();
}

class _FcmTokenSyncState extends State<FcmTokenSync>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _tokenSubscription;

  @override
  void initState() {
    super.initState();
    _tokenSubscription = NotificationService.tokenRefresh().listen(
      (_) => unawaited(_syncToken()),
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_syncToken());
  }

  @override
  void didUpdateWidget(covariant FcmTokenSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role || oldWidget.userId != widget.userId) {
      unawaited(_syncToken());
    }
  }

  @override
  void dispose() {
    unawaited(_tokenSubscription?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    NotificationService.noteLifecycle(state);
    if (state == AppLifecycleState.resumed) {
      unawaited(NotificationService.loadChatClaims());
      unawaited(PlacesCatalogSync.resume());
      CommercialAdsController.instance.resume();
      _syncToken();
    }
  }

  Future<void> _syncToken() async {
    if (!mounted) return;
    final auth = context.read<AppState>().authService;
    final uid = widget.userId;
    if (auth.currentUser?.uid != uid) return;
    final role = widget.role;
    if (role == null || role == UserRole.manager || role == UserRole.assistant) {
      return;
    }

    try {
      final token = await NotificationService.getToken();
      if (token == null ||
          !mounted ||
          auth.currentUser?.uid != uid ||
          widget.role != role) {
        return;
      }

      await NotificationService.saveTokenForUser(
        firestore: FirebaseFirestore.instance,
        uid: uid,
        role: role,
        token: token,
      );
    } catch (error) {
      debugPrint('FCM token sync failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AnnouncementSync extends StatefulWidget {
  const AnnouncementSync({
    super.key,
    required this.audience,
    required this.child,
  });

  final String audience;
  final Widget child;

  @override
  State<AnnouncementSync> createState() => _AnnouncementSyncState();
}

class _AnnouncementSyncState extends State<AnnouncementSync> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    NotificationService.startAnnouncementListener(
      firestore: FirebaseFirestore.instance,
      audience: widget.audience,
    );
  }

  @override
  void dispose() {
    NotificationService.stopAnnouncementListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class RideAlertSync extends StatefulWidget {
  const RideAlertSync({
    super.key,
    required this.mode,
    required this.child,
  });

  final UserRole mode;
  final Widget child;

  @override
  State<RideAlertSync> createState() => _RideAlertSyncState();
}

class _RideAlertSyncState extends State<RideAlertSync> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncListeners());
  }

  @override
  void didUpdateWidget(RideAlertSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _syncListeners();
    }
  }

  void _syncListeners() {
    final user = context.read<AppState>().authService.currentUser;
    if (user == null) return;

    NotificationService.startRideAlertListeners(
      firestore: FirebaseFirestore.instance,
      uid: user.uid,
      role: widget.mode,
    );
  }

  @override
  void dispose() {
    NotificationService.stopRideAlertListeners();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _DriverFlow extends StatefulWidget {
  const _DriverFlow({required this.uid, required this.phone});

  final String uid;
  final String phone;

  @override
  State<_DriverFlow> createState() => _DriverFlowState();
}

class _DriverFlowState extends State<_DriverFlow> {
  Stream<DriverProfile?>? _driverStream;
  Stream<bool>? _passwordStream;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return StreamBuilder<DriverProfile?>(
      stream: _driverStream ??= app.driverService.watchDriver(widget.uid),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const StartupSurface();
        }
        if (snapshot.hasError) {
          return StartupSurface(
            onRetry: () => setState(() => _driverStream = null),
          );
        }
        final driver = snapshot.data;
        if (driver == null) {
          return DriverRegistrationScreen(phone: widget.phone);
        }

        if (driver.isBlocked) {
          return const DriverBlockedScreen();
        }

        switch (driver.approvalStatus) {
          case DriverApprovalStatus.pending:
            return const DriverPendingScreen();
          case DriverApprovalStatus.rejected:
            return const DriverRejectedScreen();
          case DriverApprovalStatus.approved:
            return StreamBuilder<bool>(
              stream: _passwordStream ??=
                  app.authService.watchMustChangePassword(widget.uid),
              builder: (context, passwordSnap) {
                if (passwordSnap.connectionState == ConnectionState.waiting ||
                    !passwordSnap.hasData) {
                  return StartupSurface(
                    onRetry: passwordSnap.hasError
                        ? () => setState(() => _passwordStream = null)
                        : null,
                  );
                }
                if (passwordSnap.data == true) {
                  return const RequiredPasswordChangeScreen();
                }
                return DriverHomeScreen(driver: driver);
              },
            );
        }
      },
    );
  }
}

class FirebaseSetupScreen extends StatelessWidget {
  const FirebaseSetupScreen({super.key, required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.cloud_off, size: 64),
              const SizedBox(height: 16),
              Text(l10n.firebaseSetupRequired, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(error, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class MobileAppBarActions extends StatelessWidget {
  const MobileAppBarActions({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final modeProvider = context.watch<AppModeProvider>();
    final authService = context.read<AppState>().authService;
    final uid = authService.currentUser?.uid;
    if (uid == null) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<AppUser?>(
      stream: authService.watchCurrentProfile(),
      builder: (context, profileSnapshot) {
        final mode = modeProvider.selectedMode ?? profileSnapshot.data?.role;
        if (mode != UserRole.customer && mode != UserRole.driver) {
          return const SizedBox.shrink();
        }
        final role = mode!;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CurrentRideIconButton(role: role),
            const LegalDocumentsButton(),
            AnnouncementIconButton(role: role),
            IconButton(
              tooltip: l10n.myProfileTitle,
              icon: const Icon(Icons.person_outline),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UserProfileScreen(role: role),
                  ),
                );
              },
            ),
            if (role == UserRole.driver) ...[
              IconButton(
                tooltip: l10n.completedRidesCount,
                icon: const Icon(Icons.check_circle_outline),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RideHistoryScreen(
                        driverId: uid,
                        statusFilter: RideStatus.completed,
                        title: l10n.completedRidesCount,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: l10n.cancelledRidesCount,
                icon: const Icon(Icons.cancel_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RideHistoryScreen(
                        driverId: uid,
                        statusFilter: RideStatus.cancelled,
                        title: l10n.cancelledRidesCount,
                      ),
                    ),
                  );
                },
              ),
            ] else if (role == UserRole.customer)
              IconButton(
                tooltip: l10n.myTripsTitle,
                icon: const Icon(Icons.receipt_long_outlined),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RideHistoryScreen(
                        customerId: uid,
                        title: l10n.myTripsTitle,
                      ),
                    ),
                  );
                },
              ),
            IconButton(
              tooltip: l10n.supportTitle,
              icon: const Icon(Icons.support_agent_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const HelpSupportScreen()),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class LanguageToggle extends StatelessWidget {
  const LanguageToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final localeProvider = context.watch<LocaleProvider>();

    return PopupMenuButton<Locale>(
      icon: const Icon(Icons.language),
      onSelected: localeProvider.setLocale,
      itemBuilder: (context) => [
        PopupMenuItem(value: const Locale('en'), child: Text(l10n.english)),
        PopupMenuItem(value: const Locale('ar'), child: Text(l10n.arabic)),
      ],
    );
  }
}

class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return IconButton(
      tooltip: l10n.logout,
      onPressed: () => logoutFromApp(context),
      icon: const Icon(Icons.logout),
    );
  }
}

/// Floating circular action strip for immersive customer/driver map chrome.
class MobileFloatingChrome extends StatelessWidget {
  const MobileFloatingChrome({
    super.key,
    required this.role,
  });

  final UserRole role;

  Widget _circleWrap(Widget child) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      shadowColor: AppBrandAssets.brandNavy.withValues(alpha: 0.12),
      child: SizedBox(width: 42, height: 42, child: Center(child: child)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final uid = context.read<AppState>().authService.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    Future<void> logout() async {
      await logoutFromApp(context);
    }

    Future<void> openCustomerMenu() async {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetContext) {
          Widget item({
            required IconData icon,
            required String label,
            required VoidCallback onTap,
            Color? color,
          }) {
            return ListTile(
              leading: Icon(icon, color: color ?? AppBrandAssets.brandTealDark),
              title: Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: color ?? AppBrandAssets.brandNavy,
                ),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onTap();
              },
            );
          }

          return Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (role == UserRole.customer)
                      item(
                        icon: Icons.language,
                        label: isAr ? 'English' : 'العربية',
                        onTap: () {
                          context.read<LocaleProvider>().setLocale(
                                isAr ? const Locale('en') : const Locale('ar'),
                              );
                        },
                      ),
                    if (role == UserRole.customer)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: CustomerCurrentRideMenuTile(customerId: uid),
                      ),
                    if (role == UserRole.customer)
                      const SizedBox(height: 4),
                    item(
                      icon: Icons.person_outline,
                      label: l10n.myProfileTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => UserProfileScreen(role: role),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.receipt_long_outlined,
                      label: l10n.myTripsTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RideHistoryScreen(
                              customerId: uid,
                              title: l10n.myTripsTitle,
                            ),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.notifications_none,
                      label: l10n.announcementsTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const AnnouncementsScreen(audience: 'customers'),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.card_giftcard_outlined,
                      label: l10n.rewardsTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CustomerRewardsRoute(uid: uid),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.person_add_alt_outlined,
                      label: InviteFriendScreen.title(context),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const InviteFriendScreen(),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.headset_mic_outlined,
                      label: l10n.supportTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const HelpSupportScreen(),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.bookmark_border,
                      label: l10n.savedPlacesTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const CustomerSavedPlacesScreen(),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.settings_outlined,
                      label: l10n.settingsTitle,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => UserProfileScreen(role: role),
                          ),
                        );
                      },
                    ),
                    item(
                      icon: Icons.lock_outline,
                      label: l10n.privacyPolicy,
                      onTap: () async {
                        final config = await context
                            .read<AppState>()
                            .appConfigService
                            .getConfig();
                        if (!context.mounted) return;
                        await LegalContentScreen.open(
                          context: context,
                          kind: LegalContentKind.privacy,
                          config: config,
                          languageCode: l10n.localeName.startsWith('ar') ? 'ar' : 'en',
                        );
                      },
                    ),
                    if (LegalConfig.usesCompanyDocuments)
                      item(
                        icon: Icons.description_outlined,
                        label: l10n.termsOfService,
                        onTap: () async {
                          final config = await context
                              .read<AppState>()
                              .appConfigService
                              .getConfig();
                          if (!context.mounted) return;
                          await LegalContentScreen.open(
                            context: context,
                            kind: LegalContentKind.terms,
                            config: config,
                            languageCode:
                                l10n.localeName.startsWith('ar') ? 'ar' : 'en',
                          );
                        },
                      ),
                    const Divider(),
                    item(
                      icon: Icons.logout,
                      label: l10n.logout,
                      color: AppBrandAssets.brandDanger,
                      onTap: logout,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    Widget languageButton() {
      return Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 2,
        shadowColor: AppBrandAssets.brandNavy.withValues(alpha: 0.12),
        child: PopupMenuButton<Locale>(
          tooltip: isAr ? 'اللغة' : 'Language',
          offset: const Offset(0, 48),
          icon: const Icon(
            Icons.language,
            color: AppBrandAssets.brandTealDark,
          ),
          onSelected: context.read<LocaleProvider>().setLocale,
          itemBuilder: (context) => [
            PopupMenuItem(
              value: const Locale('en'),
              child: Text(l10n.english),
            ),
            PopupMenuItem(
              value: const Locale('ar'),
              child: Text(l10n.arabic),
            ),
          ],
        ),
      );
    }

    if (role == UserRole.customer) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: isAr ? 'القائمة' : 'Menu',
              onPressed: openCustomerMenu,
              icon: const Icon(Icons.menu, color: CustomerPalette.navy, size: 28),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isAr ? 'هلو تكتك' : 'Hello Tuk-Tuk',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                            color: CustomerPalette.navy,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          isAr ? 'Hello Tuk-Tuk' : 'هلو تكتك',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: CustomerPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Image.asset(
                    AppBrandAssets.logo,
                    width: 40,
                    height: 40,
                    fit: BoxFit.contain,
                  ),
                ],
              ),
            ),
            const _CustomerAlertButton(),
          ],
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Theme(
        data: Theme.of(context).copyWith(
          iconTheme: const IconThemeData(
            color: AppBrandAssets.brandTealDark,
            size: 22,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _circleWrap(CurrentRideFloatingButton(role: role)),
            const SizedBox(width: 8),
            languageButton(),
            if (role == UserRole.customer) ...[
              const SizedBox(width: 8),
              AppCircleIconButton(
                tooltip: isAr ? 'القائمة' : 'Menu',
                icon: Icons.menu,
                onPressed: openCustomerMenu,
              ),
            ] else ...[
              const SizedBox(width: 8),
              AppCircleIconButton(
                tooltip: l10n.myProfileTitle,
                icon: Icons.person_outline,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UserProfileScreen(role: role),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              AppCircleIconButton(
                tooltip: l10n.supportTitle,
                icon: Icons.headset_mic_outlined,
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const HelpSupportScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              _circleWrap(AnnouncementIconButton(role: role)),
              const SizedBox(width: 8),
              AppCircleIconButton(
                tooltip: l10n.logout,
                icon: Icons.logout,
                foregroundColor: AppBrandAssets.brandDanger,
                onPressed: logout,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CustomerAlertButton extends StatelessWidget {
  const _CustomerAlertButton();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final service = context.read<AppState>().announcementService;
    return StreamBuilder<List<Announcement>>(
      stream: service.watchAnnouncements('customers'),
      builder: (context, announcementSnapshot) {
        final items = announcementSnapshot.data ?? const <Announcement>[];
        return StreamBuilder<Set<String>>(
          stream: service.watchReadIds(),
          builder: (context, readSnapshot) {
            final unread = service.unreadCount(
              items,
              readSnapshot.data ?? const {},
            );
            return IconButton(
              tooltip: l10n.announcementsTitle,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        const AnnouncementsScreen(audience: 'customers'),
                  ),
                );
              },
              icon: Badge(
                isLabelVisible: unread > 0,
                backgroundColor: const Color(0xFFE11D48),
                smallSize: 8,
                child: const Icon(
                  Icons.notifications_none_rounded,
                  color: Color(0xFF1F2937),
                  size: 28,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
