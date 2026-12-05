import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/admin_hub_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Secondary navigation inside a hub: plain list on the left, page on the right.
class AdminHubShell extends StatelessWidget {
  const AdminHubShell({
    super.key,
    required this.hubTitle,
    required this.pages,
    required this.selectedIndex,
    required this.onSelected,
    required this.child,
  });

  final String hubTitle;
  final List<AdminHubPage> pages;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useSideList = width >= 960 && pages.length > 1;

    if (pages.length <= 1) {
      return ColoredBox(
        color: AdminChrome.contentBg,
        child: child,
      );
    }

    if (!useSideList) {
      return ColoredBox(
        color: AdminChrome.contentBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Colors.white,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(pages[i].label),
                          selected: i == selectedIndex,
                          onSelected: (_) => onSelected(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(child: child),
          ],
        ),
      );
    }

    return ColoredBox(
      color: AdminChrome.contentBg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.white,
            child: Container(
              width: 220,
              decoration: const BoxDecoration(
                border: Border(right: BorderSide(color: AdminChrome.cardBorder)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text(
                      hubTitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF374151),
                          ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      children: [
                        for (var i = 0; i < pages.length; i++) ...[
                          if (pages[i].groupLabel != null &&
                              (i == 0 || pages[i].groupLabel != pages[i - 1].groupLabel))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                              child: Text(
                                pages[i].groupLabel!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.2,
                                  color: Color(0xFF9CA3AF),
                                ),
                              ),
                            ),
                          _SubNavTile(
                            label: pages[i].label,
                            selected: i == selectedIndex,
                            onTap: () => onSelected(i),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SubNavTile extends StatelessWidget {
  const _SubNavTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? const Color(0xFFE6F7F5) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13,
                color: selected
                    ? const Color(0xFF0D9488)
                    : const Color(0xFF4B5563),
              ),
            ),
          ),
        ),
      ),
    );
  }
}