import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/admin/widgets/admin_private_testing_page.dart';

Future<Map<String, dynamic>> _off() async {
  return {
    'enabled': false,
    'active': false,
    'remainingMs': 0,
  };
}

void main() {
  testWidgets('private testing is off until an administrator starts it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: AdminPrivateTestingPage(loadStatus: _off),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Private testing is off'), findsOneWidget);
    expect(find.text('Start a 2-hour session'), findsOneWidget);
    expect(find.text('Test customer phone'), findsOneWidget);
    expect(find.text('Test driver phone'), findsOneWidget);
    await expectLater(
      find.byType(AdminPrivateTestingPage),
      matchesGoldenFile('goldens/admin_private_testing_off.png'),
    );
  });

  testWidgets('an active session shows the remaining time and a stop button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: AdminPrivateTestingPage(
            loadStatus: () async => {
              'enabled': true,
              'active': true,
              'remainingMs': 2 * 60 * 60 * 1000,
              'customerPhone': '+9647700002151',
              'driverPhone': '+9647700002153',
              'customerName': 'Test Customer',
              'driverName': 'Test Driver',
            },
            saveStatus: ({
              required bool enabled,
              String? customerPhone,
              String? driverPhone,
            }) async {
              return {
                'enabled': enabled,
                'active': enabled,
                'remainingMs': 0,
              };
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Private testing session is active'), findsOneWidget);
    expect(find.text('Time remaining 02:00:00'), findsOneWidget);
    expect(find.text('Stop now'), findsOneWidget);
    expect(find.textContaining('7700002151'), findsOneWidget);
    await expectLater(
      find.byType(AdminPrivateTestingPage),
      matchesGoldenFile('goldens/admin_private_testing_active.png'),
    );

    await tester.tap(find.text('Stop now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Private testing is off'), findsOneWidget);
  });
}
