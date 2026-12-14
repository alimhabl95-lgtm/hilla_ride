import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/home_banner_config.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_app_settings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_assistants_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_audit_log_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customer_announcements_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_announcements_panel.dart';
import 'package:intl/intl.dart';

class AdminAnnouncementsWorkspace extends StatelessWidget {
  const AdminAnnouncementsWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return DefaultTabController(
      length: 2,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                labelColor: AdminChrome.brandOrange,
                tabs: [
                  Tab(text: isAr ? 'إعلانات الزبائن' : 'Customer announcements'),
                  Tab(text: isAr ? 'إعلانات السائقين' : 'Driver announcements'),
                ],
              ),
            ),
            const Expanded(
              child: TabBarView(
                children: [
                  AdminCustomerAnnouncementsPanel(),
                  AdminDriverAnnouncementsPanel(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AdminSettingsWorkspace extends StatelessWidget {
  const AdminSettingsWorkspace({super.key, required this.adminUser});

  final AppUser adminUser;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final u = adminUser;
    final tabs = <(String, Widget)>[];
    if (u.hasAdminPermission(AdminPermissions.appSettings)) {
      tabs.add((isAr ? 'إعدادات التطبيق' : 'App settings', const AdminAppSettingsPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.manageAssistants)) {
      tabs.add((isAr ? 'الصلاحيات' : 'Permissions', const AdminAssistantsPanel()));
    }
    if (u.hasAdminPermission(AdminPermissions.auditLog)) {
      tabs.add((isAr ? 'سجل التدقيق' : 'Audit log', const AdminAuditLogPanel()));
    }
    if (tabs.isEmpty) {
      return Center(child: Text(isAr ? 'لا صلاحية' : 'No access'));
    }
    return DefaultTabController(
      length: tabs.length,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            Material(
              color: Colors.white,
              child: TabBar(
                isScrollable: true,
                labelColor: AdminChrome.brandOrange,
                tabs: [for (final t in tabs) Tab(text: t.$1)],
              ),
            ),
            Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
          ],
        ),
      ),
    );
  }
}

class AdminBannerEditor extends StatefulWidget {
  const AdminBannerEditor({super.key});

  @override
  State<AdminBannerEditor> createState() => _AdminBannerEditorState();
}

class _AdminBannerEditorState extends State<AdminBannerEditor> {
  final _customer = _BannerFields();
  final _driver = _BannerFields();
  var _loading = true;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _customer.dispose();
    _driver.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final snap = await FirebaseFirestore.instance.doc('config/homeBanners').get();
    final config = HomeBannerConfig.fromMap(snap.data());
    _customer.fill(config.customer);
    _driver.fill(config.driver);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _saving = true);
    try {
      final config = HomeBannerConfig(
        customer: _customer.toSide(HomeBannerSide.customerDefault()),
        driver: _driver.toSide(HomeBannerSide.driverDefault()),
      );
      await FirebaseFirestore.instance.doc('config/homeBanners').set({
        ...config.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم حفظ الشريط. يظهر على التطبيق بدون تحديث من المتجر.'
                : 'Banner saved. Apps pick it up without a store update.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            isAr ? 'شريط الشاشة الرئيسية' : 'Home banner',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? 'النص والألوان والصورة تتغير فوراً على أندرويد وآيفون بعد حفظها. اترك الحقل فارغاً للرجوع إلى التصميم الافتراضي.'
                : 'Text, colours, and the image update on Android and iOS after you save. Leave a field blank to keep the default.',
            style: const TextStyle(color: Color(0xFF667085)),
          ),
          const SizedBox(height: 16),
          _BannerCard(
            title: isAr ? 'زبائن' : 'Customers',
            fields: _customer,
            isAr: isAr,
          ),
          const SizedBox(height: 12),
          _BannerCard(
            title: isAr ? 'سائقون' : 'Drivers',
            fields: _driver,
            isAr: isAr,
          ),
          const SizedBox(height: 16),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(isAr ? 'حفظ الشريط' : 'Save banner'),
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerFields {
  final brandAr = TextEditingController();
  final brandEn = TextEditingController();
  final titleAr = TextEditingController();
  final titleEn = TextEditingController();
  final bodyAr = TextEditingController();
  final bodyEn = TextEditingController();
  final background = TextEditingController();
  final backgroundEnd = TextEditingController();
  final accent = TextEditingController();
  final text = TextEditingController();
  final imageUrl = TextEditingController();

  void fill(HomeBannerSide side) {
    brandAr.text = side.brandAr;
    brandEn.text = side.brandEn;
    titleAr.text = side.titleAr;
    titleEn.text = side.titleEn;
    bodyAr.text = side.bodyAr;
    bodyEn.text = side.bodyEn;
    background.text = _hex(side.background);
    backgroundEnd.text = side.backgroundEnd == null ? '' : _hex(side.backgroundEnd!);
    accent.text = _hex(side.accent);
    text.text = _hex(side.text);
    imageUrl.text = side.imageUrl;
  }

  HomeBannerSide toSide(HomeBannerSide fallback) {
    return HomeBannerSide.fromMap({
      'brandAr': brandAr.text.trim(),
      'brandEn': brandEn.text.trim(),
      'titleAr': titleAr.text.trim(),
      'titleEn': titleEn.text.trim(),
      'bodyAr': bodyAr.text.trim(),
      'bodyEn': bodyEn.text.trim(),
      'backgroundColor': background.text.trim(),
      'backgroundEndColor': backgroundEnd.text.trim(),
      'accentColor': accent.text.trim(),
      'textColor': text.text.trim(),
      'imageUrl': imageUrl.text.trim(),
    }, fallback);
  }

  void dispose() {
    for (final c in [
      brandAr,
      brandEn,
      titleAr,
      titleEn,
      bodyAr,
      bodyEn,
      background,
      backgroundEnd,
      accent,
      text,
      imageUrl,
    ]) {
      c.dispose();
    }
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.title,
    required this.fields,
    required this.isAr,
  });

  final String title;
  final _BannerFields fields;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    return AdminSurfaceCard(
      title: title,
      child: Column(
        children: [
          _pair(isAr ? 'العنوان الصغير' : 'Small label', fields.brandAr, fields.brandEn, isAr),
          _pair(isAr ? 'العنوان' : 'Headline', fields.titleAr, fields.titleEn, isAr),
          _pair(isAr ? 'النص' : 'Message', fields.bodyAr, fields.bodyEn, isAr),
          _pair(isAr ? 'لون الخلفية' : 'Background', fields.background, fields.backgroundEnd, isAr,
              secondLabel: isAr ? 'نهاية التدرج' : 'Gradient end'),
          _pair(isAr ? 'لون التمييز' : 'Accent', fields.accent, fields.text, isAr,
              secondLabel: isAr ? 'لون النص' : 'Text colour'),
          TextField(
            controller: fields.imageUrl,
            decoration: InputDecoration(
              labelText: isAr ? 'رابط الصورة' : 'Image URL',
              hintText: 'https://',
            ),
          ),
        ],
      ),
    );
  }

  Widget _pair(
    String label,
    TextEditingController first,
    TextEditingController second,
    bool isAr, {
    String? secondLabel,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: first,
              decoration: InputDecoration(labelText: '$label · ${isAr ? "عربي" : "AR"}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: second,
              decoration: InputDecoration(
                labelText: secondLabel ?? '$label · EN',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminFreeRideCompensationPanel extends StatelessWidget {
  const AdminFreeRideCompensationPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final money = NumberFormat.decimalPattern('en');
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('freeRideCompensations')
            .orderBy('createdAt', descending: true)
            .limit(80)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data!.docs;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                isAr ? 'تعويض المشاوير المجانية' : 'Free-ride compensation',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'يُضاف تعويض المشوار المكتمل إلى الرصيد القابل للسحب. الإلغاء لا يُعوَّض.'
                    : 'A completed free ride pays the configured amount into the withdrawable balance. Cancelled rides are not paid.',
                style: const TextStyle(color: Color(0xFF667085)),
              ),
              const SizedBox(height: 16),
              if (rows.isEmpty)
                AdminSurfaceCard(
                  child: Text(
                    isAr
                        ? 'لا توجد تعويضات بعد.'
                        : 'No compensation entries yet.',
                  ),
                )
              else
                for (final doc in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AdminSurfaceCard(
                      child: _CompensationRow(data: doc.data(), isAr: isAr, money: money),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _CompensationRow extends StatelessWidget {
  const _CompensationRow({
    required this.data,
    required this.isAr,
    required this.money,
  });

  final Map<String, dynamic> data;
  final bool isAr;
  final NumberFormat money;

  @override
  Widget build(BuildContext context) {
    final amount = (data['amountIqd'] as num?)?.toInt() ?? 0;
    final created = data['createdAt'];
    final when = created is Timestamp ? created.toDate() : null;
    final driverName = '${data['driverName'] ?? ''}'.trim();
    final driver = driverName.isEmpty ? '${data['driverId'] ?? ''}' : driverName;
    final rideNumber = '${data['rideNumber'] ?? ''}'.trim();
    final ride = rideNumber.isEmpty ? '${data['rideId'] ?? '—'}' : rideNumber;
    final area = '${data['serviceArea'] ?? ''}'.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${money.format(amount)} ${isAr ? 'د.ع' : 'IQD'}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(isAr ? 'السائق: $driver' : 'Driver: $driver'),
        Text(isAr ? 'المشوار: $ride' : 'Ride: $ride'),
        Text(isAr ? 'منطقة الخدمة: ${area.isEmpty ? '—' : area}' : 'Service area: ${area.isEmpty ? '—' : area}'),
        if (when != null)
          Text(DateFormat.yMMMd().add_jm().format(when.toLocal())),
      ],
    );
  }
}

String _hex(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
