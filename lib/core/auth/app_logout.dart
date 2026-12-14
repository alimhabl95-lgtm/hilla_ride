import 'package:flutter/material.dart';
import 'package:hilla_ride/core/navigation/app_navigator.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:provider/provider.dart';

/// Clears Firebase auth, saved role mode, and returns to the signed-out root.
Future<void> logoutFromApp(BuildContext context) async {
  final app = context.read<AppState>();
  await app.authService.signOut();
  if (!context.mounted) return;
  await context.read<AppModeProvider>().clearMode();
  final navigator = appRootNavigatorKey.currentState;
  if (navigator != null && navigator.mounted) {
    navigator.popUntil((route) => route.isFirst);
  }
}