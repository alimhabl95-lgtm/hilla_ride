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
  static double systemBar(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.padding.bottom > 0) return media.padding.bottom;
    return media.viewPadding.bottom;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: inset(context)),
      child: child,
    );
  }
}
