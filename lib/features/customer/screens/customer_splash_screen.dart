import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/widgets/animated_tuk_tuk.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

class WelcomeSplashGate extends StatefulWidget {
  const WelcomeSplashGate({super.key, required this.child});

  final Widget child;

  static bool isShowing(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WelcomeIntro>()?.showing ??
      false;

  @override
  State<WelcomeSplashGate> createState() => _WelcomeSplashGateState();
}

class _WelcomeSplashGateState extends State<WelcomeSplashGate> {
  var _showSplash = true;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _showSplash,
          child: ExcludeSemantics(
            excluding: _showSplash,
            child: IgnorePointer(
              ignoring: _showSplash,
              child: _WelcomeIntro(showing: _showSplash, child: widget.child),
            ),
          ),
        ),
        if (_showSplash)
          CustomerSplashScreen(
            onFinished: () => setState(() => _showSplash = false),
          ),
      ],
    );
  }
}

class _WelcomeIntro extends InheritedWidget {
  const _WelcomeIntro({required this.showing, required super.child});

  final bool showing;

  @override
  bool updateShouldNotify(_WelcomeIntro oldWidget) =>
      oldWidget.showing != showing;
}

/// Matches the intro's last frame so slow startup never cuts to a blank frame.
class StartupSurface extends StatelessWidget {
  const StartupSurface({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _StartupArtwork(progress: 1, textProgress: 1),
          if (retry != null)
            SafeArea(
              child: Align(
                alignment: const Alignment(0, -0.5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.authNetworkError, textAlign: TextAlign.center),
                      TextButton(onPressed: retry, child: Text(l10n.retry)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CustomerSplashScreen extends StatefulWidget {
  const CustomerSplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<CustomerSplashScreen> createState() => _CustomerSplashScreenState();
}

class _CustomerSplashScreenState extends State<CustomerSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _driveAnimation;
  late final Animation<double> _textAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );

    _driveAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.05, 0.82, curve: Curves.easeInOutCubic),
    );

    _textAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.45, 0.78, curve: Curves.easeOutCubic),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onFinished();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => _StartupArtwork(
        progress: _driveAnimation.value,
        textProgress: _textAnimation.value,
        animationTime: _controller.value * 3.4,
      ),
    );
  }
}

class _StartupArtwork extends StatelessWidget {
  const _StartupArtwork({
    required this.progress,
    required this.textProgress,
    this.animationTime = 3.4,
  });

  final double progress;
  final double textProgress;
  final double animationTime;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final l10n = AppLocalizations.of(context)!;
    final vehicleWidth = size.width * 0.44;
    final startX = -vehicleWidth * 1.1;
    final endX = size.width * 0.5 - vehicleWidth * 0.5;
    final vehicleX = startX + (endX - startX) * progress;

    return ColoredBox(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _SplashBackground(),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: size.height * 0.3,
            child: CustomPaint(
              painter: _RoadPainter(roadOffset: progress * size.width * 1.6),
              size: Size(size.width, size.height * 0.3),
            ),
          ),
          Positioned(
            left: vehicleX,
            bottom: size.height * 0.23,
            child: AnimatedTukTuk(
              width: vehicleWidth,
              animationTime: animationTime,
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: size.height * 0.08,
            child: Opacity(
              opacity: textProgress,
              child: Transform.translate(
                offset: Offset(0, (1 - textProgress) * 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.welcomeMessage,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: AppBrandAssets.brandNavy,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.appTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppBrandAssets.brandTealDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashBackground extends StatelessWidget {
  const _SplashBackground();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _DiagonalBrandPainter(), size: Size.infinite);
  }
}

class _DiagonalBrandPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()
      ..color = AppBrandAssets.brandGold.withValues(alpha: 0.14);
    final teal = Paint()
      ..color = AppBrandAssets.brandTeal.withValues(alpha: 0.1);

    final goldPath = Path()
      ..moveTo(0, size.height * 0.52)
      ..lineTo(size.width, size.height * 0.34)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(goldPath, gold);

    final tealPath = Path()
      ..moveTo(0, size.height * 0.7)
      ..lineTo(size.width, size.height * 0.56)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(tealPath, teal);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RoadPainter extends CustomPainter {
  _RoadPainter({required this.roadOffset});

  final double roadOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final surfacePaint = Paint()..color = AppBrandAssets.brandSurface;
    canvas.drawRect(Offset.zero & size, surfacePaint);

    final edgePaint = Paint()
      ..color = AppBrandAssets.brandTeal.withValues(alpha: 0.22)
      ..strokeWidth = 2;

    canvas.drawLine(
      Offset(0, size.height * 0.08),
      Offset(size.width, size.height * 0.08),
      edgePaint,
    );

    final dashPaint = Paint()
      ..color = AppBrandAssets.brandTeal.withValues(alpha: 0.45)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    const dashWidth = 22.0;
    const dashGap = 16.0;
    final y = size.height * 0.42;
    var x = -(roadOffset % (dashWidth + dashGap));

    while (x < size.width + dashWidth) {
      canvas.drawLine(Offset(x, y), Offset(x + dashWidth, y), dashPaint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _RoadPainter oldDelegate) {
    return oldDelegate.roadOffset != roadOffset;
  }
}

class AppLogoBadge extends StatelessWidget {
  const AppLogoBadge({super.key, this.size = 96, this.borderRadius = 20});

  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.asset(
        AppBrandAssets.logo,
        width: size,
        height: size,
        fit: BoxFit.cover,
      ),
    );
  }
}
