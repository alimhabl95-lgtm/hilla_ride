import 'package:flutter/material.dart';

/// Billing is not connected to this project from the dashboard.
/// The page lists the sources an administrator would connect. It does not
/// estimate or invent a cost.
class AdminCostMonitoringScreen extends StatelessWidget {
  const AdminCostMonitoringScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          isAr ? 'مراقبة التكاليف' : 'Cost monitoring',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 8),
        Text(
          isAr
              ? 'فاتورة Google Cloud غير مربوطة بلوحة الإدارة. لا تُعرض هنا أرقام تقديرية.'
              : 'Google Cloud billing is not connected to this dashboard. No estimated figures are shown.',
        ),
        const SizedBox(height: 16),
        Text(
          isAr ? 'المطلوب لعرض الاستخدام اليومي والأسبوعي' : 'Required for daily and weekly usage',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(isAr
            ? '1. تفعيل تصدير الفوترة إلى BigQuery على حساب الفوترة.\n'
                '2. منح حساب لوحة الإدارة صلاحية مشاهدة الفوترة ومراقبة Cloud Monitoring.\n'
                '3. مقاييس Maps وPlaces وDirections وGeocoding من Google Cloud Console → APIs.\n'
                '4. قراءات وكتابات Firestore وعدد استدعاءات Cloud Functions من نفس وحدة المراقبة.'
            : '1. Enable billing export to BigQuery on the billing account.\n'
                '2. Grant the dashboard account Billing Viewer and Monitoring Viewer.\n'
                '3. Maps, Places, Directions and Geocoding metrics from Google Cloud Console → APIs.\n'
                '4. Firestore reads and writes, and Cloud Functions calls, from the same monitoring page.'),
        const SizedBox(height: 16),
        Text(
          isAr
              ? 'بحث الزبون عن الأماكن يستخدم القاعدة المحلية ولا يرسل طلباً إلى Google Places مع كل حرف.'
              : 'Customer place search uses the local database and does not call Google Places on each keystroke.',
        ),
      ],
    );
  }
}
