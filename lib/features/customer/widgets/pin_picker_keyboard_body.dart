import 'package:flutter/material.dart';

/// Pickup/destination pin picker layout that keeps search usable with the
/// keyboard open and restores the map when the keyboard closes.
class PinPickerKeyboardBody extends StatelessWidget {
  const PinPickerKeyboardBody({
    super.key,
    required this.keyboardOpen,
    required this.searchPanel,
    required this.mapStack,
    required this.confirmPanel,
  });

  final bool keyboardOpen;
  final Widget searchPanel;
  final Widget mapStack;
  final Widget confirmPanel;

  /// A navigation bar can show up as a short inset. Only a tall inset is the keyboard.
  static bool isKeyboardOpen(double viewInsetsBottom) => viewInsetsBottom > 100;

  @override
  Widget build(BuildContext context) {
    if (keyboardOpen) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: searchPanel),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: mapStack),
        confirmPanel,
      ],
    );
  }
}
