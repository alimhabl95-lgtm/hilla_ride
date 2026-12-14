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
