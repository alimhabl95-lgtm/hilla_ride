import 'package:flutter/widgets.dart';

/// Space that keeps a bottom action above the system navigation bar,
/// the iOS home indicator, or the keyboard.
///
/// Uses the inset the current route has not already consumed. When the
/// scaffold has already lifted the body for the keyboard, this adds nothing.
class SystemNavigationPadding extends StatelessWidget {
  const SystemNavigationPadding({super.key, required this.child});

  final Widget child;

  static double inset(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.viewInsets.bottom > 0) return media.viewInsets.bottom;
    return systemBar(context);
  }

  /// Home-indicator / nav-bar inset only. Never includes the keyboard.
  ///
  /// Uses the tallest of the padding, view padding, and gesture insets so a
  /// short reported value cannot leave a button under gesture navigation,
  /// three-button navigation, or the iOS home indicator. When padding was
  /// cleared, the full view padding is still used for an edge-to-edge body.
  static double systemBar(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.viewInsets.bottom > 0) return 0;
    final padding = media.padding.bottom;
    final view = media.viewPadding.bottom;
    final gesture = media.systemGestureInsets.bottom;
    if (padding <= 0) {
      return view > gesture ? view : gesture;
    }
    var inset = padding;
    if (view > inset) inset = view;
    if (gesture > inset) inset = gesture;
    return inset;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: inset(context)),
      child: child,
    );
  }
}
