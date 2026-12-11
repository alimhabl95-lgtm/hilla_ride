import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/app_client_version.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/store_release_check.dart';
import 'package:hilla_ride/core/utils/app_update_policy.dart';
import 'package:hilla_ride/core/utils/legal_url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

class AppGate extends StatefulWidget {
  const AppGate({
    super.key,
    required this.child,
    this.bypassGate = false,
  });

  final Widget child;
  final bool bypassGate;

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> with WidgetsBindingObserver {
  PackageInfo? _packageInfo;
  String? _storeKey;
  bool? _storeListsVersion;
  var _checkingStore = false;
  var _optionalDismissed = false;
  String? _rideKey;
  Stream<Ride?>? _rideStream;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb) unawaited(_loadPackage());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _storeKey = null;
      unawaited(_loadPackage());
    }
  }

  Future<void> _loadPackage() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _packageInfo = info);
    await _rememberVersion(info);
  }

  Future<void> _rememberVersion(PackageInfo info) async {
    if (kIsWeb) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final payload = await appClientVersionPayload();
    if (payload.isEmpty) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        ...payload,
        'appVersionName': info.version,
        'appBuildSeenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  bool _isAdminBypass(AppUser? profile) {
    if (widget.bypassGate || AppConfig.variant.isWebAdmin) return true;
    if (profile == null) return false;
    return profile.role == UserRole.manager || profile.role == UserRole.assistant;
  }

  int? _currentBuildNumber() {
    final buildText = _packageInfo?.buildNumber;
    if (buildText == null || buildText.isEmpty) return null;
    return int.tryParse(buildText);
  }

  Stream<Ride?> _activeRide(AppState state, AppUser? profile) {
    final key = '${profile?.role.name ?? ''}:${profile?.uid ?? ''}';
    if (_rideKey == key && _rideStream != null) return _rideStream!;
    _rideKey = key;
    if (profile == null) {
      _rideStream = Stream<Ride?>.value(null);
    } else if (profile.role == UserRole.driver) {
      _rideStream = state.rideService.watchAssignedRideForDriver(profile.uid);
    } else if (profile.role == UserRole.customer) {
      _rideStream = state.rideService.watchActiveRideForCustomer(profile.uid);
    } else {
      _rideStream = Stream<Ride?>.value(null);
    }
    return _rideStream!;
  }

  bool _tripActive(Ride? ride) => ride != null;

  Future<void> _checkStore(AppRemoteConfig config) async {
    if (kIsWeb || _checkingStore) return;
    final ios = Platform.isIOS;
    final version = ios ? config.iosLatestVersion : config.androidLatestVersion;
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? 'IQ';
    final key = '$ios|$version|$country|${_packageInfo?.buildNumber}';
    if (_storeKey == key) return;
    _checkingStore = true;
    final listed = await const StoreReleaseCheck().isListed(
      ios: ios,
      latestVersion: version,
      countryCode: country,
    );
    if (!mounted) return;
    setState(() {
      _storeKey = key;
      _storeListsVersion = listed;
      _checkingStore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.bypassGate || AppConfig.variant.isWebAdmin) {
      return widget.child;
    }

    final appState = context.read<AppState>();

    return StreamBuilder<AppRemoteConfig>(
      stream: appState.appConfigService.watchConfig(),
      builder: (context, configSnapshot) {
        final config = configSnapshot.data ?? AppRemoteConfig.defaults;
        return StreamBuilder<AppUser?>(
          stream: appState.authService.watchCurrentProfile(),
          builder: (context, profileSnapshot) {
            final profile = profileSnapshot.data;
            if (_isAdminBypass(profile)) return widget.child;
            if (config.maintenanceMode) {
              final isAr = Localizations.localeOf(context).languageCode == 'ar';
              final message = config.maintenanceMessageFor(isAr ? 'ar' : 'en');
              return _MaintenanceScreen(
                message: message.isEmpty
                    ? (isAr
                        ? 'التطبيق تحت الصيانة. يرجى المحاولة لاحقاً.'
                        : 'The app is under maintenance. Please try again later.')
                    : message,
              );
            }
            return StreamBuilder<Ride?>(
              stream: _activeRide(appState, profile),
              builder: (context, rideSnapshot) {
                final decision = decideAppUpdate(
                  config: config,
                  ios: !kIsWeb && Platform.isIOS,
                  currentBuild: _currentBuildNumber(),
                  tripActive: _tripActive(rideSnapshot.data),
                  storeListsVersion: _storeListsVersion,
                );
                if (decision.prompt != AppUpdatePrompt.none && _storeKey == null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) unawaited(_checkStore(config));
                  });
                }
                if (decision.prompt == AppUpdatePrompt.mandatory) {
                  return _MandatoryUpdateScreen(decision: decision);
                }
                return Stack(
                  children: [
                    widget.child,
                    if (decision.prompt == AppUpdatePrompt.optional &&
                        !_optionalDismissed)
                      _OptionalUpdateBanner(
                        decision: decision,
                        onDismiss: () => setState(() => _optionalDismissed = true),
                      ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MandatoryUpdateScreen extends StatelessWidget {
  const _MandatoryUpdateScreen({required this.decision});

  final AppUpdateDecision decision;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.system_update, size: 72),
                const SizedBox(height: 24),
                Text(
                  isAr ? decision.titleAr : decision.titleEn,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 12),
                Text(
                  isAr ? decision.bodyAr : decision.bodyEn,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 28),
                if (decision.storeUrl.isNotEmpty)
                  FilledButton(
                    onPressed: () => openLegalDocumentUrl(decision.storeUrl),
                    child: Text(isAr ? 'تحديث الآن' : 'Update now'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionalUpdateBanner extends StatelessWidget {
  const _OptionalUpdateBanner({
    required this.decision,
    required this.onDismiss,
  });

  final AppUpdateDecision decision;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: const Color(0xFF0E8C7B),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isAr ? decision.bodyAr : decision.bodyEn,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (decision.storeUrl.isNotEmpty)
                  TextButton(
                    onPressed: () => openLegalDocumentUrl(decision.storeUrl),
                    child: Text(
                      isAr ? 'تحديث' : 'Update',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                IconButton(
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MaintenanceScreen extends StatelessWidget {
  const _MaintenanceScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.build_circle_outlined, size: 72),
                const SizedBox(height: 24),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
