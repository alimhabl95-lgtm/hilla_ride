import 'package:flutter/foundation.dart';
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

  /// Tallest bottom system obstruction, in logical pixels.
  ///
  /// Android 3-button navigation is commonly 48. A shorter reported inset
  /// still leaves a button partly under the bar, so phones use that as a floor.
  static const double mobileBottomFloor = 48;

  /// Home-indicator / nav-bar inset only. Never includes the keyboard.
  ///
  /// The scaffold does not reserve [MediaQueryData.padding] when
  /// [Scaffold.resizeToAvoidBottomInset] is set, so a bottom action has to
  /// pad itself. A small [MediaQueryData.viewInsets] is not treated as the
  /// keyboard: some phones report the navigation bar there.
  static double systemBar(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.viewInsets.bottom > 100) return 0;
    final padding = media.padding.bottom;
    final view = media.viewPadding.bottom;
    final gesture = media.systemGestureInsets.bottom;
    var inset = padding;
    if (view > inset) inset = view;
    if (gesture > inset) inset = gesture;
    final mobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (mobile && inset < mobileBottomFloor) return mobileBottomFloor;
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
