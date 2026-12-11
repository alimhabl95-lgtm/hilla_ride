import 'package:cloud_firestore/cloud_firestore.dart';

class CommissionRateHistoryEntry {
  const CommissionRateHistoryEntry({
    required this.id,
    required this.previousPercent,
    required this.newPercent,
    required this.adminId,
    this.adminName = '',
    this.effectiveAt,
  });

  final String id;
  final double previousPercent;
  final double newPercent;
  final String adminId;
  final String adminName;
  final DateTime? effectiveAt;

  factory CommissionRateHistoryEntry.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return CommissionRateHistoryEntry(
      id: doc.id,
      previousPercent: (data['previousPercent'] as num?)?.toDouble() ?? 0,
      newPercent: (data['newPercent'] as num?)?.toDouble() ?? 0,
      adminId: data['adminId'] as String? ?? '',
      adminName: data['adminName'] as String? ?? '',
      effectiveAt: (data['effectiveAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Asia/Baghdad is UTC+3 year-round (no DST).
DateTime toBaghdadLocal(DateTime value) =>
    value.toUtc().add(const Duration(hours: 3));

String formatBaghdadDateTime(DateTime? value) {
  if (value == null) return '—';
  final b = toBaghdadLocal(value);
  final y = b.year.toString().padLeft(4, '0');
  final m = b.month.toString().padLeft(2, '0');
  final d = b.day.toString().padLeft(2, '0');
  final hh = b.hour.toString().padLeft(2, '0');
  final mm = b.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm Asia/Baghdad';
}
