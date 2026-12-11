import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class AdminSupportTemplatesPanel extends StatefulWidget {
  const AdminSupportTemplatesPanel({super.key});

  @override
  State<AdminSupportTemplatesPanel> createState() => _AdminSupportTemplatesPanelState();
}

class _AdminSupportTemplatesPanelState extends State<AdminSupportTemplatesPanel> {
  final _completed = TextEditingController();
  final _cancelled = TextEditingController();
  final _noDriver = TextEditingController();
  final _driverCancelled = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  String? _notice;

  @override
  void dispose() {
    _completed.dispose();
    _cancelled.dispose();
    _noDriver.dispose();
    _driverCancelled.dispose();
    super.dispose();
  }

  void _load(Map<String, dynamic>? data) {
    if (_loaded || data == null) return;
    _loaded = true;
    _completed.text = '${data['completed'] ?? ''}';
    _cancelled.text = '${data['cancelled'] ?? ''}';
    _noDriver.text = '${data['no_driver'] ?? ''}';
    _driverCancelled.text = '${data['driver_cancelled'] ?? ''}';
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.collection('config').doc('supportTemplates').set({
        'completed': _completed.text.trim(),
        'cancelled': _cancelled.text.trim(),
        'no_driver': _noDriver.text.trim(),
        'driver_cancelled': _driverCancelled.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) setState(() => _notice = null);
    } catch (error) {
      if (mounted) setState(() => _notice = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('config').doc('supportTemplates').snapshots(),
      builder: (context, snapshot) {
        _load(snapshot.data?.data());
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(isAr ? 'قوالب رسائل الدعم' : 'Support message templates'),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'تُستخدم بعد اكتمال الرحلة أو إلغائها. يمكن للزبون الرد من شاشة الدعم. استخدم {name} و {rideId}.'
                  : 'Used after a ride is completed or cancelled. The customer replies from the support screen. Use {name} and {rideId}.',
            ),
            const SizedBox(height: 12),
            TextField(controller: _completed, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: isAr ? 'بعد الاكتمال' : 'After completion')),
            TextField(controller: _cancelled, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: isAr ? 'بعد الإلغاء' : 'After cancellation')),
            TextField(controller: _noDriver, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: isAr ? 'لا يوجد سائق' : 'No driver')),
            TextField(controller: _driverCancelled, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: isAr ? 'إلغاء السائق قبل البدء' : 'Driver cancelled before start')),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _save, child: Text(isAr ? 'حفظ القوالب' : 'Save templates')),
            if (_notice != null) Text(_notice!),
          ],
        );
      },
    );
  }
}
