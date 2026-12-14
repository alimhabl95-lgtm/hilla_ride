import 'package:flutter/material.dart';

/// Hello Tuk-Tuk admin visual tokens (Stage B redesign).
class AdminChrome {
  AdminChrome._();

  static const Color brandOrange = Color(0xFFF97316);
  static const Color brandOrangeDark = Color(0xFFEA580C);
  static const Color brandNavy = Color(0xFF0F172A);
  static const Color sidebarBg = Color(0xFF1E293B);
  static const Color sidebarItemHover = Color(0xFF334155);
  static const Color sidebarText = Color(0xFFF8FAFC);
  static const Color sidebarMuted = Color(0xFF94A3B8);
  static const Color sidebarAccent = brandOrange;
  static const Color contentBg = Color(0xFFF5F7FA);
  static const Color contentBgDark = Color(0xFF0B1220);
  static const Color cardBg = Colors.white;
  static const Color cardBgDark = Color(0xFF1E293B);
  static const Color cardBorder = Color(0xFFE2E8F0);
  static const Color cardBorderDark = Color(0xFF334155);
  static const Color danger = Color(0xFFDC2626);
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF2563EB);

  static const LinearGradient sidebarGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
  );

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: brandNavy.withValues(alpha: 0.06),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  static ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: brandOrange,
      onPrimary: Colors.white,
      secondary: brandOrangeDark,
      onSecondary: Colors.white,
      error: danger,
      onError: Colors.white,
      surface: dark ? cardBgDark : cardBg,
      onSurface: dark ? const Color(0xFFF1F5F9) : brandNavy,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      visualDensity: VisualDensity.compact,
      scaffoldBackgroundColor: dark ? contentBgDark : contentBg,
      fontFamily: null,
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? cardBgDark : cardBg,
        foregroundColor: dark ? Colors.white : brandNavy,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: dark ? Colors.white : brandNavy,
          fontWeight: FontWeight.w800,
          fontSize: 16,
        ),
      ),
      cardTheme: CardThemeData(
        color: dark ? cardBgDark : cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: dark ? cardBorderDark : cardBorder),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        dataRowMinHeight: 36,
        dataRowMaxHeight: 44,
        headingRowHeight: 36,
        horizontalMargin: 12,
        columnSpacing: 16,
        headingRowColor: WidgetStatePropertyAll(
          dark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: brandOrange,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: brandNavy,
          minimumSize: const Size(0, 40),
          side: BorderSide(color: dark ? cardBorderDark : cardBorder),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: dark ? const Color(0xFF0F172A) : Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: dark ? cardBorderDark : cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: dark ? cardBorderDark : cardBorder),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      dividerColor: dark ? cardBorderDark : cardBorder,
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}

class AdminSurfaceCard extends StatelessWidget {
  const AdminSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.title,
    this.trailing,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final String? title;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: color ?? (dark ? AdminChrome.cardBgDark : AdminChrome.cardBg),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: dark ? AdminChrome.cardBorderDark : AdminChrome.cardBorder,
        ),
        boxShadow: dark ? null : AdminChrome.cardShadow,
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 10),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

class AdminKpiTile extends StatelessWidget {
  const AdminKpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.subtitle,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tile = AdminSurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AdminChrome.sidebarMuted,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return tile;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: tile,
    );
  }
}

/// Compact page header used by Stage B shell pages.
class AdminPageHeader extends StatelessWidget {
  const AdminPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AdminChrome.sidebarMuted,
                        ),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class AdminPageScaffold extends StatelessWidget {
  const AdminPageScaffold({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? AdminChrome.contentBgDark : AdminChrome.contentBg,
      child: child is ScrollView
          ? child
          : SingleChildScrollView(
              padding: padding,
              child: child,
            ),
    );
  }
}
