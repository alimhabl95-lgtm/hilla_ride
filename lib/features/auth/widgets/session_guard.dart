import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/customer/screens/customer_splash_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class SessionGuard extends StatefulWidget {
  const SessionGuard({super.key, required this.userId, required this.child});

  final String userId;
  final Widget child;

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<SessionGuard> {
  StreamSubscription<bool>? _subscription;
  var _validated = false;
  var _failed = false;
  var _revoked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  bool _isCurrent(AppState app) =>
      mounted && app.authService.currentUser?.uid == widget.userId;

  Future<void> _initialize() async {
    final app = context.read<AppState>();
    final uid = widget.userId;
    if (!_isCurrent(app)) return;
    try {
      final sessionService = app.sessionService;
      final valid = await sessionService.validateLocalSession(uid);
      if (!_isCurrent(app)) return;
      if (!valid) {
        await _forceSignOut(app);
        return;
      }

      _subscription = sessionService
          .watchRemoteSession(uid)
          .asyncMap((_) => sessionService.isSessionValid(uid))
          .listen(
            (valid) {
              if (!valid && _isCurrent(app) && !_revoked) {
                unawaited(_forceSignOut(app));
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (_isCurrent(app)) _validationFailed(error, stackTrace);
            },
          );
      setState(() => _validated = true);
    } catch (error, stackTrace) {
      if (_isCurrent(app)) _validationFailed(error, stackTrace);
    }
  }

  void _validationFailed(Object error, StackTrace stackTrace) {
    debugPrint('Session check failed: $error\n$stackTrace');
    unawaited(_subscription?.cancel());
    _subscription = null;
    setState(() {
      _validated = false;
      _failed = true;
    });
  }

  Future<void> _forceSignOut(AppState app) async {
    if (!_isCurrent(app)) return;
    if (!_revoked) {
      setState(() => _revoked = true);
      unawaited(_subscription?.cancel());
      _subscription = null;
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.accountLoggedInElsewhere)));
    }

    try {
      await app.authService.signOut();
    } catch (error, stackTrace) {
      if (_isCurrent(app)) _validationFailed(error, stackTrace);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    if (_revoked) {
      unawaited(_forceSignOut(context.read<AppState>()));
    } else {
      unawaited(_initialize());
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_validated || _revoked || WelcomeSplashGate.isShowing(context)) {
      return StartupSurface(onRetry: _failed ? _retry : null);
    }
    return widget.child;
  }
}
