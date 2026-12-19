import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_config_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/utils/app_update_policy.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:provider/provider.dart';

class AdminAppUpdatesPage extends StatelessWidget {
  const AdminAppUpdatesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppState>().appConfigService;
    return StreamBuilder<AppRemoteConfig>(
      stream: config.watchConfig(),
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return const Center(child: CircularProgressIndicator());
        return _UpdateEditor(config: data);
      },
    );
  }
}

class _UpdateEditor extends StatefulWidget {
  const _UpdateEditor({required this.config});

  final AppRemoteConfig config;

  @override
  State<_UpdateEditor> createState() => _UpdateEditorState();
}

class _UpdateEditorState extends State<_UpdateEditor> {
  late AppUpdateMode _androidMode;
  late AppUpdateMode _iosMode;
  late AppUpdateMode _driverAndroidMode;
  late AppUpdateMode _driverIosMode;
  late bool _driverEnforcementEnabled;
  late bool _androidConfirmed;
  late bool _iosConfirmed;
  late final TextEditingController _androidLatestVersion;
  late final TextEditingController _iosLatestVersion;
  late final TextEditingController _androidLatestBuild;
  late final TextEditingController _iosLatestBuild;
  late final TextEditingController _androidMinimum;
  late final TextEditingController _iosMinimum;
  late final TextEditingController _androidUrl;
  late final TextEditingController _iosUrl;
  late final TextEditingController _androidMandatoryAr;
  late final TextEditingController _androidMandatoryEn;
  late final TextEditingController _iosMandatoryAr;
  late final TextEditingController _iosMandatoryEn;
  late final TextEditingController _androidOptionalAr;
  late final TextEditingController _androidOptionalEn;
  late final TextEditingController _iosOptionalAr;
  late final TextEditingController _iosOptionalEn;
  late final TextEditingController _driverMinAndroid;
  late final TextEditingController _driverMinIos;
  late final TextEditingController _driverMandatoryAr;
  late final TextEditingController _driverMandatoryEn;
  var _saving = false;
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    _androidLatestVersion = TextEditingController();
    _iosLatestVersion = TextEditingController();
    _androidLatestBuild = TextEditingController();
    _iosLatestBuild = TextEditingController();
    _androidMinimum = TextEditingController();
    _iosMinimum = TextEditingController();
    _androidUrl = TextEditingController();
    _iosUrl = TextEditingController();
    _androidMandatoryAr = TextEditingController();
    _androidMandatoryEn = TextEditingController();
    _iosMandatoryAr = TextEditingController();
    _iosMandatoryEn = TextEditingController();
    _androidOptionalAr = TextEditingController();
    _androidOptionalEn = TextEditingController();
    _iosOptionalAr = TextEditingController();
    _iosOptionalEn = TextEditingController();
    _driverMinAndroid = TextEditingController();
    _driverMinIos = TextEditingController();
    _driverMandatoryAr = TextEditingController();
    _driverMandatoryEn = TextEditingController();
    _apply(widget.config);
  }

  void _apply(AppRemoteConfig config) {
    _androidMode = config.androidUpdateMode;
    _iosMode = config.iosUpdateMode;
    _driverAndroidMode = config.driverAndroidUpdateMode;
    _driverIosMode = config.driverIosUpdateMode;
    _driverEnforcementEnabled = config.driverUpdateEnforcementEnabled;
    _androidConfirmed = config.androidStoreConfirmed;
    _iosConfirmed = config.iosStoreConfirmed;
    _androidLatestVersion.text = config.androidLatestVersion;
    _iosLatestVersion.text = config.iosLatestVersion;
    _androidLatestBuild.text = '${config.androidLatestBuild}';
    _iosLatestBuild.text = '${config.iosLatestBuild}';
    _androidMinimum.text = '${config.minAndroidBuild}';
    _iosMinimum.text = '${config.minIosBuild}';
    _androidUrl.text = config.androidStoreUrl;
    _iosUrl.text = config.iosStoreUrl;
    _androidMandatoryAr.text = config.androidMandatoryMessageAr;
    _androidMandatoryEn.text = config.androidMandatoryMessageEn;
    _iosMandatoryAr.text = config.iosMandatoryMessageAr;
    _iosMandatoryEn.text = config.iosMandatoryMessageEn;
    _androidOptionalAr.text = config.androidOptionalMessageAr;
    _androidOptionalEn.text = config.androidOptionalMessageEn;
    _iosOptionalAr.text = config.iosOptionalMessageAr;
    _iosOptionalEn.text = config.iosOptionalMessageEn;
    _driverMinAndroid.text = '${config.driverMinAndroidBuild}';
    _driverMinIos.text = '${config.driverMinIosBuild}';
    _driverMandatoryAr.text = config.driverMandatoryMessageAr;
    _driverMandatoryEn.text = config.driverMandatoryMessageEn;
    _loaded = true;
  }

  @override
  void didUpdateWidget(covariant _UpdateEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_loaded || _saving) return;
  }

  @override
  void dispose() {
    for (final controller in [
      _androidLatestVersion,
      _iosLatestVersion,
      _androidLatestBuild,
      _iosLatestBuild,
      _androidMinimum,
      _iosMinimum,
      _androidUrl,
      _iosUrl,
      _androidMandatoryAr,
      _androidMandatoryEn,
      _iosMandatoryAr,
      _iosMandatoryEn,
      _androidOptionalAr,
      _androidOptionalEn,
      _iosOptionalAr,
      _iosOptionalEn,
      _driverMinAndroid,
      _driverMinIos,
      _driverMandatoryAr,
      _driverMandatoryEn,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int _int(TextEditingController controller) =>
      int.tryParse(controller.text.trim()) ?? 0;

  Future<void> _disableEnforcement() async {
    setState(() {
      _androidMode = AppUpdateMode.off;
      _iosMode = AppUpdateMode.off;
      _driverEnforcementEnabled = false;
      _driverAndroidMode = AppUpdateMode.off;
      _driverIosMode = AppUpdateMode.off;
      _androidConfirmed = false;
      _iosConfirmed = false;
      _androidMinimum.text = '0';
      _iosMinimum.text = '0';
      _driverMinAndroid.text = '0';
      _driverMinIos.text = '0';
    });
    await _save();
  }

  Future<void> _save() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    if (!canActivateMandatoryUpdate(
      androidMode: _androidMode,
      iosMode: _iosMode,
      androidStoreConfirmed: _androidConfirmed,
      iosStoreConfirmed: _iosConfirmed,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'التحديث الإجباري يُفعّل فقط بعد تأكيد توفر الإصدار في متجرَي Google Play وApp Store.'
                : 'Mandatory updates can be turned on only after the release is confirmed on both Google Play and the App Store.',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final appState = context.read<AppState>();
      final service = appState.appConfigService;
      final latest = await service.getConfig();
      final androidMinimum = _int(_androidMinimum);
      final iosMinimum = _int(_iosMinimum);
      final next = latest.copyWith(
        androidUpdateMode: _androidMode,
        iosUpdateMode: _iosMode,
        androidLatestVersion: _androidLatestVersion.text.trim(),
        iosLatestVersion: _iosLatestVersion.text.trim(),
        androidLatestBuild: _int(_androidLatestBuild),
        iosLatestBuild: _int(_iosLatestBuild),
        minAndroidBuild: _androidMode == AppUpdateMode.mandatory ? androidMinimum : 0,
        minIosBuild: _iosMode == AppUpdateMode.mandatory ? iosMinimum : 0,
        androidStoreConfirmed: _androidConfirmed,
        iosStoreConfirmed: _iosConfirmed,
        androidStoreUrl: _androidUrl.text.trim(),
        iosStoreUrl: _iosUrl.text.trim(),
        androidMandatoryMessageAr: _androidMandatoryAr.text.trim(),
        androidMandatoryMessageEn: _androidMandatoryEn.text.trim(),
        iosMandatoryMessageAr: _iosMandatoryAr.text.trim(),
        iosMandatoryMessageEn: _iosMandatoryEn.text.trim(),
        androidOptionalMessageAr: _androidOptionalAr.text.trim(),
        androidOptionalMessageEn: _androidOptionalEn.text.trim(),
        iosOptionalMessageAr: _iosOptionalAr.text.trim(),
        iosOptionalMessageEn: _iosOptionalEn.text.trim(),
        forceUpdateMessageAr: _androidMandatoryAr.text.trim(),
        forceUpdateMessageEn: _androidMandatoryEn.text.trim(),
        driverUpdateEnforcementEnabled: _driverEnforcementEnabled,
        driverAndroidUpdateMode: _driverAndroidMode,
        driverIosUpdateMode: _driverIosMode,
        driverMinAndroidBuild:
            _driverAndroidMode == AppUpdateMode.mandatory ? _int(_driverMinAndroid) : 0,
        driverMinIosBuild:
            _driverIosMode == AppUpdateMode.mandatory ? _int(_driverMinIos) : 0,
        driverMandatoryMessageAr: _driverMandatoryAr.text.trim(),
        driverMandatoryMessageEn: _driverMandatoryEn.text.trim(),
      );
      final admin = await appState.authService.getCurrentProfile();
      await service.saveAppConfig(next, adminUser: admin);
      if (!mounted) return;
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم حفظ التحديثات' : 'Update settings saved')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
      children: [
        Text(
          isAr ? 'تحديثات العملاء (الحجز)' : 'Customer updates (booking)',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF101828),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'التحديث الإجباري يُحفظ فقط بعد تأكيد الإصدار في Google Play وApp Store. لا يقطع المشوار الحالي.'
              : 'Mandatory updates can be saved only after both Google Play and the App Store list the release. An active trip is not interrupted.',
        ),
        const SizedBox(height: 12),
        AdminGuideNote(
          tone: AdminGuideNoteTone.caution,
          text: isAr
              ? 'الحفظ يُرفض إذا اخترت «إجباري» قبل تأكيد المتجرين معاً.'
              : 'Save is rejected if you choose Mandatory before both stores are confirmed.',
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _PlatformCard(
                title: 'Android',
                mode: _androidMode,
                confirmed: _androidConfirmed,
                latestVersion: _androidLatestVersion,
                latestBuild: _androidLatestBuild,
                minimumBuild: _androidMinimum,
                storeUrl: _androidUrl,
                mandatoryAr: _androidMandatoryAr,
                mandatoryEn: _androidMandatoryEn,
                optionalAr: _androidOptionalAr,
                optionalEn: _androidOptionalEn,
                isAr: isAr,
                onMode: (mode) => setState(() => _androidMode = mode),
                onConfirmed: (value) => setState(() => _androidConfirmed = value),
              ),
              _PlatformCard(
                title: 'iOS',
                mode: _iosMode,
                confirmed: _iosConfirmed,
                latestVersion: _iosLatestVersion,
                latestBuild: _iosLatestBuild,
                minimumBuild: _iosMinimum,
                storeUrl: _iosUrl,
                mandatoryAr: _iosMandatoryAr,
                mandatoryEn: _iosMandatoryEn,
                optionalAr: _iosOptionalAr,
                optionalEn: _iosOptionalEn,
                isAr: isAr,
                onMode: (mode) => setState(() => _iosMode = mode),
                onConfirmed: (value) => setState(() => _iosConfirmed = value),
              ),
            ];
            if (constraints.maxWidth < 800) {
              return Column(
                children: [
                  cards[0],
                  const SizedBox(height: 12),
                  cards[1],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 12),
                Expanded(child: cards[1]),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Text(
          isAr ? 'تحديثات السائقين (منفصلة)' : 'Driver updates (separate)',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF101828),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'معطّل افتراضياً. عند التفعيل يُفرض الحد الأدنى على السائقين فقط (الخادم + التطبيق). العملاء يبقون على إعدادات القسم أعلاه.'
              : 'Off by default. When enabled, minimum builds apply to drivers only (server + app). Customers use the section above.',
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(isAr ? 'تفعيل فرض التحديث للسائقين' : 'Enable driver update enforcement'),
          subtitle: Text(
            isAr
                ? 'إيقاف هذا المفتاح يعطّل الفرض فوراً بعد الحفظ.'
                : 'Turning this off disables driver enforcement immediately after save.',
          ),
          value: _driverEnforcementEnabled,
          onChanged: (value) => setState(() => _driverEnforcementEnabled = value),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _PlatformCard(
                title: isAr ? 'سائق Android' : 'Driver Android',
                mode: _driverAndroidMode,
                confirmed: true,
                latestVersion: _androidLatestVersion,
                latestBuild: _androidLatestBuild,
                minimumBuild: _driverMinAndroid,
                storeUrl: _androidUrl,
                mandatoryAr: _driverMandatoryAr,
                mandatoryEn: _driverMandatoryEn,
                optionalAr: _androidOptionalAr,
                optionalEn: _androidOptionalEn,
                isAr: isAr,
                hideOptional: true,
                hideConfirmed: true,
                hideLatest: true,
                onMode: (mode) => setState(() => _driverAndroidMode = mode),
                onConfirmed: (_) {},
              ),
              _PlatformCard(
                title: isAr ? 'سائق iOS' : 'Driver iOS',
                mode: _driverIosMode,
                confirmed: true,
                latestVersion: _iosLatestVersion,
                latestBuild: _iosLatestBuild,
                minimumBuild: _driverMinIos,
                storeUrl: _iosUrl,
                mandatoryAr: _driverMandatoryAr,
                mandatoryEn: _driverMandatoryEn,
                optionalAr: _iosOptionalAr,
                optionalEn: _iosOptionalEn,
                isAr: isAr,
                hideOptional: true,
                hideConfirmed: true,
                hideLatest: true,
                onMode: (mode) => setState(() => _driverIosMode = mode),
                onConfirmed: (_) {},
              ),
            ];
            if (constraints.maxWidth < 800) {
              return Column(
                children: [
                  cards[0],
                  const SizedBox(height: 12),
                  cards[1],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 12),
                Expanded(child: cards[1]),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        AdminGuideNote(
          tone: AdminGuideNoteTone.ok,
          text: isAr
              ? 'بعد ظهور 1.1.4 في Play وApp Store: فعّل مربعي التأكيد ثم احفظ. لا تفعّل قبل موافقة النشر.'
              : 'After 1.1.4 is listed on Play and the App Store: confirm both boxes then save. Do not enable before a publish approval.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(isAr ? 'حفظ' : 'Save'),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF101828),
                side: const BorderSide(color: AdminChrome.inputBorder),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _saving ? null : _disableEnforcement,
              child: Text(
                isAr ? 'إيقاف التحديث الإجباري فوراً' : 'Turn mandatory updates off now',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const _VersionAdoption(),
      ],
    );
  }
}

class _VersionAdoption extends StatelessWidget {
  const _VersionAdoption();

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final query = FirebaseFirestore.instance
        .collection('users')
        .orderBy('appBuildSeenAt', descending: true)
        .limit(300);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        final counts = <String, int>{};
        for (final doc in snapshot.data?.docs ?? const []) {
          final data = doc.data();
          final platform = '${data['appPlatform'] ?? ''}';
          final build = '${data['appBuild'] ?? ''}';
          if (platform.isEmpty || build.isEmpty) continue;
          final key = '$platform $build';
          counts[key] = (counts[key] ?? 0) + 1;
        }
        final lines = counts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'من حدّث التطبيق' : 'Who has updated',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'تظهر هنا الحسابات التي فتحت الإصدار 176 أو أحدث. التطبيقات المنشورة حالياً لا ترسل رقم البناء، لذلك لا تُحسب ضمن القديم حتى تفتح الإصدار الجديد.'
                      : 'Accounts that opened build 176 or later appear here. The apps in the stores today do not report a build number.',
                ),
                const SizedBox(height: 8),
                if (snapshot.hasError)
                  Text('${snapshot.error}')
                else if (lines.isEmpty)
                  Text(isAr ? 'لا توجد تقارير بعد.' : 'No reports yet.')
                else
                  for (final line in lines.take(12))
                    Text('${line.key}: ${line.value}'),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlatformCard extends StatelessWidget {
  const _PlatformCard({
    required this.title,
    required this.mode,
    required this.confirmed,
    required this.latestVersion,
    required this.latestBuild,
    required this.minimumBuild,
    required this.storeUrl,
    required this.mandatoryAr,
    required this.mandatoryEn,
    required this.optionalAr,
    required this.optionalEn,
    required this.isAr,
    required this.onMode,
    required this.onConfirmed,
    this.hideOptional = false,
    this.hideConfirmed = false,
    this.hideLatest = false,
    this.hideStoreUrl = false,
  });

  final String title;
  final AppUpdateMode mode;
  final bool confirmed;
  final TextEditingController latestVersion;
  final TextEditingController latestBuild;
  final TextEditingController minimumBuild;
  final TextEditingController storeUrl;
  final TextEditingController mandatoryAr;
  final TextEditingController mandatoryEn;
  final TextEditingController optionalAr;
  final TextEditingController optionalEn;
  final bool isAr;
  final ValueChanged<AppUpdateMode> onMode;
  final ValueChanged<bool> onConfirmed;
  final bool hideOptional;
  final bool hideConfirmed;
  final bool hideLatest;
  final bool hideStoreUrl;

  @override
  Widget build(BuildContext context) {
    return AdminSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<AppUpdateMode>(
            // ignore: deprecated_member_use
            value: mode,
            decoration: AdminChrome.field(
              isAr ? 'نوع التحديث' : 'Update type',
            ),
            items: [
              DropdownMenuItem(
                value: AppUpdateMode.off,
                child: Text(isAr ? 'متوقف' : 'Off'),
              ),
              DropdownMenuItem(
                value: AppUpdateMode.optional,
                child: Text(isAr ? 'اختياري' : 'Optional'),
              ),
              DropdownMenuItem(
                value: AppUpdateMode.mandatory,
                child: Text(isAr ? 'إجباري' : 'Mandatory'),
              ),
            ],
            onChanged: (value) => onMode(value ?? AppUpdateMode.off),
          ),
          if (!hideConfirmed)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                isAr
                    ? 'الإصدار متوفر في متجر بلد المستخدم'
                    : 'Release is available in the user\'s store country',
              ),
              value: confirmed,
              activeThumbColor: AdminChrome.success,
              onChanged: onConfirmed,
            ),
          if (!hideLatest) ...[
            const SizedBox(height: 4),
            TextField(
              controller: latestVersion,
              decoration: AdminChrome.field(
                isAr ? 'أحدث إصدار' : 'Latest version',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: latestBuild,
              keyboardType: TextInputType.number,
              decoration: AdminChrome.field(
                isAr ? 'رقم بناء أحدث إصدار' : 'Latest build number',
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: minimumBuild,
            keyboardType: TextInputType.number,
            decoration: AdminChrome.field(
              isAr ? 'أدنى بناء مدعوم' : 'Minimum supported build',
            ),
          ),
          if (!hideStoreUrl) ...[
            const SizedBox(height: 8),
            TextField(
              controller: storeUrl,
              decoration: AdminChrome.field(
                isAr ? 'رابط المتجر' : 'Store link',
              ),
            ),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: mandatoryAr,
            maxLines: 2,
            decoration: AdminChrome.field(
              isAr ? 'رسالة التحديث الإجباري' : 'Mandatory message (Arabic)',
            ),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              isAr ? 'رسائل إضافية' : 'Additional messages',
              style: const TextStyle(fontSize: 14),
            ),
            children: [
              TextField(
                controller: mandatoryEn,
                maxLines: 2,
                decoration: AdminChrome.field(
                  isAr
                      ? 'رسالة التحديث الإجباري بالإنجليزية'
                      : 'Mandatory message (English)',
                ),
              ),
              const SizedBox(height: 8),
              if (!hideOptional) ...[
                TextField(
                  controller: optionalAr,
                  maxLines: 2,
                  decoration: AdminChrome.field(
                    isAr ? 'رسالة التحديث الاختياري' : 'Optional message (Arabic)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: optionalEn,
                  maxLines: 2,
                  decoration: AdminChrome.field(
                    isAr
                        ? 'رسالة التحديث الاختياري بالإنجليزية'
                        : 'Optional message (English)',
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
