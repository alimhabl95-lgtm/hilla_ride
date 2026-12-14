import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_complaints_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_daily_popup_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_inactive_followup_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_support_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_support_templates_panel.dart';

class AdminSupportWorkspace extends StatelessWidget {
  const AdminSupportWorkspace({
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

    if (u.hasAdminPermission(AdminPermissions.supportInbox)) {
      tabs.add((isAr ? 'رسائل الدعم' : 'Support inbox', const AdminSupportPanel()));
      tabs.add((
        isAr ? 'متابعة غير النشطين' : 'Inactive follow-up',
        const AdminInactiveFollowupPanel(),
      ));
      tabs.add((
        isAr ? 'قوالب الرسائل' : 'Message templates',
        const AdminSupportTemplatesPanel(),
      ));
    }
    if (u.hasAdminPermission(AdminPermissions.complaints)) {
      tabs.add((isAr ? 'الشكاوى' : 'Complaints', const AdminComplaintsPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.supportInbox) ||
        u.hasAdminPermission(AdminPermissions.overview)) {
      tabs.add((isAr ? 'فشل الحجز' : 'Failed bookings', const AdminBookingFailuresPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.notifications) ||
        u.hasAdminPermission(AdminPermissions.appSettings)) {
      tabs.add((isAr ? 'الصورة اليومية' : 'Daily image', const AdminDailyPopupPanel()));
    }

    if (tabs.isEmpty) {
      return Center(child: Text(isAr ? 'لا صلاحية' : 'No access'));
    }

    final safeTab = initialTab.clamp(0, tabs.length - 1);

    return DefaultTabController(
      key: ValueKey('support-$safeTab-${tabs.length}'),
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