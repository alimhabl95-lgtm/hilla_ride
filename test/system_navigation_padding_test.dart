import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/widgets/system_navigation_padding.dart';
import 'package:hilla_ride/features/customer/widgets/pin_picker_keyboard_body.dart';

void main() {
  testWidgets('uses the taller nav inset and ignores the keyboard', (tester) async {
    late double gestureBar;
    late double keyboardBar;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 24),
            viewPadding: EdgeInsets.only(bottom: 48),
            systemGestureInsets: EdgeInsets.only(bottom: 48),
          ),
          child: Builder(
            builder: (context) {
              gestureBar = SystemNavigationPadding.systemBar(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 48),
            viewPadding: EdgeInsets.only(bottom: 48),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: Builder(
            builder: (context) {
              keyboardBar = SystemNavigationPadding.systemBar(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(gestureBar, 48);
    expect(keyboardBar, 0);
  });

  testWidgets('a short reported inset still clears a navigation bar', (tester) async {
    late double shortBar;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 16),
            viewPadding: EdgeInsets.only(bottom: 16),
            systemGestureInsets: EdgeInsets.only(bottom: 16),
            viewInsets: EdgeInsets.only(bottom: 24),
          ),
          child: Builder(
            builder: (context) {
              shortBar = SystemNavigationPadding.systemBar(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(shortBar, SystemNavigationPadding.mobileBottomFloor);
    expect(PinPickerKeyboardBody.isKeyboardOpen(24), isFalse);
    expect(PinPickerKeyboardBody.isKeyboardOpen(320), isTrue);
  });

  testWidgets('pinned confirm button stays on a short screen with large text', (tester) async {
    const navBar = 48.0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 16),
            viewPadding: EdgeInsets.only(bottom: 16),
            size: Size(360, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            appBar: AppBar(title: const Text('Pickup')),
            body: const ColoredBox(color: Colors.green),
            bottomNavigationBar: Builder(
              builder: (context) {
                final bar = SystemNavigationPadding.systemBar(context);
                return Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + bar),
                  child: const FilledButton(
                    key: Key('pin-picker-confirm-button'),
                    onPressed: null,
                    child: Text('تأكيد نقطة الانطلاق في شارع طويل جدا'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    final button = tester.getRect(find.byKey(const Key('pin-picker-confirm-button')));
    final screen = tester.getSize(find.byType(Scaffold));
    expect(button.top, greaterThanOrEqualTo(0));
    expect(button.bottom, lessThanOrEqualTo(screen.height - navBar));
    expect(button.height, greaterThan(0));
  });

  testWidgets('confirm button stays above a simulated system bar', (tester) async {
    const navBar = 48.0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: navBar),
            viewPadding: EdgeInsets.only(bottom: navBar),
            size: Size(400, 800),
          ),
          child: Scaffold(
            body: Builder(
              builder: (context) {
                final bar = SystemNavigationPadding.systemBar(context);
                return PinPickerKeyboardBody(
                  keyboardOpen: false,
                  searchPanel: const SizedBox.shrink(),
                  mapStack: const ColoredBox(color: Colors.green),
                  confirmPanel: Padding(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bar),
                    child: const FilledButton(
                      key: Key('pin-picker-confirm-button'),
                      onPressed: null,
                      child: Text('Confirm pickup'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    final button = tester.getRect(find.byKey(const Key('pin-picker-confirm-button')));
    final screen = tester.getSize(find.byType(Scaffold));
    expect(button.bottom, lessThanOrEqualTo(screen.height - navBar));
  });
}
