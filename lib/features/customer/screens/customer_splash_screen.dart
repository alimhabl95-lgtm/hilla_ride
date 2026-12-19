import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

/// No animated intro gate — the tree loads immediately while [StartupSurface]
/// covers essential initialization (Firebase, auth, session, update policy).
class WelcomeSplashGate extends StatelessWidget {
  const WelcomeSplashGate({super.key, required this.child});

  final Widget child;

  static bool isShowing(BuildContext context) => false;

  @override
  Widget build(BuildContext context) => child;
}

/// Static brand startup frame (logo on white + diagonal accents).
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
          const _StaticBrandStartup(),
          if (retry != null)
            SafeArea(
              child: Align(
                alignment: const Alignment(0, 0.55),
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

class _StaticBrandStartup extends StatelessWidget {
  const _StaticBrandStartup();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final size = MediaQuery.sizeOf(context);
    final logoSize = size.width * 0.42;

    return ColoredBox(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _SplashBackground(),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppLogoBadge(size: logoSize.clamp(120.0, 200.0)),
                  const SizedBox(height: 20),
                  Text(
                    l10n.welcomeMessage,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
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
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}