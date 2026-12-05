import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customers_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_ratings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_operation_panels.dart';

class AdminPeopleWorkspace extends StatelessWidget {
  const AdminPeopleWorkspace({
    super.key,
    required this.adminUser,
    this.initialTab = 0,
    this.driversOnly = false,
  });

  final AppUser adminUser;
  final int initialTab;
  final bool driversOnly;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final u = adminUser;
    final tabs = <(String, Widget)>[];

    if (u.hasAdminPermission(AdminPermissions.pendingDrivers)) {
      tabs.add((
        isAr ? 'بانتظار الموافقة' : 'Pending approval',
        const AdminPendingDriversPanel(),
      ));
    }
    if (u.hasAdminPermission(AdminPermissions.allDrivers)) {
      tabs.add((
        isAr ? 'كل السائقين' : 'All drivers',
        AdminAllDriversPanel(adminUser: u),
      ));
    }
    if (!driversOnly && u.hasAdminPermission(AdminPermissions.customers)) {
      tabs.add((
        isAr ? 'الزبائن' : 'Customers',
        const AdminCustomersPanel(),
      ));
    }
    if (u.hasAdminPermission(AdminPermissions.driverReviews)) {
      tabs.add((
        isAr ? 'التقييمات' : 'Ratings',
        const AdminDriverRatingsPanel(),
      ));
    }

    if (tabs.isEmpty) {
      return Center(child: Text(isAr ? 'لا صلاحية' : 'No access'));
    }

    final safeTab = initialTab.clamp(0, tabs.length - 1);

    return DefaultTabController(
      key: ValueKey('people-$safeTab-${tabs.length}'),
      length: tabs.length,
      initialIndex: safeTab,
      child: ColoredBox(
        color: AdminChrome.contentBg,
        child: Column(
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
              child: TabBarView(children: [for (final t in tabs) t.$2]),
            ),
          ],
        ),
      ),
    );
  }
}