import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/features/auth/screens/login_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

Future<void> _pumpLogin(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LoginScreen(selectedMode: UserRole.customer),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('iOS login has no forgot password entry but keeps login', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pumpLogin(tester);

    expect(find.text('Forgot password?'), findsNothing);
    expect(find.text('Log in'), findsWidgets);
    expect(find.byType(TextField), findsNWidgets(2));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android login is unchanged', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pumpLogin(tester);

    expect(find.text('Forgot password?'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
