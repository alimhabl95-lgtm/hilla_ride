import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_control_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';

/// Completed rides and pending rewards awaiting a human decision.
/// Completion of the ride itself is not blocked by this queue.
class AdminRideRewardApprovalsPage extends StatefulWidget {
  const AdminRideRewardApprovalsPage({super.key});

  @override
  State<AdminRideRewardApprovalsPage> createState() =>
      _AdminRideRewardApprovalsPageState();
}

class _AdminRideRewardApprovalsPageState extends State<AdminRideRewardApprovalsPage> {
  final _api = AdminAccountControlService();
  final _selected = <String>{};
  final _search = TextEditingController();
  String? _message;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reviewRides(String decision) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(decision == 'approved'
            ? 'اعتماد الرحلات'
            : decision == 'rejected'
                ? 'رفض الرحلات'
                : 'استبعاد الرحلات'),
        content: TextField(
          controller: reason,
          decoration: const InputDecoration(labelText: 'السبب'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
        ],
      ),
    );
    if (ok != true || _selected.isEmpty) return;
    try {
      await _api.call('adminReviewRides', {
        'rideIds': _selected.toList(),
        'decision': decision,
        'reason': reason.text.trim(),
      });
      setState(() {
        _selected.clear();
        _message = 'تم تسجيل القرار دون حذف الرحلات.';
      });
    } catch (error) {
      setState(() => _message = '$error');
    }
  }

  Future<void> _reviewGrant(String id, String collection, String decision) async {
    final reason = TextEditingController(text: 'مراجعة مكافأة');
    try {
      await _api.call('adminReviewRewardGrant', {
        'grantId': id,
        'collection': collection,
        'decision': decision,
        'reason': reason.text,
        'idempotencyKey': '$decision-$id-${DateTime.now().millisecondsSinceEpoch}',
      });
      setState(() => _message = 'تم تحديث المكافأة.');
    } catch (error) {
      setState(() => _message = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const AdminToolbar(
          title: 'اعتماد الرحلات والمكافآت',
          subtitle: 'الرحلات المكتملة تبقى مكتملة. الاعتماد يخص المكافآت فقط ولا يؤخر الحجز.',
        ),
        if (_message != null) Text(_message!),
        TextField(
          controller: _search,
          decoration: const InputDecoration(labelText: 'بحث برقم الرحلة أو الحساب'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(onPressed: () => _reviewRides('approved'), child: const Text('اعتماد المحدد')),
            OutlinedButton(onPressed: () => _reviewRides('rejected'), child: const Text('رفض المحدد')),
            OutlinedButton(onPressed: () => _reviewRides('excluded'), child: const Text('استبعاد المحدد')),
          ],
        ),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('rides')
              .where('status', isEqualTo: 'completed')
              .orderBy('createdAt', descending: true)
              .limit(80)
              .snapshots(),
          builder: (context, snap) {
            final docs = (snap.data?.docs ?? const []).where((doc) {
              final status = '${doc.data()['rewardApprovalStatus'] ?? 'pending'}';
              if (status == 'approved' || status == 'excluded') return false;
              if (query.isEmpty) return true;
              final data = doc.data();
              return doc.id.contains(query) ||
                  '${data['driverId'] ?? ''}'.contains(query) ||
                  '${data['customerId'] ?? ''}'.contains(query);
            }).toList();
            if (docs.isEmpty) return const Text('لا رحلات بانتظار الاعتماد.');
            return Column(
              children: [
                for (final doc in docs)
                  CheckboxListTile(
                    value: _selected.contains(doc.id),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(doc.id);
                      } else {
                        _selected.remove(doc.id);
                      }
                    }),
                    title: Text('#${doc.data()['rideNumber'] ?? doc.id}'),
                    subtitle: Text(
                      'سائق ${doc.data()['driverId'] ?? '—'} · زبون ${doc.data()['customerId'] ?? '—'} · ${doc.data()['fareAmountIqd'] ?? ''} د.ع',
                    ),
                  ),
              ],
            );
          },
        ),
        const Divider(),
        const Text('مكافآت بانتظار القرار', style: TextStyle(fontWeight: FontWeight.w800)),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('promotionGrants')
              .where('status', isEqualTo: 'pending')
              .limit(40)
              .snapshots(),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const [];
            if (docs.isEmpty) return const Text('لا مكافآت معلّقة.');
            return Column(
              children: [
                for (final doc in docs)
                  ListTile(
                    title: Text('${doc.data()['amountIqd'] ?? 0} د.ع'),
                    subtitle: Text('${doc.data()['userId'] ?? doc.data()['driverId'] ?? doc.id}'),
                    trailing: Wrap(
                      children: [
                        TextButton(
                          onPressed: () => _reviewGrant(doc.id, 'promotionGrants', 'approve'),
                          child: const Text('اعتماد'),
                        ),
                        TextButton(
                          onPressed: () => _reviewGrant(doc.id, 'promotionGrants', 'reject'),
                          child: const Text('رفض'),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

