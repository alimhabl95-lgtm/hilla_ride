import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/features/customer/widgets/pin_picker_keyboard_body.dart';

void main() {
  testWidgets('keeps search and results above the keyboard', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 320)),
          child: Scaffold(
            resizeToAvoidBottomInset: true,
            body: PinPickerKeyboardBody(
              keyboardOpen: true,
              searchPanel: Column(
                children: [
                  const TextField(key: Key('pin-picker-search-field')),
                  Expanded(
                    child: ListView(
                      key: const Key('pin-picker-search-results'),
                      children: const [ListTile(title: Text('Place A'))],
                    ),
                  ),
                ],
              ),
              mapStack: const ColoredBox(
                key: Key('pin-picker-map'),
                color: Colors.green,
              ),
              confirmPanel: const SizedBox(
                key: Key('pin-picker-confirm-panel'),
                height: 176,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('pin-picker-search-field')), findsOneWidget);
    expect(find.byKey(const Key('pin-picker-search-results')), findsOneWidget);
    expect(find.byKey(const Key('pin-picker-map')), findsNothing);
    expect(find.byKey(const Key('pin-picker-confirm-panel')), findsNothing);
    expect(PinPickerKeyboardBody.isKeyboardOpen(320), isTrue);
  });

  testWidgets('restores the map and confirm panel when the keyboard closes',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(viewInsets: EdgeInsets.zero),
          child: Scaffold(
            body: PinPickerKeyboardBody(
              keyboardOpen: false,
              searchPanel: TextField(key: Key('pin-picker-search-field')),
              mapStack: ColoredBox(
                key: Key('pin-picker-map'),
                color: Colors.green,
                child: TextField(key: Key('pin-picker-search-on-map')),
              ),
              confirmPanel: SizedBox(
                key: Key('pin-picker-confirm-panel'),
                height: 176,
                child: Text('Confirm'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('pin-picker-map')), findsOneWidget);
    expect(find.byKey(const Key('pin-picker-search-on-map')), findsOneWidget);
    expect(find.byKey(const Key('pin-picker-confirm-panel')), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
    expect(PinPickerKeyboardBody.isKeyboardOpen(0), isFalse);
  });
}
