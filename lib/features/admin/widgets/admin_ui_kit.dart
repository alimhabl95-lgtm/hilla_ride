import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Shared Stage C admin primitives — compact, theme-aware, RTL-safe.
class AdminUi {
  AdminUi._();

  static Color surface(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark ? AdminChrome.cardBgDark : AdminChrome.cardBg;
  }

  static Color pageBg(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark ? AdminChrome.contentBgDark : AdminChrome.contentBg;
  }

  static Color border(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark ? AdminChrome.cardBorderDark : AdminChrome.cardBorder;
  }

  static void snack(
    BuildContext context,
    String message, {
    bool error = false,
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AdminChrome.danger : AdminChrome.brandNavy,
      ),
    );
  }

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String body,
    String confirmLabel = 'Confirm',
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: AdminChrome.danger)
                : null,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }
}

class AdminBusyBody extends StatelessWidget {
  const AdminBusyBody({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          if (label != null) ...[
            const SizedBox(height: 12),
            Text(label!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

class AdminEmptyBody extends StatelessWidget {
  const AdminEmptyBody({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.inbox_outlined,
  });

  final String title;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: AdminChrome.sidebarMuted),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AdminChrome.sidebarMuted,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AdminErrorBody extends StatelessWidget {
  const AdminErrorBody({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AdminChrome.danger, size: 36),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}

class AdminStatusChip extends StatelessWidget {
  const AdminStatusChip({
    super.key,
    required this.label,
    this.tone = AdminStatusTone.neutral,
  });

  final String label;
  final AdminStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      AdminStatusTone.success => AdminChrome.success,
      AdminStatusTone.danger => AdminChrome.danger,
      AdminStatusTone.warning => AdminChrome.warning,
      AdminStatusTone.info => AdminChrome.info,
      AdminStatusTone.neutral => AdminChrome.sidebarMuted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

enum AdminStatusTone { success, danger, warning, info, neutral }

class AdminToolbar extends StatelessWidget {
  const AdminToolbar({
    super.key,
    required this.title,
    this.subtitle,
    this.count,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final int? count;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AdminUi.surface(context),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AdminUi.border(context))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                      if (count != null) ...[
                        const SizedBox(width: 8),
                        AdminStatusChip(
                          label: '$count',
                          tone: AdminStatusTone.info,
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AdminChrome.sidebarMuted,
                            fontSize: 11,
                          ),
                    ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class AdminCopyButton extends StatelessWidget {
  const AdminCopyButton({super.key, required this.value, this.tooltip});

  final String value;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return IconButton(
      tooltip: tooltip ?? 'Copy',
      iconSize: 18,
      visualDensity: VisualDensity.compact,
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: value));
        if (context.mounted) {
          AdminUi.snack(context, tooltip ?? 'Copied');
        }
      },
      icon: const Icon(Icons.copy_rounded),
    );
  }
}

/// Compact data table wrapper with sticky header styling and denser rows.
class AdminDataPane extends StatelessWidget {
  const AdminDataPane({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AdminUi.pageBg(context),
      child: Padding(padding: padding, child: child),
    );
  }
}

class AdminSideDrawerScaffold extends StatelessWidget {
  const AdminSideDrawerScaffold({
    super.key,
    required this.title,
    required this.child,
    this.width = 420,
    this.actions = const [],
  });

  final String title;
  final Widget child;
  final double width;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.sizeOf(context).width;
    return Drawer(
      width: maxW < width + 40 ? maxW * 0.92 : width,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...actions,
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
