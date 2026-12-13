import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/features/auth/screens/login_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

Future<void> _pumpLogin(
  WidgetTester tester, {
  required UserRole mode,
  required Locale locale,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: LoginScreen(selectedMode: mode),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('Android customer login has no forgot-password button', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pumpLogin(
      tester,
      mode: UserRole.customer,
      locale: const Locale('en'),
    );

    expect(find.text('Forgot password?'), findsNothing);
    expect(find.text('Log in'), findsWidgets);
    expect(find.byType(TextField), findsNWidgets(2));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iOS driver login has no forgot-password button', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pumpLogin(
      tester,
      mode: UserRole.driver,
      locale: const Locale('ar'),
    );
    expect(find.text('نسيت كلمة المرور؟'), findsNothing);
    expect(find.text('تسجيل الدخول'), findsWidgets);
    debugDefaultTargetPlatformOverride = null;
  });
}
