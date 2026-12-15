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
    this.width = 250,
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
            padding: EdgeInsets.fromLTRB(collapsed ? 12 : 12, 16, collapsed ? 12 : 12, 18),
            child: collapsed
                ? const Icon(Icons.two_wheeler, color: AdminChrome.sidebarAccent, size: 28)
                : const Text(
                    'Hello Tuk-Tuk Admin',
                    style: TextStyle(
                      color: AdminChrome.sidebarAccent,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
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
                        items[i].groupTitle(isAr),
                        style: const TextStyle(
                          color: AdminChrome.sidebarMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 2.1,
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
    final bg = selected ? AdminChrome.sidebarItem : Colors.transparent;
    final fg = selected ? AdminChrome.sidebarAccent : AdminChrome.sidebarMuted;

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
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 12 : 8,
                vertical: 6,
              ),
              child: collapsed ? Center(child: child) : child,
            ),
          ),
        ),
      ),
    );
  }
}