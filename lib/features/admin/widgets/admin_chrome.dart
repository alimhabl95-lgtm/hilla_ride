import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';

/// Admin console visual tokens (mockup-aligned).
class AdminChrome {
  AdminChrome._();

  static const Color sidebarBg = Color(0xFF101828);
  static const Color sidebarAccent = Color(0xFFF2C14B);
  static const Color sidebarItem = Color(0xFF1D2939);
  static const Color sidebarText = Color(0xFFF8FAFC);
  static const Color sidebarMuted = Color(0xFF98A2B3);
  static const Color contentBg = Color(0xFFF2F4F7);
  static const Color cardBorder = Color(0xFFE4E7EC);
  static const Color teal = Color(0xFF0D9488);
  static const Color preview = Color(0xFF0E8C7B);
  static const Color label = Color(0xFF475467);
  static const Color inputBorder = Color(0xFFD0D5DD);
  static const Color muted = Color(0xFF667085);
  static const LinearGradient sidebarGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF101828), Color(0xFF101828)],
  );

  static InputDecoration field(String labelText) {
    return InputDecoration(
      labelText: labelText,
      labelStyle: const TextStyle(fontSize: 13, color: label),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: inputBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: teal, width: 1.5),
      ),
    );
  }
  static const Color danger = Color(0xFFDC2626);
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFF59E0B);
  static const Color info = Color(0xFF2563EB);

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: AppBrandAssets.brandNavy.withValues(alpha: 0.06),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
}

class AdminSurfaceCard extends StatelessWidget {
  const AdminSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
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
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AdminChrome.cardBorder),
        boxShadow: AdminChrome.cardShadow,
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
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppBrandAssets.brandNavy,
                          ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 12),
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
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppBrandAssets.brandMuted,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppBrandAssets.brandNavy,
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
      borderRadius: BorderRadius.circular(16),
      child: tile,
    );
  }
}

class AdminGuideNote extends StatelessWidget {
  const AdminGuideNote({
    super.key,
    required this.text,
    this.tone = AdminGuideNoteTone.info,
  });

  final String text;
  final AdminGuideNoteTone tone;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg) = switch (tone) {
      AdminGuideNoteTone.warn => (
          const Color(0xFFFFF7ED),
          const Color(0xFFFDBA74),
          const Color(0xFF9A3412),
        ),
      AdminGuideNoteTone.caution => (
          const Color(0xFFFEF3C7),
          const Color(0xFFF59E0B),
          const Color(0xFF92400E),
        ),
      AdminGuideNoteTone.ok => (
          const Color(0xFFECFDF3),
          const Color(0xFF16A34A),
          const Color(0xFF166534),
        ),
      AdminGuideNoteTone.info => (
          Colors.white,
          AdminChrome.cardBorder,
          const Color(0xFF344054),
        ),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, height: 1.5, color: fg),
      ),
    );
  }
}

enum AdminGuideNoteTone { info, warn, caution, ok }

class AdminGuideChip extends StatelessWidget {
  const AdminGuideChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFECFDF3) : AdminChrome.contentBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? AdminChrome.success : AdminChrome.cardBorder,
        ),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13)),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: child,
    );
  }
}

class AdminPageScaffold extends StatelessWidget {
  const AdminPageScaffold({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AdminChrome.contentBg,
      child: child is ScrollView
          ? child
          : SingleChildScrollView(
              padding: padding,
              child: child,
            ),
    );
  }
}
