import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/auth/phone_auth_credentials.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/auth/widgets/password_text_field.dart';
import 'package:hilla_ride/features/shared/widgets/photo_upload_tile.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

/// Creates one approved driver account. Existing accounts are not changed.
class AdminCreateDriverScreen extends StatefulWidget {
  const AdminCreateDriverScreen({super.key});

  @override
  State<AdminCreateDriverScreen> createState() => _AdminCreateDriverScreenState();
}

class _AdminCreateDriverScreenState extends State<AdminCreateDriverScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _age = TextEditingController();
  final _plate = TextEditingController();
  final _colorNote = TextEditingController();
  final _promo = TextEditingController(text: '5000');
  String _provinceId = '';
  String _districtId = '';
  String _subId = '';
  String _colorKey = '';
  PickedImage? _profilePhoto;
  var _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _password.dispose();
    _age.dispose();
    _plate.dispose();
    _colorNote.dispose();
    _promo.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickProfile(ImageSource source) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final image = await pickImageFile(context, source);
      if (image == null || !mounted) return;
      if (image.bytes.length > 4 * 1024 * 1024) {
        _snack(
          l10n.localeName.startsWith('ar')
              ? 'الصورة كبيرة. اختر صورة أصغر.'
              : 'That photo is too large. Choose a smaller one.',
        );
        return;
      }
      setState(() => _profilePhoto = image);
    } catch (_) {
      if (mounted) _snack(l10n.photoPickFailed);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final age = int.tryParse(_age.text.trim()) ?? 0;
    if (_name.text.trim().isEmpty) {
      _snack(l10n.nameRequired);
      return;
    }
    if (!PhoneAuthCredentials.isValidIraqiPhone(_phone.text)) {
      _snack(l10n.phoneNumberInvalid);
      return;
    }
    if (!PhoneAuthCredentials.isValidPassword(_password.text)) {
      _snack(l10n.passwordMinLength);
      return;
    }
    if (age < 18) {
      _snack(l10n.driverMinAge);
      return;
    }
    if (_colorKey.isEmpty || (_colorKey == 'other' && _colorNote.text.trim().isEmpty)) {
      _snack(l10n.vehicleColorRequired);
      return;
    }
    if (_plate.text.trim().isEmpty) {
      _snack(l10n.vehiclePlateRequired);
      return;
    }
    if (_districtId.isEmpty || _subId.isEmpty) {
      _snack(isAr ? 'اختر منطقة عمل مفعّلة' : 'Choose an active work area');
      return;
    }

    setState(() => _saving = true);
    try {
      final uid = await context.read<AppState>().adminService.createApprovedDriver(
            name: _name.text,
            phone: _phone.text,
            password: _password.text,
            age: age,
            vehicleColor: _colorKey,
            vehicleColorNote: _colorKey == 'other' ? _colorNote.text : '',
            vehiclePlate: _plate.text,
            provinceId: _provinceId,
            districtId: _districtId,
            subDistrictId: _subId,
            profilePhoto: _profilePhoto?.bytes,
            promotionalBalanceIqd: int.tryParse(_promo.text.trim()) ?? 0,
          );
      if (!mounted) return;
      Navigator.of(context).pop(uid);
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      _snack(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : (isAr ? 'تعذر إنشاء الحساب' : 'Could not create the account'),
      );
    } catch (_) {
      if (!mounted) return;
      _snack(isAr ? 'تعذر إنشاء الحساب' : 'Could not create the account');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'إضافة سائق جديد' : 'Add a new driver'),
      ),
      body: ListenableBuilder(
        listenable: ServiceAreaCatalog.instance,
        builder: (context, _) {
          final catalog = ServiceAreaCatalog.instance;
          final districts = _provinceId.isEmpty
              ? const <ServiceDistrict>[]
              : catalog.activeDistrictsForProvince(_provinceId);
          final subs = _districtId.isEmpty
              ? const <ServiceSubDistrict>[]
              : catalog.activeSubsForDistrict(_districtId);
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                isAr
                    ? 'يُنشأ الحساب مقبولاً ومفعّلاً. يسجّل السائق الدخول برقم الهاتف وكلمة المرور المؤقتة.'
                    : 'The account is created approved and active. The driver signs in with the phone number and temporary password.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.fullName,
                  prefixIcon: const Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: l10n.phoneHint,
                  prefixIcon: const Icon(Icons.phone_outlined),
                  hintText: '7701234567',
                ),
              ),
              const SizedBox(height: 12),
              PasswordTextField(
                controller: _password,
                label: isAr ? 'كلمة المرور المؤقتة' : 'Temporary password',
              ),
              const SizedBox(height: 4),
              Text(l10n.passwordMinLength, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _age,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: l10n.age,
                  prefixIcon: const Icon(Icons.cake_outlined),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('create-color'),
                initialValue: _colorKey,
                decoration: InputDecoration(
                  labelText: l10n.vehicleColor,
                  prefixIcon: const Icon(Icons.palette_outlined),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر اللون' : 'Choose a colour'),
                  ),
                  for (final option in TukTukColors.options)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(option.label(isAr)),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _colorKey = value ?? ''),
              ),
              if (_colorKey == 'other') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _colorNote,
                  decoration: InputDecoration(
                    labelText: isAr ? 'لون التكتك' : 'Tuk-tuk colour',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _plate,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: l10n.vehiclePlateOptional,
                  prefixIcon: const Icon(Icons.pin_outlined),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('create-province'),
                initialValue: _provinceId,
                decoration: InputDecoration(
                  labelText: isAr ? 'المحافظة' : 'Governorate',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر المحافظة' : 'Choose governorate'),
                  ),
                  for (final province in catalog.activeProvinces)
                    DropdownMenuItem(
                      value: province.id,
                      child: Text(
                        catalog.localizedProvinceName(province.id, isAr: isAr),
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                          _provinceId = value ?? '';
                          _districtId = '';
                          _subId = '';
                        }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('create-district-$_provinceId'),
                initialValue: districts.any((d) => d.id == _districtId) ? _districtId : '',
                decoration: InputDecoration(
                  labelText: isAr ? 'القضاء' : 'District',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر القضاء' : 'Choose district'),
                  ),
                  for (final district in districts)
                    DropdownMenuItem(
                      value: district.id,
                      child: Text(
                        catalog.localizedDistrictName(district.id, isAr: isAr),
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                          _districtId = value ?? '';
                          _subId = '';
                        }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('create-sub-$_districtId'),
                initialValue: subs.any((s) => s.id == _subId) ? _subId : '',
                decoration: InputDecoration(
                  labelText: isAr ? 'الناحية' : 'Subdistrict',
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(isAr ? 'اختر الناحية' : 'Choose subdistrict'),
                  ),
                  for (final sub in subs)
                    DropdownMenuItem(
                      value: sub.id,
                      child: Text(isAr ? sub.nameAr : sub.nameEn),
                    ),
                ],
                onChanged: _saving ? null : (value) => setState(() => _subId = value ?? ''),
              ),
              if (catalog.activeProvinces.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    isAr
                        ? 'لا توجد مناطق مفعّلة. فعّل منطقة من مناطق الخدمة.'
                        : 'No active areas. Activate one in Service Areas.',
                  ),
                ),
              const SizedBox(height: 16),
              PhotoUploadTile(
                label: isAr
                    ? 'صورة الملف الشخصي (اختياري)'
                    : 'Profile photo (optional)',
                image: _profilePhoto,
                onPickGallery: () => _pickProfile(ImageSource.gallery),
                onPickCamera: () => _pickProfile(ImageSource.camera),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const CircleAvatar(child: Icon(Icons.person_outline)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isAr
                          ? 'يمكن إنشاء الحساب وتفعيله بدون صور. إذا لم تُرفع صورة، تظهر هذه الصورة الافتراضية. يمكن تغيير الصورة لاحقاً من ملف السائق.'
                          : 'The account can be created and activated with no photos. If none is uploaded, this default avatar is shown. The photo can be added later from the driver profile.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _promo,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: isAr ? 'الرصيد الترويجي (د.ع)' : 'Promotional balance (IQD)',
                  helperText: isAr
                      ? 'غير قابل للسحب ويُستخدم لعمولة المشاوير. اتركه فارغاً أو 0 بدون رصيد.'
                      : 'Cannot be withdrawn. It pays trip commission only. Leave empty or 0 for none.',
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        isAr
                            ? 'إنشاء حساب السائق وتفعيله'
                            : 'Create and activate the driver account',
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
