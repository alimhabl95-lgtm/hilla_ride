import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';

/// Collapsible grouped sidebar for the Stage B admin shell.
class AdminMainSideNav extends StatefulWidget {
  const AdminMainSideNav({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.collapsed = false,
    this.onToggleCollapse,
    this.width = 268,
  });

  final List<AdminMainNav> items;
  final AdminMainNav selected;
  final ValueChanged<AdminMainNav> onSelected;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;
  final double width;

  @override
  State<AdminMainSideNav> createState() => _AdminMainSideNavState();
}

class _AdminMainSideNavState extends State<AdminMainSideNav> {
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _expanded.add(widget.selected.groupId());
  }

  @override
  void didUpdateWidget(covariant AdminMainSideNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    final group = widget.selected.groupId();
    if (!_expanded.contains(group)) {
      setState(() => _expanded.add(group));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final groups = <String, List<AdminMainNav>>{};
    for (final item in widget.items) {
      groups.putIfAbsent(item.groupId(), () => []).add(item);
    }
    final ordered = AdminMainNavX.groupOrder
        .where((id) => groups.containsKey(id))
        .toList();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: widget.collapsed ? 72 : widget.width,
      decoration: const BoxDecoration(gradient: AdminChrome.sidebarGradient),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.collapsed ? 12 : 16,
              18,
              widget.collapsed ? 12 : 16,
              12,
            ),
            child: widget.collapsed
                ? const Icon(
                    Icons.electric_rickshaw,
                    color: AdminChrome.brandOrange,
                    size: 28,
                  )
                : Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AdminChrome.brandOrange.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.electric_rickshaw,
                          color: AdminChrome.brandOrange,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr ? 'هلو تكتك' : 'Hello Tuk-Tuk',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              isAr ? 'لوحة الإدارة' : 'Admin console',
                              style: const TextStyle(
                                color: AdminChrome.sidebarMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1, color: Color(0x33FFFFFF)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              children: [
                for (final groupId in ordered) ...[
                  if (widget.collapsed)
                    for (final item in groups[groupId]!)
                      _NavTile(
                        item: item,
                        isAr: isAr,
                        selected: item == widget.selected,
                        collapsed: true,
                        onTap: () => widget.onSelected(item),
                      )
                  else
                    _GroupBlock(
                      title: groups[groupId]!.first.groupTitle(isAr),
                      expanded: _expanded.contains(groupId),
                      onToggle: () {
                        setState(() {
                          if (_expanded.contains(groupId)) {
                            _expanded.remove(groupId);
                          } else {
                            _expanded.add(groupId);
                          }
                        });
                      },
                      children: [
                        for (final item in groups[groupId]!)
                          _NavTile(
                            item: item,
                            isAr: isAr,
                            selected: item == widget.selected,
                            collapsed: false,
                            onTap: () => widget.onSelected(item),
                          ),
                      ],
                    ),
                ],
              ],
            ),
          ),
          if (widget.onToggleCollapse != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: TextButton.icon(
                onPressed: widget.onToggleCollapse,
                icon: Icon(
                  widget.collapsed
                      ? Icons.chevron_right
                      : Icons.chevron_left,
                  color: AdminChrome.sidebarMuted,
                  size: 18,
                ),
                label: Text(
                  widget.collapsed
                      ? ''
                      : (isAr ? 'طي الشريط' : 'Collapse'),
                  style: const TextStyle(
                    color: AdminChrome.sidebarMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupBlock extends StatelessWidget {
  const _GroupBlock({
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title.toUpperCase(),
                      style: const TextStyle(
                        color: AdminChrome.sidebarMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less
                        : Icons.expand_more,
                    color: AdminChrome.sidebarMuted,
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...children,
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
    final bg = selected
        ? AdminChrome.brandOrange.withValues(alpha: 0.18)
        : Colors.transparent;
    final fg = selected ? AdminChrome.brandOrange : AdminChrome.sidebarText;

    final child = collapsed
        ? Icon(item.icon, color: fg, size: 20)
        : Row(
            children: [
              Icon(item.icon, color: fg, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Tooltip(
        message: collapsed ? title : '',
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            hoverColor: AdminChrome.sidebarItemHover.withValues(alpha: 0.45),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 12 : 10,
                vertical: 9,
              ),
              child: collapsed ? Center(child: child) : child,
            ),
          ),
        ),
      ),
    );
  }
}
