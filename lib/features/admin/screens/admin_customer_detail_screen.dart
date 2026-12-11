import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';

/// Read-only view of the customer record already stored on the account.
class AdminCustomerDetailScreen extends StatelessWidget {
  const AdminCustomerDetailScreen({super.key, required this.customer});

  final AppUser customer;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final rows = <String>[
      '${isAr ? 'الاسم' : 'Name'}: ${customer.name.isEmpty ? '—' : customer.name}',
      '${isAr ? 'الهاتف' : 'Phone'}: ${customer.phone.isEmpty ? '—' : customer.phone}',
      '${isAr ? 'المشاوير المكتملة' : 'Completed rides'}: ${customer.completedRidesCount}',
      '${isAr ? 'الإلغاءات' : 'Cancellations'}: ${customer.cancelledRidesCount}',
      if (customer.lastBookedDistrictId.isNotEmpty)
        '${isAr ? 'آخر منطقة' : 'Last area'}: ${customer.lastBookedDistrictId}'
        '${customer.lastBookedSubDistrictId.isEmpty ? '' : ' / ${customer.lastBookedSubDistrictId}'}',
      if (customer.promoCode.isNotEmpty)
        '${isAr ? 'الخصم' : 'Promo'}: ${customer.promoCode}',
      '${isAr ? 'الحالة' : 'Status'}: ${customer.isBlocked ? (isAr ? 'محظور' : 'Blocked') : (isAr ? 'نشط' : 'Active')}',
    ];
    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'ملف الزبون' : 'Customer profile')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          for (final row in rows) ...[
            Text(row),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
