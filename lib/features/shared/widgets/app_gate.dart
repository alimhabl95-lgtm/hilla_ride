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
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

class AppGate extends StatefulWidget {
  const AppGate({
    super.key,
    required this.child,
    this.bypassGate = false,
    this.profile,
    this.useSharedProfile = false,
    this.profilePending = false,
    this.waitForInitialPolicy = false,
    this.legacyProfileUid,
  });

  final Widget child;
  final bool bypassGate;
  final AppUser? profile;
  final bool useSharedProfile;
  final bool profilePending;
  final bool waitForInitialPolicy;
  final String? legacyProfileUid;

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> with WidgetsBindingObserver {
  PackageInfo? _packageInfo;
  var _packageFailed = false;
  Stream<AppRemoteConfig>? _configStream;
  AppRemoteConfig? _lastConfig;
  String? _legacyProfileUid;
  Stream<AppUser?>? _legacyProfileStream;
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
    if (!kIsWeb && !widget.bypassGate && !AppConfig.variant.isWebAdmin) {
      unawaited(_loadPackage());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!kIsWeb && state == AppLifecycleState.resumed) {
      _storeKey = null;
      unawaited(_loadPackage());
    }
  }

  Future<void> _loadPackage() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _packageInfo = info;
        _packageFailed = false;
      });
      unawaited(_rememberVersion(info));
    } catch (error, stackTrace) {
      debugPrint('Package info failed: $error\n$stackTrace');
      if (mounted) setState(() => _packageFailed = true);
    }
  }

  Future<void> _rememberVersion(PackageInfo info) async {
    if (kIsWeb) return;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final payload = await appClientVersionPayload();
      if (payload.isEmpty || !mounted) return;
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
    return profile.role == UserRole.manager ||
        profile.role == UserRole.assistant;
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

  String _storeLookupKey(AppRemoteConfig config) {
    final ios = Platform.isIOS;
    final version = ios ? config.iosLatestVersion : config.androidLatestVersion;
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? 'IQ';
    return '$ios|$version|$country|${_packageInfo?.buildNumber}';
  }

  Future<void> _checkStore(AppRemoteConfig config) async {
    if (kIsWeb || _checkingStore) return;
    final key = _storeLookupKey(config);
    if (_storeKey == key) return;
    _checkingStore = true;
    final ios = Platform.isIOS;
    final listed = await const StoreReleaseCheck().isListed(
      ios: ios,
      latestVersion: ios
          ? config.iosLatestVersion
          : config.androidLatestVersion,
      countryCode:
          WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? 'IQ',
    );
    if (!mounted) return;
    setState(() {
      _storeKey = key;
      _storeListsVersion = listed;
      _checkingStore = false;
    });
  }

  Widget _applyPolicy(
    AppState state,
    AppRemoteConfig config,
    AppUser? profile,
  ) {
    if (_isAdminBypass(profile)) return widget.child;
    if (widget.waitForInitialPolicy && widget.profilePending) {
      return const StartupSurface();
    }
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
    if (widget.waitForInitialPolicy && _packageInfo == null) {
      return StartupSurface(
        onRetry: _packageFailed
            ? () {
                setState(() => _packageFailed = false);
                unawaited(_loadPackage());
              }
            : null,
      );
    }
    return StreamBuilder<Ride?>(
      key: ValueKey((profile?.uid, profile?.role)),
      stream: _activeRide(state, profile),
      builder: (context, rideSnapshot) {
        final lookupMatches = !kIsWeb && _storeKey == _storeLookupKey(config);
        final ios = !kIsWeb && Platform.isIOS;
        final build = _currentBuildNumber();
        final tripActive = _tripActive(rideSnapshot.data);
        final isDriver = profile?.role == UserRole.driver;
        var decision = isDriver
            ? decideDriverAppUpdate(
                config: config,
                ios: ios,
                currentBuild: build,
                tripActive: tripActive,
              )
            : AppUpdateDecision.none;
        if (!isDriver || decision.prompt == AppUpdatePrompt.none) {
          decision = decideAppUpdate(
            config: config,
            ios: ios,
            currentBuild: build,
            tripActive: tripActive,
            storeListsVersion: lookupMatches ? _storeListsVersion : null,
          );
        }
        if (decision.prompt != AppUpdatePrompt.none && !lookupMatches) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_checkStore(config));
          });
        }
        if (decision.prompt == AppUpdatePrompt.mandatory) {
          // The customer stream emits an initial null if there is no ride.
          // The driver stream is change-only, so waiting for it here could
          // hide the required-update screen indefinitely for idle drivers.
          if (widget.waitForInitialPolicy &&
              profile?.role == UserRole.customer &&
              rideSnapshot.connectionState == ConnectionState.waiting) {
            return const StartupSurface();
          }
          return _MandatoryUpdateScreen(decision: decision);
        }
        return Stack(
          fit: widget.useSharedProfile ? StackFit.expand : StackFit.loose,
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
  }

  @override
  Widget build(BuildContext context) {
    if (widget.bypassGate || AppConfig.variant.isWebAdmin) {
      return widget.child;
    }

    final appState = context.read<AppState>();

    return StreamBuilder<AppRemoteConfig>(
      stream: _configStream ??= appState.appConfigService.watchConfig(),
      builder: (context, configSnapshot) {
        _lastConfig = configSnapshot.data ?? _lastConfig;
        final config = _lastConfig;
        if (widget.waitForInitialPolicy && config == null) {
          return StartupSurface(
            onRetry:
                configSnapshot.hasError ||
                    configSnapshot.connectionState == ConnectionState.done
                ? () => setState(() => _configStream = null)
                : null,
          );
        }
        final policy = config ?? AppRemoteConfig.defaults;
        if (widget.useSharedProfile) {
          return _applyPolicy(appState, policy, widget.profile);
        }

        final uid = widget.legacyProfileUid;
        if (uid != _legacyProfileUid) {
          _legacyProfileUid = uid;
          _legacyProfileStream = uid == null
              ? null
              : appState.authService.watchUser(uid);
        }
        return StreamBuilder<AppUser?>(
          key: ValueKey(uid),
          stream: _legacyProfileStream,
          builder: (context, snapshot) =>
              _applyPolicy(appState, policy, snapshot.data),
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
