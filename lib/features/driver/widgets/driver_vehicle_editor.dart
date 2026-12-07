import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/customer/widgets/assigned_tuk_tuk_details.dart';
import 'package:hilla_ride/features/shared/widgets/photo_upload_tile.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

/// Lets a driver or an admin save tuk-tuk colour, plate, and vehicle photo.
/// Identity documents are not part of this form.
Future<bool> showDriverVehicleEditor(
  BuildContext context, {
  required String driverId,
  required String vehicleColor,
  required String vehicleColorNote,
  String vehiclePlate = '',
  bool allowPlateEdit = false,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => _DriverVehicleEditorDialog(
      driverId: driverId,
      vehicleColor: vehicleColor,
      vehicleColorNote: vehicleColorNote,
      vehiclePlate: vehiclePlate,
      allowPlateEdit: allowPlateEdit,
    ),
  );
  return saved == true;
}

class _DriverVehicleEditorDialog extends StatefulWidget {
  const _DriverVehicleEditorDialog({
    required this.driverId,
    required this.vehicleColor,
    required this.vehicleColorNote,
    required this.vehiclePlate,
    required this.allowPlateEdit,
  });

  final String driverId;
  final String vehicleColor;
  final String vehicleColorNote;
  final String vehiclePlate;
  final bool allowPlateEdit;

  @override
  State<_DriverVehicleEditorDialog> createState() =>
      _DriverVehicleEditorDialogState();
}

class _DriverVehicleEditorDialogState extends State<_DriverVehicleEditorDialog> {
  late final TextEditingController _note;
  late final TextEditingController _plate;
  late String _colorKey;
  PickedImage? _photo;
  var _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final split = TukTukColors.split(widget.vehicleColor, widget.vehicleColorNote);
    _colorKey = split.key;
    _note = TextEditingController(text: split.note);
    _plate = TextEditingController(text: widget.vehiclePlate);
  }

  @override
  void dispose() {
    _note.dispose();
    _plate.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    final storage = context.read<AppState>().storageService;
    final file = await storage.pickImage(source);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    setState(() => _photo = PickedImage(bytes: bytes, fileName: 'vehicle_photo.jpg'));
  }

  Future<void> _save() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    if (_colorKey.isEmpty || (_colorKey == 'other' && _note.text.trim().isEmpty)) {
      setState(() {
        _error = isAr ? 'اختر لون التكتك' : 'Choose the tuk-tuk colour';
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final appState = context.read<AppState>();
      var photoUrl = '';
      if (_photo != null) {
        photoUrl = await appState.storageService.uploadVehiclePhoto(
          driverId: widget.driverId,
          bytes: _photo!.bytes,
        );
      }
      await appState.driverService.updateVehicleDetails(
        uid: widget.driverId,
        vehicleColor: _colorKey,
        vehicleColorNote: _colorKey == 'other' ? _note.text.trim() : '',
        vehiclePlate: widget.allowPlateEdit ? _plate.text.trim() : null,
        vehiclePhotoUrl: photoUrl,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(isAr ? 'معلومات التكتك' : 'Tuk-tuk details'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TukTukColorDropdown(
              colorKey: _colorKey,
              otherController: _note,
              isAr: isAr,
              onColorKey: (value) => setState(() => _colorKey = value),
            ),
            if (widget.allowPlateEdit) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _plate,
                decoration: InputDecoration(
                  labelText: isAr ? 'رقم اللوحة' : 'Registration number',
                ),
              ),
            ],
            const SizedBox(height: 12),
            PhotoUploadTile(
              label: isAr ? 'صورة التكتك (اختياري)' : 'Tuk-tuk photo (optional)',
              image: _photo,
              onPickGallery: () => _pick(ImageSource.gallery),
              onPickCamera: () => _pick(ImageSource.camera),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(isAr ? 'حفظ' : 'Save'),
        ),
      ],
    );
  }
}
