import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/models/home_banner_config.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Every stored announcement, including older broadcasts the rewards page hid.
class AdminAnnouncementsPage extends StatefulWidget {
  const AdminAnnouncementsPage({super.key});

  @override
  State<AdminAnnouncementsPage> createState() => _AdminAnnouncementsPageState();
}

class _AdminAnnouncementsPageState extends State<AdminAnnouncementsPage> {
  final _search = TextEditingController();
  var _query = '';
  var _busyId = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(String id, Future<void> Function() action) async {
    setState(() => _busyId = id);
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  Future<void> _edit(Announcement item, bool isAr) async {
    final title = TextEditingController(
      text: item.title.trim().isNotEmpty ? item.title : item.localizedTitle(isAr),
    );
    final body = TextEditingController(
      text: item.body.trim().isNotEmpty ? item.body : item.localizedBody(isAr),
    );
    var active = item.isActive;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(isAr ? 'تعديل الإعلان' : 'Edit announcement'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: InputDecoration(
                    labelText: isAr ? 'العنوان' : 'Title',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: body,
                  minLines: 3,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: isAr ? 'النص' : 'Message',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(isAr ? 'ظاهر للسائقين' : 'Visible to drivers'),
                  value: active,
                  onChanged: (value) => setLocal(() => active = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isAr ? 'حفظ' : 'Save'),
            ),
          ],
        ),
      ),
    );
    final nextTitle = title.text.trim();
    final nextBody = body.text.trim();
    title.dispose();
    body.dispose();
    if (saved != true || !mounted) return;
    if (nextTitle.isEmpty || nextBody.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'العنوان والنص مطلوبان' : 'Title and message are required',
          ),
        ),
      );
      return;
    }
    await _run(item.id, () {
      return context.read<AppState>().adminService.saveAnnouncement(
            id: item.id,
            title: nextTitle,
            body: nextBody,
            isActive: active,
          );
    });
  }

  Future<void> _confirmDelete(Announcement item, bool isAr) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'حذف الإعلان' : 'Delete announcement'),
        content: Text(
          isAr
              ? 'سيختفي هذا الإعلان فوراً من لوحة السائقين على أندرويد و iOS.'
              : 'This announcement will disappear immediately from driver dashboards on Android and iOS.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      item.id,
      () => context.read<AppState>().adminService.deleteAnnouncement(item.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final admin = context.watch<AppState>().adminService;
    final when = DateFormat.yMMMd(isAr ? 'ar' : 'en').add_jm();

    return ColoredBox(
      color: const Color(0xFFF2F4F7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text(
              isAr ? 'إدارة الإعلانات' : 'Announcements',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: Text(
              isAr
                  ? 'الإيقاف أو الحذف يزيل الإعلان فوراً من تطبيق السائق، بما في ذلك النسخة المحفوظة.'
                  : 'Deactivating or deleting removes the announcement immediately from the driver app, including the saved copy.',
              style: const TextStyle(color: Color(0xFF667085)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                filled: true,
                fillColor: Colors.white,
                labelText: isAr ? 'بحث في العنوان أو النص' : 'Search title or message',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          const SizedBox(height: 12),
          const _DashboardWelcomeCard(),
          Expanded(
            child: StreamBuilder<List<Announcement>>(
              stream: admin.watchRecentAnnouncements(limit: 200),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text('${snap.error}'));
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items = snap.data!.where((item) {
                  if (_query.isEmpty) return true;
                  final haystack =
                      '${item.title} ${item.body} ${item.titleAr} ${item.titleEn} ${item.bodyAr} ${item.bodyEn}'
                          .toLowerCase();
                  return haystack.contains(_query);
                }).toList();
                if (items.isEmpty) {
                  return Center(
                    child: Text(
                      isAr ? 'لا توجد إعلانات' : 'No announcements',
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final busy = _busyId == item.id;
                    final heading = item.title.trim().isNotEmpty
                        ? item.title.trim()
                        : item.localizedTitle(isAr);
                    final message = item.body.trim().isNotEmpty
                        ? item.body.trim()
                        : item.localizedBody(isAr);
                    final live = item.isLiveAt(DateTime.now());
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    heading.isEmpty ? item.id : heading,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    live
                                        ? (isAr ? 'ظاهر' : 'Active')
                                        : (isAr ? 'متوقف' : 'Inactive'),
                                  ),
                                ),
                              ],
                            ),
                            if (message.isNotEmpty) Text(message),
                            const SizedBox(height: 4),
                            Text(
                              [
                                _audienceLabel(item.audience, isAr),
                                if (item.createdAt != null) when.format(item.createdAt!),
                              ].join(' • '),
                              style: const TextStyle(color: Color(0xFF667085)),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: busy ? null : () => _edit(item, isAr),
                                  child: Text(isAr ? 'تعديل' : 'Edit'),
                                ),
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => _run(item.id, () {
                                            return admin.setAnnouncementActive(
                                              id: item.id,
                                              isActive: !item.isActive,
                                            );
                                          }),
                                  child: Text(
                                    item.isActive
                                        ? (isAr ? 'إيقاف' : 'Deactivate')
                                        : (isAr ? 'تفعيل' : 'Activate'),
                                  ),
                                ),
                                TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => _confirmDelete(item, isAr),
                                  child: Text(isAr ? 'حذف' : 'Delete'),
                                ),
                                if (busy)
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

String _audienceLabel(String audience, bool isAr) {
  return switch (audience) {
    'drivers' || 'driver' || 'allDrivers' => isAr ? 'السائقون' : 'Drivers',
    'customers' || 'customer' || 'allCustomers' => isAr ? 'الزبائن' : 'Customers',
    'province' => isAr ? 'محافظة' : 'Governorate',
    'district' => isAr ? 'قضاء' : 'District',
    'subDistrict' => isAr ? 'ناحية' : 'Subdistrict',
    'individual' => isAr ? 'شخص واحد' : 'One person',
    _ => audience.isEmpty ? (isAr ? 'بدون فئة' : 'No audience') : audience,
  };
}

/// The sentence shown when a driver has no separate announcement.
/// Older apps read this document live, so clearing it removes the old text
/// without a new app release.
class _DashboardWelcomeCard extends StatelessWidget {
  const _DashboardWelcomeCard();

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.doc('config/homeBanners').snapshots(),
      builder: (context, snap) {
        final raw = snap.data?.data()?['driver'];
        final driver = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final title = '${driver['titleEn'] ?? driver['titleAr'] ?? ''}'.trim();
        final body = '${driver['bodyEn'] ?? driver['bodyAr'] ?? ''}'.trim();
        if (title.isEmpty && body.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Card(
            child: ListTile(
              title: Text(title.isEmpty ? (isAr ? 'ترحيب لوحة السائق' : 'Driver dashboard welcome') : title),
              subtitle: Text(
                [
                  isAr ? 'يظهر عندما لا يوجد إعلان آخر' : 'Shown when no other announcement is published',
                  if (body.isNotEmpty) body,
                ].join('\n'),
              ),
              isThreeLine: body.isNotEmpty,
              trailing: TextButton(
                onPressed: () => _clear(context),
                child: Text(isAr ? 'حذف' : 'Delete'),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _clear(BuildContext context) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'حذف ترحيب اللوحة' : 'Delete dashboard welcome'),
        content: Text(
          isAr
              ? 'سيختفي هذا النص فوراً من لوحة السائقين.'
              : 'This text will disappear immediately from driver dashboards.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final defaults = HomeBannerSide.driverDefault();
    try {
      await FirebaseFirestore.instance.doc('config/homeBanners').set({
        'driver': {
          'titleAr': defaults.titleAr,
          'titleEn': defaults.titleEn,
          'bodyAr': defaults.bodyAr,
          'bodyEn': defaults.bodyEn,
          'enabled': false,
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
