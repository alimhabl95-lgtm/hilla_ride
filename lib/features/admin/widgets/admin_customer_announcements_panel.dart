import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/announcement.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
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
                ? 'يظهر في شريط "تنبيهات الإدارة" عند فتح تطبيق الزبون — بدون تحديث التطبيق.'
                : 'Shows in customer "Management updates" when they open the app — no app update.',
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
                  return Card(
                    child: ListTile(
                      title: Text(item.title),
                      subtitle: Text(
                        '${item.body}\n${item.createdAt != null ? fmt.format(item.createdAt!) : ''}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: PopupMenuButton<String>(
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
                      leading: Text(
                        live ? (isAr ? 'مباشر' : 'Live') : (isAr ? 'متوقف' : 'Off'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: live ? const Color(0xFF16A34A) : Colors.grey,
                          fontSize: 12,
                        ),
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
  var active = existing?.isActive ?? true;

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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: active,
                    onChanged: (v) => setLocal(() => active = v),
                    title: Text(isAr ? 'نشط' : 'Active'),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final admin = context.read<AppState>().adminService;
                      if (existing == null) {
                        await admin.createCustomerHomeAnnouncement(
                          title: title.text,
                          body: body.text,
                          isActive: active,
                        );
                      } else {
                        await admin.updateCustomerHomeAnnouncement(
                          id: existing.id,
                          title: title.text,
                          body: body.text,
                          isActive: active,
                        );
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(isAr ? 'حفظ' : 'Save'),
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
}