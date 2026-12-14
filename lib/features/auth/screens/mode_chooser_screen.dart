import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_mode_provider.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/widgets/animated_tuk_tuk.dart';
import 'package:hilla_ride/features/auth/screens/customer_phone_screen.dart';
import 'package:hilla_ride/features/shared/screens/help_support_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class ModeChooserScreen extends StatelessWidget {
  const ModeChooserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF7FBFF),
      child: Stack(
        children: const [
          Positioned.fill(child: _WelcomeBackdrop()),
          _WelcomeBody(),
        ],
      ),
    );
  }
}

class _WelcomeBody extends StatelessWidget {
  const _WelcomeBody();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _LanguagePill(isAr: isAr, l10n: l10n),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          const _OfficialLogo(),
                          const SizedBox(height: 8),
                          const Text(
                            'Hello Tuk-Tuk',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1B2430),
                              height: 1.05,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const CustomPaint(
                            size: Size(132, 10),
                            painter: _TitleSwooshPainter(),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isAr
                                ? 'تنقل بسهولة وأمان داخل مدينتك'
                                : 'Travel easily and safely in your city',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _WelcomeCard(
                            title: isAr ? 'احجز مشوار' : 'Book a ride',
                            subtitle: isAr
                                ? 'خاص بالزبائن — اطلب تكتك الآن'
                                : 'For customers — request a tuk-tuk now',
                            accent: const Color(0xFFF28A1A),
                            border: const Color(0xFFF28A1A),
                            wash: const Color(0xFFF28A1A),
                            filled: true,
                            icon: const TukTukTileIcon(
                              size: 34,
                              accentColor: Color(0xFF0E948C),
                            ),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const CustomerPhoneScreen(),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          _WelcomeCard(
                            title: isAr ? 'حساب الكابتن' : 'Captain account',
                            subtitle: isAr
                                ? 'عندك تكتك؟ انضم إلى كباتن هلو تكتك'
                                : 'Have a tuk-tuk? Join the Hello Tuk-Tuk captains',
                            accent: const Color(0xFF1FBF73),
                            border: const Color(0xFFC9EBD9),
                            wash: const Color(0xFFF3FBF7),
                            icon: const Icon(
                              Icons.person,
                              color: Colors.white,
                              size: 28,
                            ),
                            iconBackground: const Color(0xFF1FBF73),
                            onTap: () => _select(context, UserRole.driver),
                          ),
                          const SizedBox(height: 10),
                          _WelcomeCard(
                            title: isAr ? 'تواصل مع الدعم' : 'Contact support',
                            subtitle: isAr
                                ? 'نحن هنا لمساعدتك'
                                : 'We are here to help you',
                            accent: const Color(0xFF3B82F6),
                            border: const Color(0xFFD7E4F8),
                            wash: const Color(0xFFF4F8FF),
                            icon: const Icon(
                              Icons.support_agent,
                              color: Colors.white,
                              size: 28,
                            ),
                            iconBackground: const Color(0xFF3B82F6),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const HelpSupportScreen(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _select(BuildContext context, UserRole mode) {
    context.read<AppModeProvider>().selectMode(mode);
  }
}

class _OfficialLogo extends StatelessWidget {
  const _OfficialLogo();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 128,
      child: Image.asset(
        AppBrandAssets.logo,
        width: 168,
        height: 120,
        fit: BoxFit.contain,
      ),
    );
  }
}

class _LanguagePill extends StatelessWidget {
  const _LanguagePill({required this.isAr, required this.l10n});

  final bool isAr;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Locale>(
      tooltip: isAr ? 'اللغة' : 'Language',
      onSelected: context.read<LocaleProvider>().setLocale,
      offset: const Offset(0, 46),
      itemBuilder: (context) => [
        PopupMenuItem(value: const Locale('ar'), child: Text(l10n.arabic)),
        PopupMenuItem(value: const Locale('en'), child: Text(l10n.english)),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFE6EAF0)),
          boxShadow: [
            BoxShadow(
              color: AppBrandAssets.brandNavy.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.language, size: 18, color: Color(0xFF1B2430)),
            const SizedBox(width: 6),
            Text(
              isAr ? 'العربية' : 'English',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF1B2430),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.keyboard_arrow_down,
              size: 18,
              color: Color(0xFF1B2430),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.border,
    required this.wash,
    required this.icon,
    required this.onTap,
    this.iconBackground,
    this.filled = false,
  });

  final String title;
  final String subtitle;
  final Color accent;
  final Color border;
  final Color wash;
  final Widget icon;
  final Color? iconBackground;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final forward = Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left
        : Icons.chevron_right;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          decoration: BoxDecoration(
            color: filled ? accent : wash,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: border, width: 1.4),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iconBackground ?? Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: icon,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: filled ? Colors.white : const Color(0xFF1B2430),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: filled ? Colors.white : const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(forward, color: filled ? Colors.white : accent, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeBackdrop extends StatelessWidget {
  const _WelcomeBackdrop();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(painter: _SkylinePainter());
  }
}

class _SkylinePainter extends CustomPainter {
  const _SkylinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFF7EE), Color(0xFFF7FBFF), Color(0xFFF3FBF7)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    final peach = Paint()..color = const Color(0xFFF8E2C8);
    final mint = Paint()..color = const Color(0xFFD7F3E4);
    _buildings(canvas, size, 18, peach, 0.34);
    _buildings(canvas, size, size.height - 78, mint, 0.22);

    final road = Paint()
      ..color = const Color(0xFFF6C98A).withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(-10, 168)
      ..quadraticBezierTo(size.width * 0.45, 210, size.width + 10, 150);
    canvas.drawPath(path, road);
  }

  void _buildings(
    Canvas canvas,
    Size size,
    double baseline,
    Paint paint,
    double heightFactor,
  ) {
    final widths = [28.0, 18.0, 36.0, 16.0, 24.0, 40.0, 20.0, 30.0];
    var x = 8.0;
    var index = 0;
    while (x < size.width) {
      final width = widths[index % widths.length];
      final height = 28 + (index % 4) * 14 * heightFactor * 4;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, baseline - height, width, height),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, paint);
      if (index % 3 == 0) {
        canvas.drawCircle(
          Offset(x + width / 2, baseline - height - 10),
          7,
          paint,
        );
      }
      x += width + 14;
      index++;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TitleSwooshPainter extends CustomPainter {
  const _TitleSwooshPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFF28A1A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(4, size.height * 0.35)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height,
        size.width - 2,
        size.height * 0.2,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
