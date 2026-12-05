import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customer_announcements_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_announcements_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_promotions_hub_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_quick_offer_panel.dart';

class AdminOffersWorkspace extends StatelessWidget {
  const AdminOffersWorkspace({
    super.key,
    required this.adminUser,
    this.initialTab = 0,
  });

  final AppUser adminUser;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final u = adminUser;
    final tabs = <(String, Widget)>[];

    if (u.hasAdminPermission(AdminPermissions.notifications)) {
      tabs.add((
        isAr ? 'زبائن' : 'Customers',
        const AdminCustomerAnnouncementsPanel(),
      ));
      tabs.add((
        isAr ? 'سائقون' : 'Drivers',
        const AdminDriverAnnouncementsPanel(),
      ));
    }
    if (u.hasAdminPermission(AdminPermissions.rewards) ||
        u.hasAdminPermission(AdminPermissions.promoCodes)) {
      tabs.add((
        isAr ? 'عرض سريع' : 'Quick offer',
        AdminQuickOfferPanel(adminUser: adminUser),
      ));
      if (AdminPromotionsHubPanel.canOpen(u)) {
        tabs.add((
          isAr ? 'قواعد المكافآت' : 'Reward rules',
          AdminPromotionsHubPanel(adminUser: adminUser),
        ));
      }
    }

    if (tabs.isEmpty) {
      return Center(
        child: Text(isAr ? 'لا صلاحية للعروض' : 'No offers permission'),
      );
    }

    final safeTab = initialTab.clamp(0, tabs.length - 1);

    return DefaultTabController(
      key: ValueKey('offers-$safeTab-${tabs.length}'),
      length: tabs.length,
      initialIndex: safeTab,
      child: ColoredBox(
        color: AdminChrome.contentBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                labelColor: AdminChrome.sidebarAccent,
                tabs: [for (final t in tabs) Tab(text: t.$1)],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [for (final t in tabs) t.$2],
              ),
            ),
          ],
        ),
      ),
    );
  }
}