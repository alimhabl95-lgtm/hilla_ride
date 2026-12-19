import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/features/admin/screens/admin_failed_booking_detail_screen.dart';
import 'package:hilla_ride/features/admin/utils/admin_booking_failure_format.dart';
import 'package:image_picker/image_picker.dart';

class AdminDailyPopupPanel extends StatefulWidget {
  const AdminDailyPopupPanel({super.key});

  @override
  State<AdminDailyPopupPanel> createState() => _AdminDailyPopupPanelState();
}

class _AdminDailyPopupPanelState extends State<AdminDailyPopupPanel> {
  final _image = TextEditingController();
  final _link = TextEditingController();
  final _areas = TextEditingController();
  bool _enabled = false;
  DateTime? _start;
  DateTime? _end;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _image.dispose();
    _link.dispose();
    _areas.dispose();
    super.dispose();
  }

  DateTime _baghdadToUtc(DateTime wall) {
    return DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute)
        .subtract(const Duration(hours: 3));
  }

  Future<void> _pickSchedule(bool start) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (time == null) return;
    final utc = _baghdadToUtc(DateTime(date.year, date.month, date.day, time.hour, time.minute));
    setState(() {
      if (start) {
        _start = utc;
      } else {
        _end = utc;
      }
    });
  }

  Future<void> _upload() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, imageQuality: 80);
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final ref = FirebaseStorage.instance.ref('customer_popups/${DateTime.now().millisecondsSinceEpoch}.jpg');
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final url = await ref.getDownloadURL();
      if (mounted) setState(() => _image.text = url);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final areas = _areas.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      await FirebaseFirestore.instance.collection('config').doc('customerPopup').set({
        'enabled': _enabled,
        'imageUrl': _image.text.trim(),
        'linkUrl': _link.text.trim(),
        'districtIds': areas,
        'startAt': _start == null ? null : Timestamp.fromDate(_start!),
        'endAt': _end == null ? null : Timestamp.fromDate(_end!),
        'revision': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(isAr ? 'صورة ترويجية مرة واحدة يومياً' : 'Once-a-day promotional image'),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(isAr ? 'مفعّلة الآن' : 'Active now'),
          value: _enabled,
          onChanged: (value) => setState(() => _enabled = value),
        ),
        TextField(
          controller: _image,
          decoration: InputDecoration(labelText: isAr ? 'رابط الصورة' : 'Image URL'),
        ),
        TextButton(onPressed: _busy ? null : _upload, child: Text(isAr ? 'رفع صورة' : 'Upload image')),
        TextField(
          controller: _link,
          decoration: InputDecoration(labelText: isAr ? 'رابط اختياري' : 'Optional link'),
        ),
        TextField(
          controller: _areas,
          decoration: InputDecoration(
            labelText: isAr ? 'المناطق (فارغ = الكل)' : 'District ids (empty = all)',
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => _pickSchedule(true),
          child: Text(isAr ? 'وقت البداية بتوقيت بغداد' : 'Start time, Baghdad'),
        ),
        TextButton(
          onPressed: () => _pickSchedule(false),
          child: Text(isAr ? 'وقت النهاية بتوقيت بغداد' : 'End time, Baghdad'),
        ),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        FilledButton(onPressed: _busy ? null : _save, child: Text(isAr ? 'حفظ' : 'Save')),
      ],
    );
  }
}

class AdminBookingFailuresPanel extends StatelessWidget {
  const AdminBookingFailuresPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('bookingFailures')
          .orderBy('createdAt', descending: true)
          .limit(100)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return Center(child: Text(isAr ? 'لا توجد محاولات فاشلة' : 'No failed bookings'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(24),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            return Card(
              child: ListTile(
                title: Text(
                  AdminBookingFailureFormat.title(data: data, isAr: isAr),
                ),
                subtitle: Text(
                  '${data['userId'] ?? ''}\n${data['districtId'] ?? ''} / ${data['subDistrictId'] ?? ''} · ${data['distanceKm'] ?? ''} km',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AdminFailedBookingDetailScreen(
                        failureId: doc.id,
                        data: data,
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}
