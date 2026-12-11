import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class AdminRideFeedbackScreen extends StatefulWidget {
  const AdminRideFeedbackScreen({super.key});

  @override
  State<AdminRideFeedbackScreen> createState() => _AdminRideFeedbackScreenState();
}

class _AdminRideFeedbackScreenState extends State<AdminRideFeedbackScreen> {
  String _role = 'all';
  String _area = 'all';
  int _minRating = 0;
  var _followUpOnly = false;
  var _days = 30;
  final _postRideBody = TextEditingController();
  final _customerBody = TextEditingController();
  final _driverBody = TextEditingController();
  var _postRideEnabled = true;
  var _customerEnabled = true;
  var _driverEnabled = true;
  var _loadedCampaign = false;
  var _saving = false;

  @override
  void dispose() {
    _postRideBody.dispose();
    _customerBody.dispose();
    _driverBody.dispose();
    super.dispose();
  }

  Future<void> _loadCampaign() async {
    if (_loadedCampaign) return;
    _loadedCampaign = true;
    final snap = await FirebaseFirestore.instance.doc('config/feedbackCampaigns').get();
    final data = snap.data() ?? const {};
    final post = data['postRide'];
    final customer = data['customerCancel'];
    final driver = data['driverCancel'];
    if (!mounted) return;
    setState(() {
      if (post is Map) {
        _postRideEnabled = post['enabled'] != false;
        _postRideBody.text = '${post['bodyAr'] ?? ''}';
      }
      if (customer is Map) {
        _customerEnabled = customer['enabled'] != false;
        _customerBody.text = '${customer['bodyAr'] ?? ''}';
      }
      if (driver is Map) {
        _driverEnabled = driver['enabled'] != false;
        _driverBody.text = '${driver['bodyAr'] ?? ''}';
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await FirebaseFunctions.instance.httpsCallable('adminSaveFeedbackCampaigns').call({
        'campaigns': {
          'postRide': {'enabled': _postRideEnabled, 'bodyAr': _postRideBody.text.trim()},
          'customerCancel': {
            'enabled': _customerEnabled,
            'bodyAr': _customerBody.text.trim(),
          },
          'driverCancel': {'enabled': _driverEnabled, 'bodyAr': _driverBody.text.trim()},
        },
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ رسائل التقييم')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ الرسائل')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('ride_feedback')
          .orderBy('createdAt', descending: true)
          .limit(300)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        final since = DateTime.now().subtract(Duration(days: _days));
        final rows = [
          for (final doc in docs)
            if (_visible(doc.data(), since)) doc,
        ];
        final areas = <String>{
          for (final doc in docs) '${doc.data()['subDistrictId'] ?? ''}',
        }..remove('');
        final reasons = <String, int>{};
        for (final doc in rows) {
          final id = '${doc.data()['reasonId'] ?? ''}';
          if (id.isEmpty) continue;
          reasons[id] = (reasons[id] ?? 0) + 1;
        }
        final ranked = reasons.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        unawaitedLoad();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('آراء الزبائن وأسباب الإلغاء', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DropdownButton<String>(
                  value: _role,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('الكل')),
                    DropdownMenuItem(value: 'customer', child: Text('الزبائن')),
                    DropdownMenuItem(value: 'driver', child: Text('السائقون')),
                  ],
                  onChanged: (value) => setState(() => _role = value ?? 'all'),
                ),
                DropdownButton<String>(
                  value: areas.contains(_area) || _area == 'all' ? _area : 'all',
                  items: [
                    const DropdownMenuItem(value: 'all', child: Text('كل المناطق')),
                    for (final area in areas)
                      DropdownMenuItem(value: area, child: Text(area)),
                  ],
                  onChanged: (value) => setState(() => _area = value ?? 'all'),
                ),
                DropdownButton<int>(
                  value: _minRating,
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('كل التقييمات')),
                    DropdownMenuItem(value: 1, child: Text('1 نجمة')),
                    DropdownMenuItem(value: 2, child: Text('نجمتان أو أقل')),
                    DropdownMenuItem(value: 5, child: Text('5 نجوم')),
                  ],
                  onChanged: (value) => setState(() => _minRating = value ?? 0),
                ),
                DropdownButton<int>(
                  value: _days,
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('اليوم')),
                    DropdownMenuItem(value: 7, child: Text('7 أيام')),
                    DropdownMenuItem(value: 30, child: Text('30 يوماً')),
                  ],
                  onChanged: (value) => setState(() => _days = value ?? 30),
                ),
                FilterChip(
                  label: const Text('بحاجة لمتابعة'),
                  selected: _followUpOnly,
                  onSelected: (value) => setState(() => _followUpOnly = value),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('أكثر أسباب الإلغاء: ${ranked.isEmpty ? 'لا يوجد' : ranked.take(3).map((e) => '${e.key} (${e.value})').join('، ')}'),
            const SizedBox(height: 12),
            for (final doc in rows.take(80)) _tile(doc.data()),
            const Divider(height: 32),
            SwitchListTile(
              title: const Text('رسالة بعد اكتمال المشوار'),
              value: _postRideEnabled,
              onChanged: (value) => setState(() => _postRideEnabled = value),
            ),
            TextField(controller: _postRideBody, maxLines: 3, decoration: const InputDecoration(labelText: 'نص الرسالة')),
            SwitchListTile(
              title: const Text('سؤال إلغاء الزبون'),
              value: _customerEnabled,
              onChanged: (value) => setState(() => _customerEnabled = value),
            ),
            TextField(controller: _customerBody, maxLines: 2, decoration: const InputDecoration(labelText: 'نص سؤال الزبون')),
            SwitchListTile(
              title: const Text('سؤال إلغاء أو رفض السائق'),
              value: _driverEnabled,
              onChanged: (value) => setState(() => _driverEnabled = value),
            ),
            TextField(controller: _driverBody, maxLines: 2, decoration: const InputDecoration(labelText: 'نص سؤال السائق')),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ الرسائل'),
            ),
          ],
        );
      },
    );
  }

  void unawaitedLoad() {
    if (_loadedCampaign) return;
    _loadCampaign();
  }

  bool _visible(Map<String, dynamic> data, DateTime since) {
    final created = data['createdAt'];
    if (created is Timestamp && created.toDate().isBefore(since)) return false;
    final role = '${data['role'] ?? ''}';
    if (_role != 'all' && role != _role) return false;
    final area = '${data['subDistrictId'] ?? ''}';
    if (_area != 'all' && area != _area) return false;
    if (_followUpOnly && data['needsFollowUp'] != true) return false;
    final rating = data['rating'];
    if (_minRating == 5 && rating != 5) return false;
    if (_minRating == 1 && rating != 1) return false;
    if (_minRating == 2 && (rating is! num || rating > 2)) return false;
    return true;
  }

  Widget _tile(Map<String, dynamic> data) {
    final rating = data['rating'];
    final follow = data['needsFollowUp'] == true ? ' · متابعة' : '';
    return ListTile(
      title: Text('${data['kind'] ?? ''} · ${data['subDistrictId'] ?? ''}$follow'),
      subtitle: Text(
        [
          if (rating is num) 'تقييم $rating',
          if ('${data['reasonId'] ?? ''}'.isNotEmpty) '${data['reasonId']}',
          if ('${data['comment'] ?? ''}'.isNotEmpty) '${data['comment']}',
          'الحالة ${data['status'] ?? ''}',
        ].join(' · '),
      ),
    );
  }
}
