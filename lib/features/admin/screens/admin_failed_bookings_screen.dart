import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';

class AdminFailedBookingsScreen extends StatelessWidget {
  const AdminFailedBookingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final query = FirebaseFirestore.instance
        .collection('bookingFailures')
        .orderBy('createdAt', descending: true)
        .limit(150);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              isAr ? 'الحجوزات الفاشلة' : 'Failed bookings',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? 'أحدث محاولات الحجز التي رفضها التطبيق أو الخادم. لا تُحتسب هذه المحاولات كإلغاء.'
                  : 'Recent booking attempts rejected by the app or the server. These are not counted as cancellations.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: const Color(0xFF6B7280),
                  ),
            ),
            const SizedBox(height: 12),
            if (snapshot.hasError)
              Text('${snapshot.error}')
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (docs.isEmpty)
              Text(isAr ? 'لا توجد حجوزات فاشلة مسجلة.' : 'No failed bookings recorded.')
            else
              for (final doc in docs) _FailureTile(data: doc.data(), isAr: isAr),
          ],
        );
      },
    );
  }
}

class _FailureTile extends StatelessWidget {
  const _FailureTile({required this.data, required this.isAr});

  final Map<String, dynamic> data;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final code = _shortCode('${data['errorCode'] ?? data['reason'] ?? ''}');
    final when = data['createdAt'];
    final time = when is Timestamp
        ? DateFormat('yyyy-MM-dd HH:mm').format(
            when.toDate().toUtc().add(const Duration(hours: 3)),
          )
        : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(_label(code)),
        subtitle: Text(
          [
            time,
            '${data['subDistrictId'] ?? data['districtId'] ?? ''}',
            '${data['functionName'] ?? 'app'}',
            '${data['category'] ?? ''}',
          ].where((part) => part.trim().isNotEmpty).join(' · '),
        ),
        trailing: Text(
          '${data['userId'] ?? ''}'.length > 6
              ? '${data['userId']}'.substring(0, 6)
              : '${data['userId'] ?? ''}',
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ),
    );
  }

  String _shortCode(String code) {
    final line = code.split('\n').first.trim();
    if (line.length <= 80) return line;
    return '${line.substring(0, 80)}…';
  }

  String _label(String code) {
    if (code.contains('outside_area')) {
      return isAr ? 'خارج منطقة الخدمة' : 'Outside the service area';
    }
    if (code.contains('invalid_distance')) {
      return isAr ? 'مسافة طريق غير صالحة' : 'Invalid road distance';
    }
    if (code.contains('out_of_service')) {
      return isAr ? 'تجاوز الحد الأقصى للمسافة' : 'Over maximum trip distance';
    }
    if (code.contains('location_required') || code.contains('location_stale')) {
      return isAr ? 'الموقع مطلوب أو قديم' : 'Location required or stale';
    }
    if (code.contains('location_inaccurate')) {
      return isAr ? 'دقة الموقع غير كافية' : 'Location is not accurate enough';
    }
    if (code.contains('area_inactive') || code.contains('area_mismatch')) {
      return isAr ? 'المنطقة غير مطابقة' : 'Service area mismatch';
    }
    if (code.contains('duplicate_request')) {
      return isAr ? 'طلب مكرر' : 'Duplicate request';
    }
    if (code.contains('network connection was lost') ||
        code.contains('unavailable')) {
      return isAr ? 'انقطع الاتصال' : 'Connection lost';
    }
    if (code.contains('active_ride_exists')) {
      return isAr ? 'يوجد مشوار جارٍ' : 'An active ride already exists';
    }
    return code.isEmpty ? (isAr ? 'فشل غير مصنف' : 'Unclassified failure') : code;
  }
}
