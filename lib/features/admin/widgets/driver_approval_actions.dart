import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

Future<bool> approveDriver(
  BuildContext context, {
  required String driverId,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final app = context.read<AppState>();
  final isAr = l10n.localeName.startsWith('ar');
  var suggested = 0;
  try {
    final config = await app.walletService.fetchConfig();
    if (config.welcomeCreditEnabled) suggested = config.registrationBonusIqd;
  } catch (_) {}
  if (!context.mounted) return false;

  final choice = await showDialog<_ApprovalChoice>(
    context: context,
    builder: (context) => _ApproveDriverDialog(
      isAr: isAr,
      suggestedAmount: suggested,
    ),
  );
  if (choice == null || !context.mounted) return false;

  final driverService = app.driverService;

  try {
    await driverService.setApprovalStatus(
      driverId: driverId,
      status: DriverApprovalStatus.approved,
      promotionalBalanceIqd: choice.amountIqd,
      provinceId: choice.provinceId,
      districtId: choice.districtId,
      subDistrictId: choice.subDistrictId,
    );
    final saved = await _savedApproval(app, driverId);
    if (!context.mounted) return false;
    if (saved != null && !saved.isApproved) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.driverApprovalFailed)),
      );
      return false;
    }
    if (saved != null && !saved.hasAssignedWorkArea) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تمت الموافقة، لكن منطقة العمل لم تُحفظ. عيّنها من تغيير منطقة العمل.'
                : 'Approved, but the work area was not saved. Set it from Change work area.',
          ),
        ),
      );
      return true;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.driverApprovedSuccess)),
    );
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.driverApprovalFailed)),
    );
    return false;
  }
}

Future<DriverProfile?> _savedApproval(AppState app, String driverId) async {
  DriverProfile? latest;
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      latest = await app.adminService.getDriver(driverId, fromServer: true);
      if (latest != null && latest.isApproved) return latest;
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
  return latest;
}

Future<void> rejectDriver(
  BuildContext context, {
  required String driverId,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.rejectDriverConfirmTitle),
      content: Text(l10n.rejectDriverConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.reject),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final driverService = context.read<AppState>().driverService;
  try {
    await driverService.setApprovalStatus(
      driverId: driverId,
      status: DriverApprovalStatus.rejected,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.driverRejectedSuccess)),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.driverApprovalFailed)),
    );
  }
}

class _ApprovalChoice {
  const _ApprovalChoice({
    required this.amountIqd,
    required this.provinceId,
    required this.districtId,
    required this.subDistrictId,
  });

  final int amountIqd;
  final String provinceId;
  final String districtId;
  final String subDistrictId;
}

class _ApproveDriverDialog extends StatefulWidget {
  const _ApproveDriverDialog({
    required this.isAr,
    required this.suggestedAmount,
  });

  final bool isAr;
  final int suggestedAmount;

  @override
  State<_ApproveDriverDialog> createState() => _ApproveDriverDialogState();
}

class _ApproveDriverDialogState extends State<_ApproveDriverDialog> {
  late final TextEditingController _amount;
  String _provinceId = '';
  String _districtId = '';
  String _subId = '';

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: widget.suggestedAmount > 0 ? '${widget.suggestedAmount}' : '',
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;

    return ListenableBuilder(
      listenable: ServiceAreaCatalog.instance,
      builder: (context, _) {
        final catalog = ServiceAreaCatalog.instance;
        final districts = _provinceId.isEmpty
            ? const <ServiceDistrict>[]
            : catalog.activeDistrictsForProvince(_provinceId);
        final subs = _districtId.isEmpty
            ? const <ServiceSubDistrict>[]
            : catalog.activeSubsForDistrict(_districtId);
        final canSave = _districtId.isNotEmpty && _subId.isNotEmpty;

        return AlertDialog(
      title: Text(isAr ? 'الموافقة على السائق' : 'Approve driver'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isAr
                    ? 'الرصيد الترويجي غير قابل للسحب ويُستخدم لعمولة المشاوير فقط. يُضاف مرة واحدة.'
                    : 'Promotional balance cannot be withdrawn and pays trip commission only. It is added once.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: isAr ? 'الرصيد الترويجي (د.ع)' : 'Promotional balance (IQD)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('approve-province'),
                initialValue: _provinceId,
                decoration: InputDecoration(
                  labelText: isAr ? 'المحافظة' : 'Governorate',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر المحافظة' : 'Choose governorate'),
                  ),
                  for (final p in catalog.activeProvinces)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(catalog.localizedProvinceName(p.id, isAr: isAr)),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _provinceId = value ?? '';
                  _districtId = '';
                  _subId = '';
                }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('approve-district-$_provinceId'),
                initialValue: districts.any((d) => d.id == _districtId) ? _districtId : '',
                decoration: InputDecoration(
                  labelText: isAr ? 'القضاء' : 'District',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر القضاء' : 'Choose district'),
                  ),
                  for (final d in districts)
                    DropdownMenuItem(
                      value: d.id,
                      child: Text(catalog.localizedDistrictName(d.id, isAr: isAr)),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _districtId = value ?? '';
                  _subId = '';
                }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('approve-sub-$_districtId'),
                initialValue: subs.any((s) => s.id == _subId) ? _subId : '',
                decoration: InputDecoration(
                  labelText: isAr ? 'الناحية' : 'Subdistrict',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر الناحية' : 'Choose subdistrict'),
                  ),
                  for (final s in subs)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(isAr ? s.nameAr : s.nameEn),
                    ),
                ],
                onChanged: (value) => setState(() => _subId = value ?? ''),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: canSave
              ? () => Navigator.pop(
                    context,
                    _ApprovalChoice(
                      amountIqd: int.tryParse(_amount.text.trim()) ?? 0,
                      provinceId: _provinceId,
                      districtId: _districtId,
                      subDistrictId: _subId,
                    ),
                  )
              : null,
          child: Text(isAr ? 'موافقة' : 'Approve'),
        ),
      ],
    );
      },
    );
  }
}
