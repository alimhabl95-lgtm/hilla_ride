import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_live_map_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_cancelled_ride_monitor.dart';
import 'package:hilla_ride/features/admin/widgets/admin_operation_panels.dart';

class AdminRidesWorkspace extends StatelessWidget {
  const AdminRidesWorkspace({
    super.key,
    required this.adminUser,
    this.initialTab = 0,
    this.tripsOnly = false,
  });

  final AppUser adminUser;
  final int initialTab;
  final bool tripsOnly;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final u = adminUser;
    final tabs = <(String, Widget)>[];

    if (!tripsOnly && u.hasAdminPermission(AdminPermissions.liveMap)) {
      tabs.add((isAr ? 'خريطة' : 'Map', const AdminLiveMapPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.activeRides)) {
      tabs.add((isAr ? 'جارية الآن' : 'Active now', const AdminActiveRidesPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.rideHistory)) {
      tabs.add((isAr ? 'السجل' : 'History', const AdminRideHistoryPanel()));
      tabs.add((
        isAr ? 'ألغاها السائق' : 'Cancelled by drivers',
        const AdminCancelledRideMonitorPanel(cancelledByDriver: true),
      ));
      tabs.add((
        isAr ? 'ألغاها الزبون' : 'Cancelled by customers',
        const AdminCancelledRideMonitorPanel(cancelledByDriver: false),
      ));
      tabs.add((
        isAr ? 'مراقبة الإلغاءات والتلاعب' : 'Cancellation monitoring',
        const AdminCancelledRideMonitorPanel(),
      ));
    }

    if (tabs.isEmpty) {
      return Center(child: Text(isAr ? 'لا صلاحية' : 'No access'));
    }

    final safeTab = initialTab.clamp(0, tabs.length - 1);

    return DefaultTabController(
      key: ValueKey('rides-$safeTab-${tabs.length}'),
      length: tabs.length,
      initialIndex: safeTab,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                labelColor: AdminChrome.brandOrange,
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