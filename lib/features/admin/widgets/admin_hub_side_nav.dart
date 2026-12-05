import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/features/admin/admin_hub_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Main sidebar: one entry per hub (text-first, minimal chrome).
class AdminHubSideNav extends StatelessWidget {
  const AdminHubSideNav({
    super.key,
    required this.sections,
    required this.selectedHub,
    required this.onSelected,
    this.collapsed = false,
    this.onToggleCollapse,
    this.width = 248,
  });

  final List<AdminHubSection> sections;
  final AdminHubId selectedHub;
  final ValueChanged<AdminHubId> onSelected;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;
  final double width;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: collapsed ? 64 : width,
      decoration: const BoxDecoration(gradient: AdminChrome.sidebarGradient),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(collapsed ? 10 : 18, 22, collapsed ? 10 : 18, 14),
            child: collapsed
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'لوحة الإدارة' : 'Admin console',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAr ? 'هلو تك تك' : 'Hello Tuk-Tuk',
                        style: const TextStyle(
                          color: AdminChrome.sidebarMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1, color: Color(0xFF1E293B)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              children: [
                for (final section in sections)
                  _HubTile(
                    hub: section.id,
                    selected: section.id == selectedHub,
                    collapsed: collapsed,
                    onTap: () => onSelected(section.id),
                  ),
              ],
            ),
          ),
          if (onToggleCollapse != null)
            TextButton(
              onPressed: onToggleCollapse,
              child: Text(
                collapsed ? (isAr ? 'فتح' : 'Open') : (isAr ? 'طي' : 'Collapse'),
                style: const TextStyle(color: AdminChrome.sidebarMuted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _HubTile extends StatelessWidget {
  const _HubTile({
    required this.hub,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final AdminHubId hub;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
  final isAr = Localizations.localeOf(context).languageCode == 'ar';
  final title = hub.title(isAr);

    if (collapsed) {
      return Tooltip(
        message: title,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Material(
            color: selected ? AdminChrome.sidebarAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    hub.shortLabel(isAr),
                    style: TextStyle(
                      color: selected ? Colors.white : AdminChrome.sidebarText,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: selected ? AdminChrome.sidebarAccent : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Text(
              title,
              style: TextStyle(
                color: selected ? Colors.white : AdminChrome.sidebarText,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}