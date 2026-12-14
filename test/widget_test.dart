import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/app.dart';
import 'package:hilla_ride/core/config/app_variant.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/auth/screens/mode_chooser_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('shows firebase setup when backend is not configured', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppModeProvider()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ],
        child: const HillaRideApp(
          variant: AppVariant.mobile,
          firebaseReady: false,
          firebaseError: 'test',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('flutterfire configure'), findsOneWidget);
  });

  testWidgets('welcome screen shows the three choices in Arabic', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppModeProvider()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ModeChooserScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Hello Tuk-Tuk'), findsOneWidget);
    expect(find.text('احجز مشوار'), findsOneWidget);
    expect(find.text('حساب الكابتن'), findsOneWidget);
    expect(find.text('خاص بالزبائن — اطلب تكتك الآن'), findsOneWidget);
    expect(find.text('تواصل مع الدعم'), findsOneWidget);
    expect(find.text('العربية'), findsOneWidget);
  });
}
