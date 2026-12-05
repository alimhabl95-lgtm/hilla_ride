import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_notifications_center_panel.dart';

/// Push notifications only — home ads live under Money & offers hub.
class AdminNotificationsHubPanel extends StatelessWidget {
  const AdminNotificationsHubPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            isAr
                ? 'إعلانات الشاشة الرئيسية (زبائن / سائق) من قسم «المال والعروض» — تظهر فوراً بدون تحديث التطبيق.'
                : 'Home-screen ads are under Money & offers — they go live instantly without an app update.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const Expanded(child: AdminNotificationsCenterPanel()),
      ],
    );
  }
}
