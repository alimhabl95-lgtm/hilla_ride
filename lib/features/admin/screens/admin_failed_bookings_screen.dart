import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/screens/admin_failed_booking_detail_screen.dart';
import 'package:hilla_ride/features/admin/utils/admin_booking_failure_format.dart';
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
                  ? 'أحدث محاولات الحجز التي رفضها التطبيق أو الخادم. اضغط على أي صف للتفاصيل والخريطة.'
                  : 'Recent booking attempts rejected by the app or the server. Tap a row for details and map.',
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
              for (final doc in docs)
                _FailureTile(
                  failureId: doc.id,
                  data: doc.data(),
                  isAr: isAr,
                ),
          ],
        );
      },
    );
  }
}

class _FailureTile extends StatelessWidget {
  const _FailureTile({
    required this.failureId,
    required this.data,
    required this.isAr,
  });

  final String failureId;
  final Map<String, dynamic> data;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final title = AdminBookingFailureFormat.title(data: data, isAr: isAr);
    final when = data['createdAt'];
    final time = when is Timestamp
        ? DateFormat('yyyy-MM-dd HH:mm').format(
            when.toDate().toUtc().add(const Duration(hours: 3)),
          )
        : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(title),
        subtitle: Text(
          [
            time,
            '${data['subDistrictId'] ?? data['districtId'] ?? ''}',
            '${data['functionName'] ?? 'app'}',
            '${data['category'] ?? ''}',
          ].where((part) => part.trim().isNotEmpty).join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AdminFailedBookingDetailScreen(
                failureId: failureId,
                data: data,
              ),
            ),
          );
        },
      ),
    );
  }
}