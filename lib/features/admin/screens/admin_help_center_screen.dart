import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/help_center.dart';

class AdminHelpCenterScreen extends StatefulWidget {
  const AdminHelpCenterScreen({super.key});

  @override
  State<AdminHelpCenterScreen> createState() => _AdminHelpCenterScreenState();
}

class _AdminHelpCenterScreenState extends State<AdminHelpCenterScreen> {
  var _audience = 'customer';
  var _busy = false;
  var _items = HelpCenterContent.fallback().items;
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _customerVideo = TextEditingController();
  final _driverVideo = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    _whatsapp.dispose();
    _customerVideo.dispose();
    _driverVideo.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final snap = await FirebaseFirestore.instance.doc('config/helpCenter').get();
    final content = HelpCenterContent.fromMap(snap.data());
    if (!mounted) return;
    setState(() {
      _items = content.items;
      _phone.text = content.phone;
      _whatsapp.text = content.whatsapp;
      _customerVideo.text = content.customerVideoUrl;
      _driverVideo.text = content.driverVideoUrl;
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instance.httpsCallable('adminSaveHelpCenter').call({
        'phone': _phone.text.trim(),
        'whatsapp': _whatsapp.text.trim(),
        'customerVideoUrl': _customerVideo.text.trim(),
        'driverVideoUrl': _driverVideo.text.trim(),
        'items': [for (final item in _items) item.toMap()],
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الأسئلة. ستظهر في التطبيقات بدون تحديث.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الحفظ. $error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(HelpFaq? existing, int? index) async {
    final question = TextEditingController(text: existing?.questionAr ?? '');
    final answer = TextEditingController(text: existing?.answerAr ?? '');
    final questionEn = TextEditingController(text: existing?.questionEn ?? '');
    final answerEn = TextEditingController(text: existing?.answerEn ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'سؤال جديد' : 'تعديل السؤال'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: question, decoration: const InputDecoration(labelText: 'السؤال')),
              TextField(controller: answer, maxLines: 4, decoration: const InputDecoration(labelText: 'الجواب')),
              TextField(controller: questionEn, decoration: const InputDecoration(labelText: 'Question')),
              TextField(controller: answerEn, maxLines: 3, decoration: const InputDecoration(labelText: 'Answer')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (saved == true && question.text.trim().isNotEmpty && answer.text.trim().isNotEmpty) {
      final next = HelpFaq(
        id: existing?.id ?? 'faq_${DateTime.now().millisecondsSinceEpoch}',
        audience: existing?.audience ?? _audience,
        questionAr: question.text.trim(),
        answerAr: answer.text.trim(),
        questionEn: questionEn.text.trim(),
        answerEn: answerEn.text.trim(),
        published: existing?.published ?? true,
        order: existing?.order ?? _items.length,
      );
      setState(() {
        if (index == null) {
          _items = [..._items, next];
        } else {
          _items = [for (var i = 0; i < _items.length; i++) i == index ? next : _items[i]];
        }
      });
    }
    question.dispose();
    answer.dispose();
    questionEn.dispose();
    answerEn.dispose();
  }

  void _move(int index, int delta) {
    final visible = _items.where((item) => item.audience == _audience).toList();
    final current = visible[index];
    final target = visible[index + delta];
    setState(() {
      _items = [
        for (final item in _items)
          if (item.id == current.id)
            HelpFaq(
              id: item.id,
              audience: item.audience,
              questionAr: item.questionAr,
              answerAr: item.answerAr,
              questionEn: item.questionEn,
              answerEn: item.answerEn,
              published: item.published,
              order: target.order,
            )
          else if (item.id == target.id)
            HelpFaq(
              id: item.id,
              audience: item.audience,
              questionAr: item.questionAr,
              answerAr: item.answerAr,
              questionEn: item.questionEn,
              answerEn: item.answerEn,
              published: item.published,
              order: current.order,
            )
          else
            item,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items.where((item) => item.audience == _audience).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return Material(
      color: const Color(0xFFF7F8F6),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('إدارة الأسئلة الشائعة والدعم', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'customer', label: Text('الزبائن')),
              ButtonSegment(value: 'driver', label: Text('السائقون')),
            ],
            selected: {_audience},
            onSelectionChanged: (value) => setState(() => _audience = value.first),
          ),
          const SizedBox(height: 12),
          TextField(controller: _phone, decoration: const InputDecoration(labelText: 'هاتف الدعم')),
          TextField(controller: _whatsapp, decoration: const InputDecoration(labelText: 'واتساب الدعم')),
          TextField(controller: _customerVideo, decoration: const InputDecoration(labelText: 'فيديو شرح التسجيل والحجز للزبون')),
          TextField(controller: _driverVideo, decoration: const InputDecoration(labelText: 'فيديو شرح للسائق')),
          const SizedBox(height: 8),
          for (var index = 0; index < visible.length; index++)
            Card(
              child: ListTile(
                title: Text(visible[index].questionAr),
                subtitle: Text(visible[index].published ? 'منشور' : 'مخفي', maxLines: 2),
                trailing: Wrap(
                  spacing: 0,
                  children: [
                    IconButton(
                      onPressed: index == 0 ? null : () => _move(index, -1),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      onPressed: index == visible.length - 1 ? null : () => _move(index, 1),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                    IconButton(
                      onPressed: () {
                        final item = visible[index];
                        final at = _items.indexWhere((row) => row.id == item.id);
                        setState(() {
                          _items = [
                            for (final row in _items)
                              if (row.id == item.id)
                                HelpFaq(
                                  id: row.id,
                                  audience: row.audience,
                                  questionAr: row.questionAr,
                                  answerAr: row.answerAr,
                                  questionEn: row.questionEn,
                                  answerEn: row.answerEn,
                                  published: !row.published,
                                  order: row.order,
                                )
                              else
                                row,
                          ];
                        });
                        if (at < 0) return;
                      },
                      icon: Icon(visible[index].published ? Icons.visibility : Icons.visibility_off),
                    ),
                    IconButton(
                      onPressed: () {
                        final item = visible[index];
                        _edit(item, _items.indexWhere((row) => row.id == item.id));
                      },
                      icon: const Icon(Icons.edit),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _items = [for (final row in _items) if (row.id != visible[index].id) row]),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _edit(null, null),
                icon: const Icon(Icons.add),
                label: const Text('سؤال جديد'),
              ),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ ونشر'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
