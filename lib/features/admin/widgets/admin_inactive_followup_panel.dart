import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AdminInactiveFollowupPanel extends StatefulWidget {
  const AdminInactiveFollowupPanel({super.key});

  @override
  State<AdminInactiveFollowupPanel> createState() => _AdminInactiveFollowupPanelState();
}

class _AdminInactiveFollowupPanelState extends State<AdminInactiveFollowupPanel> {
  final _inactiveDays = TextEditingController(text: '7');
  final _frequencyDays = TextEditingController(text: '7');
  final _hour = TextEditingController(text: '10');
  final _minute = TextEditingController(text: '0');
  final _areas = TextEditingController();
  final _messageAr = TextEditingController();
  final _messageEn = TextEditingController();
  bool _enabled = false;
  bool _automatic = true;
  bool _loaded = false;
  bool _busy = false;
  String? _notice;
  String _filter = 'all';

  FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  void dispose() {
    _inactiveDays.dispose();
    _frequencyDays.dispose();
    _hour.dispose();
    _minute.dispose();
    _areas.dispose();
    _messageAr.dispose();
    _messageEn.dispose();
    super.dispose();
  }

  void _applyConfig(Map<String, dynamic>? data) {
    if (_loaded || data == null) return;
    _loaded = true;
    _enabled = data['enabled'] == true;
    _automatic = data['automatic'] != false;
    _inactiveDays.text = '${data['inactiveDays'] ?? 7}';
    _frequencyDays.text = '${data['frequencyDays'] ?? 7}';
    _hour.text = '${data['sendHourBaghdad'] ?? 10}';
    _minute.text = '${data['sendMinuteBaghdad'] ?? 0}';
    final areas = data['districtIds'];
    _areas.text = areas is List ? areas.join(', ') : '';
    _messageAr.text = '${data['messageAr'] ?? ''}';
    _messageEn.text = '${data['messageEn'] ?? ''}';
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await _functions.httpsCallable('saveInactiveFollowupConfig').call({
        'enabled': _enabled,
        'automatic': _automatic,
        'inactiveDays': int.tryParse(_inactiveDays.text) ?? 7,
        'frequencyDays': int.tryParse(_frequencyDays.text) ?? 7,
        'sendHourBaghdad': int.tryParse(_hour.text) ?? 10,
        'sendMinuteBaghdad': int.tryParse(_minute.text) ?? 0,
        'districtIds': _areas.text.split(',').map((part) => part.trim()).where((part) => part.isNotEmpty).toList(),
        'messageAr': _messageAr.text.trim(),
        'messageEn': _messageEn.text.trim(),
      });
      if (mounted) setState(() => _notice = null);
    } catch (error) {
      if (mounted) setState(() => _notice = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _call(String name, [Map<String, dynamic>? data]) async {
    setState(() => _busy = true);
    try {
      final result = await _functions.httpsCallable(name).call(data ?? {});
      final payload = Map<String, dynamic>.from(result.data as Map? ?? {});
      if (mounted) {
        setState(() => _notice = '${payload['sent'] ?? payload['skipped'] ?? payload['ok'] ?? ''}');
      }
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
      stream: FirebaseFirestore.instance.collection('config').doc('inactiveFollowup').snapshots(),
      builder: (context, configSnap) {
        _applyConfig(configSnap.data?.data());
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(isAr ? 'متابعة الزبائن غير النشطين' : 'Inactive customer follow-up'),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'الرسالة تصل مرة واحدة خلال فترة التكرار، وتتوقف عندما يطلب الزبون رحلة جديدة. أقل مدة هي 7 أيام.'
                  : 'Each customer receives one message per frequency window. A new ride stops the reminders. The shortest period is 7 days.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'تفعيل الميزة' : 'Feature enabled'),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'إرسال تلقائي' : 'Automatic sending'),
              value: _automatic,
              onChanged: (value) => setState(() => _automatic = value),
            ),
            TextField(
              controller: _inactiveDays,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: isAr ? 'أيام عدم النشاط' : 'Inactive days'),
            ),
            TextField(
              controller: _frequencyDays,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: isAr ? 'التكرار بالأيام' : 'Frequency in days'),
            ),
            TextField(
              controller: _hour,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: isAr ? 'ساعة الإرسال بتوقيت بغداد' : 'Send hour, Baghdad'),
            ),
            TextField(
              controller: _minute,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: isAr ? 'دقيقة الإرسال بتوقيت بغداد' : 'Send minute, Baghdad'),
            ),
            TextField(
              controller: _areas,
              decoration: InputDecoration(
                labelText: isAr ? 'المناطق (فارغ = الكل)' : 'District ids (empty = all)',
              ),
            ),
            TextField(
              controller: _messageAr,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: isAr ? 'الرسالة العربية {name}' : 'Arabic message {name}'),
            ),
            TextField(
              controller: _messageEn,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: isAr ? 'الرسالة الإنجليزية {name}' : 'English message {name}'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(onPressed: _busy ? null : _save, child: Text(isAr ? 'حفظ' : 'Save')),
                OutlinedButton(
                  onPressed: _busy ? null : () => _call('previewInactiveFollowups'),
                  child: Text(isAr ? 'تحديث القائمة' : 'Refresh list'),
                ),
                OutlinedButton(
                  onPressed: _busy || !_enabled ? null : () => _call('sendInactiveFollowups'),
                  child: Text(isAr ? 'إرسال للمستحقين الآن' : 'Send to due customers now'),
                ),
              ],
            ),
            if (_notice != null) ...[
              const SizedBox(height: 8),
              Text(_notice!),
            ],
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('inactiveFollowupState')
                  .orderBy('updatedAt', descending: true)
                  .limit(200)
                  .snapshots(),
              builder: (context, snapshot) {
                final docs = snapshot.data?.docs ?? const [];
                final counts = <String, int>{};
                for (final doc in docs) {
                  final status = '${doc.data()['status'] ?? ''}';
                  counts[status] = (counts[status] ?? 0) + 1;
                }
                final visible = docs.where((doc) {
                  if (_filter == 'all') return true;
                  return doc.data()['status'] == _filter;
                }).toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final status in ['all', 'due', 'sent', 'replied', 'returned', 'opted_out'])
                          ChoiceChip(
                            label: Text('${_statusLabel(status, isAr)} (${status == 'all' ? docs.length : counts[status] ?? 0})'),
                            selected: _filter == status,
                            onSelected: (_) => setState(() => _filter = status),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (final doc in visible)
                      Card(
                        child: ListTile(
                          title: Text('${doc.data()['name'] ?? doc.id}'),
                          subtitle: Text(
                            '${doc.data()['phone'] ?? ''}\n${_statusLabel('${doc.data()['status'] ?? ''}', isAr)}'
                            '${doc.data()['lastReplyAt'] != null ? (isAr ? ' • يوجد رد' : ' • reply received') : ''}',
                          ),
                          isThreeLine: true,
                          trailing: Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                tooltip: isAr ? 'إرسال' : 'Send',
                                onPressed: _busy || !_enabled
                                    ? null
                                    : () => _call('sendInactiveFollowups', {'userIds': [doc.id]}),
                                icon: const Icon(Icons.send),
                              ),
                              IconButton(
                                tooltip: doc.data()['optedOut'] == true
                                    ? (isAr ? 'إعادة التفعيل' : 'Allow')
                                    : (isAr ? 'إيقاف' : 'Opt out'),
                                onPressed: _busy
                                    ? null
                                    : () => _call('setInactiveFollowupOptOut', {
                                          'userId': doc.id,
                                          'optedOut': doc.data()['optedOut'] != true,
                                        }),
                                icon: Icon(doc.data()['optedOut'] == true ? Icons.notifications_off : Icons.notifications_active),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'سجل الرسائل' : 'Message history'),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('support_messages')
                  .where('autoKind', isEqualTo: 'inactive_followup')
                  .limit(30)
                  .snapshots(),
              builder: (context, snapshot) {
                final docs = snapshot.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(isAr ? 'لا توجد رسائل متابعة بعد' : 'No follow-up messages yet'),
                  );
                }
                return Column(
                  children: [
                    for (final doc in docs)
                      ListTile(
                        title: Text('${doc.data()['userName'] ?? doc.data()['userId'] ?? ''}'),
                        subtitle: Text('${doc.data()['message'] ?? ''}'),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }

  String _statusLabel(String status, bool isAr) {
    switch (status) {
      case 'due':
        return isAr ? 'مستحق' : 'Due';
      case 'sent':
        return isAr ? 'أُرسلت' : 'Sent';
      case 'replied':
        return isAr ? 'رد' : 'Replied';
      case 'returned':
        return isAr ? 'عاد للحجز' : 'Returned';
      case 'opted_out':
        return isAr ? 'أوقف الرسائل' : 'Opted out';
      case 'all':
        return isAr ? 'الكل' : 'All';
      default:
        return status;
    }
  }
}
