import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/features/customer/widgets/assigned_tuk_tuk_details.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/shared/screens/legal_content_screen.dart';
import 'package:hilla_ride/features/shared/widgets/photo_upload_tile.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

class DriverRegistrationScreen extends StatefulWidget {
  const DriverRegistrationScreen({
    super.key,
    required this.phone,
  });

  final String phone;

  @override
  State<DriverRegistrationScreen> createState() =>
      _DriverRegistrationScreenState();
}

class _DriverRegistrationScreenState extends State<DriverRegistrationScreen> {
  final _nameController = TextEditingController();
  final _plateController = TextEditingController();
  final _colorController = TextEditingController();
  final _ageController = TextEditingController();
  PickedImage? _idPhoto;
  PickedImage? _profilePhoto;
  PickedImage? _vehiclePhoto;
  String _colorKey = '';
  var _acceptedTerms = false;
  var _isSaving = false;
  String? _errorMessage;
  String _provinceId = '';
  String _districtId = '';
  String _subId = '';

  @override
  void dispose() {
    _nameController.dispose();
    _plateController.dispose();
    _colorController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _openLegal(LegalContentKind kind) async {
    final l10n = AppLocalizations.of(context)!;
    final lang = l10n.localeName.startsWith('ar') ? 'ar' : 'en';
    final config = await context.read<AppState>().appConfigService.getConfig();
    if (!mounted) return;
    await LegalContentScreen.open(
      context: context,
      kind: kind,
      config: config,
      languageCode: lang,
    );
  }

  Future<void> _pickPhoto({
    required bool isIdPhoto,
    required ImageSource source,
    bool isVehiclePhoto = false,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final image = await pickImageFile(context, source);
      if (image == null || !mounted) return;
      setState(() {
        if (isVehiclePhoto) {
          _vehiclePhoto = image;
        } else if (isIdPhoto) {
          _idPhoto = image;
        } else {
          _profilePhoto = image;
        }
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = l10n.photoPickFailed);
    }
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final auth = context.read<AppState>().authService;
    final user = auth.currentUser;
    if (user == null) return;

    final name = _nameController.text.trim();
    final age = int.tryParse(_ageController.text.trim()) ?? 0;
    if (name.isEmpty || age <= 0) {
      setState(() => _errorMessage = l10n.registrationFieldsRequired);
      return;
    }
    if (age < 18) {
      setState(() => _errorMessage = l10n.driverMinAge);
      return;
    }
    if (_plateController.text.trim().isEmpty) {
      setState(() => _errorMessage = l10n.vehiclePlateRequired);
      return;
    }
    if (_colorKey.isEmpty ||
        (_colorKey == 'other' && _colorController.text.trim().isEmpty)) {
      setState(() => _errorMessage = l10n.vehicleColorRequired);
      return;
    }
    if (_idPhoto == null || _profilePhoto == null) {
      setState(() => _errorMessage = l10n.registrationPhotosRequired);
      return;
    }
    if (!_acceptedTerms) {
      setState(() => _errorMessage = l10n.registrationTermsRequired);
      return;
    }
    if (_provinceId.isEmpty || _districtId.isEmpty || _subId.isEmpty) {
      setState(() {
        _errorMessage = l10n.localeName.startsWith('ar')
            ? 'اختر المحافظة والقضاء والناحية'
            : 'Choose governorate, district, and subdistrict';
      });
      return;
    }
    final requestedDistrictId = _districtId;
    final requestedSubDistrictId = _subId;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await user.reload();
      await user.getIdToken(true);
      if (!mounted) return;

      final storage = context.read<AppState>().storageService;
      final idPhotoUrl = await storage.uploadDriverDocument(
        uid: user.uid,
        bytes: _idPhoto!.bytes,
        fileName: 'id_photo.jpg',
      );
      final profilePhotoUrl = await storage.uploadDriverDocument(
        uid: user.uid,
        bytes: _profilePhoto!.bytes,
        fileName: 'profile_photo.jpg',
      );
      var vehiclePhotoUrl = '';
      if (_vehiclePhoto != null) {
        vehiclePhotoUrl = await storage.uploadDriverDocument(
          uid: user.uid,
          bytes: _vehiclePhoto!.bytes,
          fileName: 'vehicle_photo.jpg',
        );
      }

      await auth.saveUserProfile(
        role: UserRole.driver,
        name: name,
        age: age,
        phone: widget.phone,
      );
      if (!mounted) return;

      await context.read<AppState>().driverService.submitRegistration(
            uid: user.uid,
            phone: widget.phone,
            name: name,
            vehicleType: 'Tuk-Tuk',
            vehiclePlate: _plateController.text.trim(),
            vehicleColor: _colorKey,
            vehicleColorNote:
                _colorKey == 'other' ? _colorController.text.trim() : '',
            vehiclePhotoUrl: vehiclePhotoUrl,
            idPhotoUrl: idPhotoUrl,
            profilePhotoUrl: profilePhotoUrl,
            requestedDistrictId: requestedDistrictId,
            requestedSubDistrictId: requestedSubDistrictId,
          );
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.driverSignupSuccessTitle),
          content: Text(l10n.driverSignupSuccessMessage),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(MaterialLocalizations.of(dialogContext).okButtonLabel),
            ),
          ],
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message?.isNotEmpty == true
              ? error.message!
              : l10n.registrationSubmitFailed;
        });
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.code == 'unauthorized' ||
                  error.code == 'permission-denied'
              ? l10n.registrationStorageRulesHint
              : (error.message?.isNotEmpty == true
                  ? error.message!
                  : l10n.registrationSubmitFailed);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = l10n.registrationSubmitFailed);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.driverRegistration)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: ListView(
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(labelText: l10n.fullName),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ageController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l10n.age),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _plateController,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: l10n.vehiclePlateOptional),
            ),
            const SizedBox(height: 12),
            TukTukColorDropdown(
              colorKey: _colorKey,
              otherController: _colorController,
              isAr: l10n.localeName.startsWith('ar'),
              onColorKey: (value) => setState(() => _colorKey = value),
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: ServiceAreaCatalog.instance,
              builder: (context, _) {
                final isAr = l10n.localeName.startsWith('ar');
                final catalog = ServiceAreaCatalog.instance;
                final provinces = catalog.customerProvinces;
                final districts = _provinceId.isEmpty
                    ? const <BabilDistrict>[]
                    : catalog.customerDistrictsForProvince(_provinceId);
                final subs = districts
                    .where((d) => d.id == _districtId)
                    .expand((d) => d.subDistricts)
                    .toList();
                if (provinces.isEmpty) {
                  return Text(
                    isAr
                        ? 'جاري تحميل المناطق المفعلة'
                        : 'Loading enabled service areas',
                  );
                }
                return Column(
                  children: [
                    DropdownButtonFormField<String>(
                      value: provinces.any((p) => p.id == _provinceId)
                          ? _provinceId
                          : null,
                      decoration: InputDecoration(
                        labelText: isAr ? 'المحافظة' : 'Governorate',
                      ),
                      items: [
                        for (final province in provinces)
                          DropdownMenuItem(
                            value: province.id,
                            child: Text(isAr ? province.nameAr : province.nameEn),
                          ),
                      ],
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() {
                                _provinceId = value ?? '';
                                _districtId = '';
                                _subId = '';
                              }),
                    ),
                    const SizedBox(height: 12),
                    if (districts.isEmpty)
                      Text(isAr ? 'لا توجد أقضية مفعلة في هذه المحافظة' : 'No enabled districts in this governorate')
                    else
                    DropdownButtonFormField<String>(
                      value: districts.any((d) => d.id == _districtId)
                          ? _districtId
                          : null,
                      decoration: InputDecoration(
                        labelText: isAr ? 'القضاء' : 'District',
                      ),
                      items: [
                        for (final district in districts)
                          DropdownMenuItem(
                            value: district.id,
                            child: Text(isAr ? district.nameAr : district.nameEn),
                          ),
                      ],
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() {
                                _districtId = value ?? '';
                                _subId = '';
                              }),
                    ),
                    const SizedBox(height: 12),
                    if (subs.isEmpty)
                      Text(isAr ? 'لا توجد نواحي مفعلة في هذا القضاء' : 'No enabled subdistricts in this district')
                    else
                    DropdownButtonFormField<String>(
                      value: subs.any((s) => s.id == _subId) ? _subId : null,
                      decoration: InputDecoration(
                        labelText: isAr ? 'الناحية' : 'Subdistrict',
                      ),
                      items: [
                        for (final sub in subs)
                          DropdownMenuItem(
                            value: sub.id,
                            child: Text(isAr ? sub.nameAr : sub.nameEn),
                          ),
                      ],
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() => _subId = value ?? ''),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            PhotoUploadTile(
              label: l10n.idPhotoLabel,
              image: _idPhoto,
              onPickGallery: () => _pickPhoto(isIdPhoto: true, source: ImageSource.gallery),
              onPickCamera: () => _pickPhoto(isIdPhoto: true, source: ImageSource.camera),
            ),
            const SizedBox(height: 12),
            PhotoUploadTile(
              label: l10n.profilePhotoLabel,
              image: _profilePhoto,
              onPickGallery: () => _pickPhoto(isIdPhoto: false, source: ImageSource.gallery),
              onPickCamera: () => _pickPhoto(isIdPhoto: false, source: ImageSource.camera),
            ),
            const SizedBox(height: 12),
            PhotoUploadTile(
              label: l10n.localeName.startsWith('ar')
                  ? 'صورة التكتك (اختياري)'
                  : 'Tuk-tuk photo (optional)',
              image: _vehiclePhoto,
              onPickGallery: () => _pickPhoto(
                isIdPhoto: false,
                isVehiclePhoto: true,
                source: ImageSource.gallery,
              ),
              onPickCamera: () => _pickPhoto(
                isIdPhoto: false,
                isVehiclePhoto: true,
                source: ImageSource.camera,
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.driverTermsTitle,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.driverTermsBody),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _openLegal(LegalContentKind.terms),
                          child: Text(l10n.termsOfService),
                        ),
                        TextButton(
                          onPressed: () => _openLegal(LegalContentKind.privacy),
                          child: Text(l10n.privacyPolicy),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _acceptedTerms,
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() => _acceptedTerms = value ?? false),
                      title: Text(l10n.acceptDriverTerms),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ],
                ),
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isSaving ? null : _submit,
              child: _isSaving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.submitForApproval),
            ),
          ],
        ),
      ),
    );
  }
}

class DriverPendingScreen extends StatelessWidget {
  const DriverPendingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.hourglass_top, size: 72, color: Color(0xFF0F766E)),
              const SizedBox(height: 24),
              Text(
                l10n.pendingApprovalTitle,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.pendingApprovalBody,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DriverRejectedScreen extends StatelessWidget {
  const DriverRejectedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                l10n.rejectedTitle,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.rejectedDriverHint,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DriverBlockedScreen extends StatelessWidget {
  const DriverBlockedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.block, size: 72, color: Colors.redAccent),
              const SizedBox(height: 24),
              Text(
                l10n.accountBlockedTitle,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.driverBlockedBody,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerBlockedScreen extends StatelessWidget {
  const CustomerBlockedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.block, size: 72, color: Colors.redAccent),
              const SizedBox(height: 24),
              Text(
                l10n.accountBlockedTitle,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.customerBlockedBody,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
