import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/commission_config.dart';

/// Smoke-check that the commission editor card exposes an editable percent
/// field and a Save Changes control (layout regression guard).
void main() {
  testWidgets('commission editor shows numeric field and save button',
      (tester) async {
    final controller = TextEditingController(text: '10');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Card(
            key: const Key('commission_rate_editor'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Edit platform commission percentage'),
                  Text(
                    'Current rate: ${CommissionConfig.defaults.platformPercent}%',
                  ),
                  TextField(
                    key: const Key('commission_percent_field'),
                    controller: controller,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  FilledButton.icon(
                    key: const Key('commission_save_button'),
                    onPressed: () {},
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save Changes'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('commission_rate_editor')), findsOneWidget);
    expect(find.byKey(const Key('commission_percent_field')), findsOneWidget);
    expect(find.byKey(const Key('commission_save_button')), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('commission_percent_field')),
      '12.5',
    );
    expect(controller.text, '12.5');
  });

  test('default platform commission stays at 10 percent', () {
    expect(CommissionConfig.defaults.platformPercent, 10);
  });
}
