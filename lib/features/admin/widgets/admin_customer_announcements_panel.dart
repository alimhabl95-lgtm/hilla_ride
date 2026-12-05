import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/utils/announcement_icon_catalog.dart';
import 'package:hilla_ride/features/admin/widgets/admin_announcement_icon_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Customer home "Management updates" — text-only, no app update needed.
class AdminCustomerAnnouncementsPanel extends StatelessWidget {
  const AdminCustomerAnnouncementsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final admin = context.read<AppState>().adminService;
    final fmt = DateFormat.yMMMd(isAr ? 'ar' : 'en').add_jm();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            isAr
                ? 'زبائن فقط — يظهر في الشريط على الرئيسية بعد «الموافقة والنشر». لا يحتاج تحديث التطبيق.'
                : 'Customers only — home bar after you publish. No app update required.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppBrandAssets.brandMuted,
                ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: () => _openEditor(context, isAr: isAr),
              child: Text(isAr ? 'إعلان جديد للزبائن' : 'New customer ad'),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Announcement>>(
            stream: admin.watchCustomerHomeAnnouncementsAdmin(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = snapshot.data ?? const [];
              if (items.isEmpty) {
                return Center(
                  child: Text(isAr ? 'لا توجد إعلانات للزبائن' : 'No customer ads yet'),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final live = item.isLiveAt(DateTime.now());
                  final iconKey = AnnouncementIconCatalog.normalize(item.iconKey);
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppBrandAssets.brandTeal.withValues(alpha: 0.12),
                        child: Icon(AnnouncementIconCatalog.iconFor(iconKey), size: 22),
                      ),
                      title: Text(item.title),
                      subtitle: Text(
                        '${item.body}\n${item.createdAt != null ? fmt.format(item.createdAt!) : ''}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!live)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: Text(
                                isAr ? 'مسودة' : 'Draft',
                                style: TextStyle(
                                  color: Colors.orange.shade800,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (live)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: Text(
                                isAr ? 'مباشر' : 'Live',
                                style: const TextStyle(
                                  color: Color(0xFF16A34A),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'edit') {
                                _openEditor(context, isAr: isAr, existing: item);
                              } else if (v == 'delete') {
                                await admin.deleteCustomerHomeAnnouncement(item.id);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'edit', child: Text(isAr ? 'تعديل' : 'Edit')),
                              PopupMenuItem(value: 'delete', child: Text(isAr ? 'حذف' : 'Delete')),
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
    );
  }

  Future<void> _openEditor(
    BuildContext context, {
    required bool isAr,
    Announcement? existing,
  }) async {
    final title = TextEditingController(text: existing?.title ?? '');
    final body = TextEditingController(text: existing?.body ?? '');
    var iconKey = AnnouncementIconCatalog.normalize(existing?.iconKey);
    // New ads default to published so they appear on the home screen immediately.

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: 16 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null
                        ? (isAr ? 'إعلان للزبائن' : 'Customer ad')
                        : (isAr ? 'تعديل الإعلان' : 'Edit ad'),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: title,
                    decoration: InputDecoration(
                      labelText: isAr ? 'العنوان' : 'Title',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: body,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: isAr ? 'النص' : 'Message',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AdminAnnouncementIconPicker(
                    isAr: isAr,
                    value: iconKey,
                    onChanged: (v) => setLocal(() => iconKey = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isAr
                        ? 'النشر يظهر الإعلان فوراً على تطبيق الزبون.'
                        : 'Publishing shows the ad instantly in the customer app.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            await _saveCustomerAd(
                              context,
                              existing: existing,
                              title: title.text,
                              body: body.text,
                              iconKey: iconKey,
                              publish: false,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          child: Text(isAr ? 'حفظ مسودة' : 'Save draft'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            await _saveCustomerAd(
                              context,
                              existing: existing,
                              title: title.text,
                              body: body.text,
                              iconKey: iconKey,
                              publish: true,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          child: Text(isAr ? 'موافقة ونشر' : 'Approve & publish'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    title.dispose();
    body.dispose();
  }

  Future<void> _saveCustomerAd(
    BuildContext context, {
    required Announcement? existing,
    required String title,
    required String body,
    required String iconKey,
    required bool publish,
  }) async {
    final admin = context.read<AppState>().adminService;
    if (existing == null) {
      await admin.createCustomerHomeAnnouncement(
        title: title,
        body: body,
        isActive: publish,
        iconKey: iconKey,
      );
    } else {
      await admin.updateCustomerHomeAnnouncement(
        id: existing.id,
        title: title,
        body: body,
        isActive: publish,
        iconKey: iconKey,
      );
    }
  }
}