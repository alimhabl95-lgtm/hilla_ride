import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

class AdminMainSideNav extends StatelessWidget {
  const AdminMainSideNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.collapsed = false,
    this.onToggleCollapse,
    this.width = 280,
  });

  final List<AdminMainNav> items;
  final AdminMainNav selected;
  final ValueChanged<AdminMainNav> onSelected;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;
  final double width;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: collapsed ? 72 : width,
      decoration: const BoxDecoration(gradient: AdminChrome.sidebarGradient),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(collapsed ? 12 : 20, 24, collapsed ? 12 : 20, 16),
            child: collapsed
                ? const Icon(Icons.two_wheeler, color: Colors.white, size: 28)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'هلو تك تك' : 'Hello Tuk-Tuk',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                        ),
                      ),
                      Text(
                        isAr ? 'إدارة التوصيل' : 'Ride operations',
                        style: const TextStyle(
                          color: AdminChrome.sidebarMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1, color: Color(0x33FFFFFF)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (!collapsed &&
                      (i == 0 || items[i].groupId() != items[i - 1].groupId()))
                    Padding(
                      padding: EdgeInsets.fromLTRB(8, i == 0 ? 4 : 14, 8, 6),
                      child: Text(
                        items[i].groupTitle(isAr).toUpperCase(),
                        style: const TextStyle(
                          color: AdminChrome.sidebarMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  _NavTile(
                    item: items[i],
                    isAr: isAr,
                    selected: items[i] == selected,
                    collapsed: collapsed,
                    onTap: () => onSelected(items[i]),
                  ),
                ],
              ],
            ),
          ),
          if (onToggleCollapse != null)
            TextButton(
              onPressed: onToggleCollapse,
              child: Text(
                collapsed ? (isAr ? '▼' : '▼') : (isAr ? 'طي القائمة' : 'Collapse'),
                style: const TextStyle(color: AdminChrome.sidebarMuted, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.isAr,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final AdminMainNav item;
  final bool isAr;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = item.title(isAr);
    final bg = selected ? const Color(0xFF243044) : Colors.transparent;
    final fg = selected ? AdminChrome.sidebarAccent : AdminChrome.sidebarText;

    final child = collapsed
        ? Icon(item.icon, color: fg, size: 22)
        : Row(
            children: [
              Icon(item.icon, color: fg, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: collapsed ? title : '',
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 12 : 14,
                vertical: 13,
              ),
              child: collapsed ? Center(child: child) : child,
            ),
          ),
        ),
      ),
    );
  }
}