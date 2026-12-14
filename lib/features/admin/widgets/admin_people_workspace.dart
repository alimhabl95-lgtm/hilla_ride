import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customers_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_ratings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_operation_panels.dart';

class AdminPeopleWorkspace extends StatefulWidget {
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
  State<AdminPeopleWorkspace> createState() => _AdminPeopleWorkspaceState();
}

class _AdminPeopleWorkspaceState extends State<AdminPeopleWorkspace>
    with SingleTickerProviderStateMixin {
  TabController? _controller;
  String? _focusDriverId;
  int _tabLength = 0;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _ensureController(int length) {
    if (_controller != null && _tabLength == length) return;
    final previous = _controller?.index ?? widget.initialTab;
    _controller?.dispose();
    _tabLength = length;
    _controller = TabController(
      length: length,
      vsync: this,
      initialIndex: previous.clamp(0, length - 1),
    );
  }

  void _onDriverApproved(int allDriversIndex, String driverId) {
    setState(() => _focusDriverId = driverId);
    final controller = _controller;
    if (controller == null || allDriversIndex < 0) return;
    controller.animateTo(allDriversIndex);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final u = widget.adminUser;
    final tabs = <(String, Widget)>[];
    var allDriversIndex = -1;

    if (u.hasAdminPermission(AdminPermissions.pendingDrivers)) {
      tabs.add((
        isAr ? 'بانتظار الموافقة' : 'Pending approval',
        AdminPendingDriversPanel(
          onDriverApproved: (driverId) =>
              _onDriverApproved(allDriversIndex, driverId),
        ),
      ));
    }
    if (u.hasAdminPermission(AdminPermissions.allDrivers)) {
      allDriversIndex = tabs.length;
      tabs.add((
        isAr ? 'كل السائقين' : 'All drivers',
        AdminAllDriversPanel(
          adminUser: u,
          focusDriverId: _focusDriverId,
          onDriverApproved: (driverId) =>
              _onDriverApproved(allDriversIndex, driverId),
        ),
      ));
    }
    if (!widget.driversOnly && u.hasAdminPermission(AdminPermissions.customers)) {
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

    _ensureController(tabs.length);
    final controller = _controller!;

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          Material(
            color: Colors.white,
            child: TabBar(
              controller: controller,
              isScrollable: true,
              labelColor: AdminChrome.brandOrange,
              tabs: [for (final t in tabs) Tab(text: t.$1)],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: controller,
              children: [for (final t in tabs) t.$2],
            ),
          ),
        ],
      ),
    );
  }
}
