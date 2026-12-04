import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customer_announcements_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_announcements_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_notifications_center_panel.dart';

class AdminNotificationsHubPanel extends StatelessWidget {
  const AdminNotificationsHubPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: isAr ? 'إرسال إشعار' : 'Push notification'),
              Tab(text: isAr ? 'إعلانات الزبائن' : 'Customer home ads'),
              Tab(text: isAr ? 'إعلانات السائق' : 'Driver home ads'),
            ],
          ),
          const Expanded(
            child: TabBarView(
              children: [
                AdminNotificationsCenterPanel(),
                AdminCustomerAnnouncementsPanel(),
                AdminDriverAnnouncementsPanel(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
