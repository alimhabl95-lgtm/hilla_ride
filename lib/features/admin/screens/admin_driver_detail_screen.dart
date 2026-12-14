import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/auth/auth_error_messages.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/app_services.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/models/tuk_tuk_color.dart';
import 'package:hilla_ride/features/admin/screens/admin_ride_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_actions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_account_control_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_district_panel.dart';
import 'package:hilla_ride/features/admin/widgets/driver_approval_actions.dart';
import 'package:hilla_ride/features/driver/widgets/driver_vehicle_editor.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:hilla_ride/features/shared/widgets/firebase_driver_photo_image.dart';
import 'package:hilla_ride/features/shared/widgets/photo_upload_tile.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hilla_ride/features/shared/widgets/ride_earnings_summary.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AdminDriverDetailScreen extends StatefulWidget {
  const AdminDriverDetailScreen({
    super.key,
    required this.driver,
    this.isManager = false,
    this.onApproved,
  });

  final DriverProfile driver;
  final bool isManager;
  final ValueChanged<String>? onApproved;

  @override
  State<AdminDriverDetailScreen> createState() =>
      _AdminDriverDetailScreenState();
}

class _AdminDriverDetailScreenState extends State<AdminDriverDetailScreen> {
  Stream<DriverProfile?>? _driverStream;
  Stream<List<Ride>>? _ridesStream;
  Future<AppUser?>? _userFuture;
  var _uploadingPhoto = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final admin = context.read<AppState>().adminService;
    _userFuture ??= admin.getUser(widget.driver.uid);
    _driverStream ??= admin.watchDriver(widget.driver.uid).distinct((previous, next) {
      return previous?.adminListSignature() == next?.adminListSignature();
    });
    _ridesStream ??= admin.watchRidesForDriver(widget.driver.uid);
  }

  Future<void> _changeProfilePhoto(String driverId, bool isAr) async {
    if (_uploadingPhoto) return;
    final image = await pickImageFile(context, ImageSource.gallery);
    if (image == null || !mounted) return;
    if (image.bytes.length > 4 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'الصورة كبيرة. اختر صورة أصغر.'
                : 'That photo is too large. Choose a smaller one.',
          ),
        ),
      );
      return;
    }
    setState(() => _uploadingPhoto = true);
    try {
      await context.read<AppState>().adminService.setDriverProfilePhoto(
            driverId: driverId,
            profilePhoto: image.bytes,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'تم تحديث الصورة الشخصية' : 'Profile photo updated'),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message?.trim().isNotEmpty == true
                ? error.message!.trim()
                : (isAr ? 'تعذر رفع الصورة' : 'Could not upload the photo'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'تعذر رفع الصورة' : 'Could not upload the photo'),
        ),
      );
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _setBlocked(
    BuildContext context,
    DriverService driverService,
    String driverId,
    bool blocked,
    bool isAr,
  ) async {
    try {
      await driverService.setDriverBlocked(
        driverId: driverId,
        blocked: blocked,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            blocked
                ? (isAr ? 'تم حظر السائق' : 'Driver blocked')
                : (isAr ? 'تم إلغاء الحظر' : 'Driver unblocked'),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      final missing = error is StateError && error.message == 'driver_profile_missing';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing
                ? (isAr
                    ? 'لا يوجد ملف سائق لتحديثه.'
                    : 'No driver file exists to update.')
                : '$error',
          ),
        ),
      );
    }
  }

  Future<void> _editDetails(BuildContext context, DriverProfile driver) async {
    if (!driver.hasDriverRecord) return;
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final name = TextEditingController(text: driver.name);
    final vehicleType = TextEditingController(text: driver.vehicleType);
    final plate = TextEditingController(text: driver.vehiclePlate);
    final license = TextEditingController(text: driver.licenseNumber);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'تعديل البيانات' : 'Edit driver information'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: l10n.driverNameLabel),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: vehicleType,
                  decoration: InputDecoration(labelText: l10n.vehicleType),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: plate,
                  decoration: InputDecoration(labelText: l10n.vehiclePlate),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: license,
                  decoration: InputDecoration(labelText: l10n.licenseNumber),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    final nextName = name.text.trim();
    final nextType = vehicleType.text.trim();
    final nextPlate = plate.text.trim();
    final nextLicense = license.text.trim();
    name.dispose();
    vehicleType.dispose();
    plate.dispose();
    license.dispose();
    if (saved != true || !context.mounted) return;
    if (nextName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'الاسم مطلوب' : 'Name is required')),
      );
      return;
    }
    try {
      await context.read<AppState>().driverService.updateProfile(
            uid: driver.uid,
            name: nextName,
            vehicleType: nextType,
            vehiclePlate: nextPlate,
            licenseNumber: nextLicense,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تم حفظ البيانات' : 'Details saved')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  Future<void> _confirmArchive(BuildContext context, DriverProfile driver) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'أرشفة حساب السائق؟' : 'Archive this driver account?'),
        content: Text(
          isAr
              ? 'سيختفي السائق من القائمة ولن يستلم طلبات جديدة. رصيد المحفظة وسجل الرحلات يبقى كما هو.'
              : 'The driver will leave the list and will not receive new ride requests. Wallet balance and trip history stay unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'أرشفة' : 'Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await context.read<AppState>().adminService.archiveDriver(driver.uid);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'تمت أرشفة السائق' : 'Driver archived'),
        ),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, DriverProfile driver) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.removeDriverConfirmTitle),
        content: Text(l10n.removeDriverConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.removeDriver),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final isAr = l10n.localeName.startsWith('ar');
    final navigator = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(
                child: Text(isAr ? 'جاري حذف الحساب…' : 'Deleting account…'),
              ),
            ],
          ),
        ),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) return;
    try {
      await context.read<AppState>().adminService.removeDriver(driver.uid);
      if (!context.mounted) return;
      navigator.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.driverRemoved)),
      );
      navigator.pop();
    } on FirebaseFunctionsException catch (error) {
      if (!context.mounted) return;
      navigator.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(adminDeleteErrorMessage(error, l10n))),
      );
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      navigator.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message?.isNotEmpty == true
                ? error.message!
                : l10n.removeDriverFailed,
          ),
        ),
      );
    } on StateError catch (error) {
      if (!context.mounted) return;
      navigator.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!context.mounted) return;
      navigator.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.removeDriverFailed)),
      );
    }
  }

  Future<void> _toggleFakeDriver(BuildContext context, DriverProfile driver) async {
    if (!widget.isManager || !driver.isFakeDriver) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      await context.read<AppState>().adminService.setFakeDriverOnline(
            driverId: driver.uid,
            isOnline: !driver.isOnline,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            driver.isOnline ? l10n.fakeDriverDeactivated : l10n.fakeDriverActivated,
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  List<Widget> _driverRideSlivers({
    required BuildContext context,
    required AppLocalizations l10n,
    required bool isAr,
    required FareService fareService,
    required String title,
    required String emptyLabel,
    required List<Ride> rides,
    required bool cancelled,
  }) {
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        sliver: SliverToBoxAdapter(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      if (rides.isEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          sliver: SliverToBoxAdapter(child: Text(emptyLabel)),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          sliver: SliverList.separated(
            itemCount: rides.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final ride = rides[index];
              final when = cancelled
                  ? (ride.cancelledAt ?? ride.createdAt)
                  : (ride.completedAt ?? ride.createdAt);
              final dateLabel = when == null
                  ? ''
                  : DateFormat.yMMMd(l10n.localeName).add_jm().format(when);
              final statusLabel = cancelled
                  ? ride.cancellationLabel(isAr: isAr)
                  : ride.status == RideStatus.completed
                      ? (isAr ? 'مكتملة' : 'Completed')
                      : ride.status.name;
              final number = ride.rideNumber.isNotEmpty
                  ? '${l10n.rideNumberLabel(ride.rideNumber)} • '
                  : '';

              return Card(
                child: ListTile(
                  title: Text(
                    '$number${ride.pickupLabel} → ${ride.destinationLabel}',
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$statusLabel • ${fareService.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}${dateLabel.isEmpty ? '' : '\n$dateLabel'}',
                      ),
                      RideEarningsSummary(ride: ride),
                    ],
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AdminRideDetailScreen(ride: ride),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const fareService = FareService();
    final driverService = context.read<AppState>().driverService;

    return FutureBuilder<AppUser?>(
      future: _userFuture,
      builder: (context, userSnapshot) {
        return StreamBuilder<DriverProfile?>(
          stream: _driverStream,
          builder: (context, driverSnapshot) {
            final stored = driverSnapshot.data;
            final driver = stored ?? widget.driver;
            final user = userSnapshot.data;
            final displayName = driver.name.trim().isNotEmpty
                ? driver.name.trim()
                : (user?.name.trim().isNotEmpty == true
                    ? user!.name.trim()
                    : l10n.unnamedDriver);
            final displayPhone = driver.phone.trim().isNotEmpty
                ? driver.phone.trim()
                : (user?.phone.trim() ?? '');
            final lastReceived = driver.lastProfitReceivedAt;
            final isAr = l10n.localeName.startsWith('ar');

            return Scaffold(
              appBar: AppBar(
                title: Text(isAr ? 'ملف السائق' : 'Driver profile'),
              ),
              body: StreamBuilder<List<Ride>>(
                stream: _ridesStream,
                builder: (context, rideSnapshot) {
                  final rides = rideSnapshot.data ?? const <Ride>[];
                  final completed = rides
                      .where((ride) => ride.status == RideStatus.completed)
                      .toList();
                  final cancelled = rides
                      .where((ride) => ride.status == RideStatus.cancelled)
                      .toList();
                  final other = rides
                      .where(
                        (ride) =>
                            ride.status != RideStatus.completed &&
                            ride.status != RideStatus.cancelled,
                      )
                      .toList();

                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (driver.profilePhotoUrl.isEmpty) ...[
                                        const CircleAvatar(
                                          radius: 28,
                                          child: Icon(Icons.person_outline),
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                      Expanded(
                                        child: Text(
                                          displayName,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (driver.hasDriverRecord) ...[
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Icon(
                                          driver.isOnline
                                              ? Icons.circle
                                              : Icons.circle_outlined,
                                          size: 14,
                                          color: driver.isOnline
                                              ? const Color(0xFF16A34A)
                                              : const Color(0xFF98A2B3),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          driver.isOnline
                                              ? (isAr ? 'متصل' : 'Online')
                                              : (isAr ? 'غير متصل' : 'Offline'),
                                          style: TextStyle(
                                            color: driver.isOnline
                                                ? const Color(0xFF16A34A)
                                                : const Color(0xFF98A2B3),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.phone_outlined,
                                        size: 18,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        displayPhone.isNotEmpty
                                            ? '${l10n.phoneHint}: $displayPhone'
                                            : '${l10n.phoneHint}: —',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall,
                                      ),
                                    ],
                                  ),
                                  if (user != null && user.age > 0) ...[
                                    const SizedBox(height: 6),
                                    Text('${l10n.age}: ${user.age}'),
                                  ],
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      _StatTile(
                                        label: isAr ? 'رصيد المحفظة' : 'Wallet balance',
                                        value: fareService.formatIqd(
                                          driver.walletBalanceIqd,
                                          locale: l10n.localeName,
                                        ),
                                      ),
                                      _StatTile(
                                        label: l10n.completedRidesCount,
                                        value: '${driver.completedRidesCount}',
                                      ),
                                      _StatTile(
                                        label: l10n.cancelledRidesCount,
                                        value: '${driver.cancelledRidesCount}',
                                      ),
                                      _StatTile(
                                        label: isAr ? 'التقييم' : 'Rating',
                                        value: driver.ratingCount <= 0
                                            ? (isAr ? 'لا يوجد' : 'None yet')
                                            : '${driver.rating.toStringAsFixed(1)} (${driver.ratingCount})',
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    l10n.localeName.startsWith('ar')
                                        ? 'المعلومات والوثائق'
                                        : 'Personal information and documents',
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${l10n.licenseNumber}: ${driver.licenseNumber.isEmpty ? '—' : driver.licenseNumber}',
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      _DocumentTile(
                                        title: l10n.localeName.startsWith('ar')
                                            ? 'الصورة الشخصية'
                                            : 'Profile photo',
                                        child: driver.profilePhotoUrl.isEmpty
                                            ? const ColoredBox(
                                                color: Color(0xFFF2F4F7),
                                                child: Center(
                                                  child: Icon(
                                                    Icons.person_outline,
                                                    size: 48,
                                                  ),
                                                ),
                                              )
                                            : FirebaseDriverPhotoImage(
                                                driverId: driver.uid,
                                                fileName: 'profile_photo.jpg',
                                                imageUrl: driver.profilePhotoUrl,
                                                forAdmin: true,
                                              ),
                                        onOpen: driver.profilePhotoUrl.isEmpty
                                            ? () {}
                                            : () => showDriverPhotoPreview(
                                                  context,
                                                  driverId: driver.uid,
                                                  fileName: 'profile_photo.jpg',
                                                  imageUrl:
                                                      driver.profilePhotoUrl,
                                                  title: l10n.localeName
                                                          .startsWith('ar')
                                                      ? 'الصورة الشخصية'
                                                      : 'Profile photo',
                                                ),
                                      ),
                                      _DocumentTile(
                                        title: l10n.localeName.startsWith('ar')
                                            ? 'وثيقة الهوية'
                                            : 'Identity document',
                                        child: FirebaseDriverPhotoImage(
                                          driverId: driver.uid,
                                          fileName: 'id_photo.jpg',
                                          imageUrl: driver.idPhotoUrl,
                                          forAdmin: true,
                                        ),
                                        onOpen: () => showDriverPhotoPreview(
                                          context,
                                          driverId: driver.uid,
                                          fileName: 'id_photo.jpg',
                                          imageUrl: driver.idPhotoUrl,
                                          title: l10n.localeName.startsWith('ar')
                                              ? 'وثيقة الهوية'
                                              : 'Identity document',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${driver.vehiclePlate.isEmpty ? '—' : driver.vehiclePlate} • '
                                    '${driver.vehicleType.isEmpty ? '—' : driver.vehicleType} • '
                                    '${driver.vehicleColor.isEmpty ? '—' : TukTukColors.label(stored: driver.vehicleColor, note: driver.vehicleColorNote, isAr: l10n.localeName.startsWith('ar'))}',
                                  ),
                                  const SizedBox(height: 8),
                                  if (driver.hasDriverRecord)
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: _uploadingPhoto
                                              ? null
                                              : () => _changeProfilePhoto(
                                                    driver.uid,
                                                    isAr,
                                                  ),
                                          icon: _uploadingPhoto
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                )
                                              : const Icon(
                                                  Icons.account_circle_outlined,
                                                ),
                                          label: Text(
                                            isAr
                                                ? 'رفع أو تغيير الصورة'
                                                : 'Upload or change photo',
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _editDetails(context, driver),
                                          icon: const Icon(Icons.edit_outlined),
                                          label: Text(
                                            isAr
                                                ? 'تعديل المعلومات'
                                                : 'Edit driver information',
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () => showDriverVehicleEditor(
                                            context,
                                            driverId: driver.uid,
                                            vehicleColor: driver.vehicleColor,
                                            vehicleColorNote:
                                                driver.vehicleColorNote,
                                            vehiclePlate: driver.vehiclePlate,
                                            allowPlateEdit: true,
                                          ),
                                          icon: const Icon(
                                            Icons.directions_car_outlined,
                                          ),
                                          label: Text(
                                            isAr
                                                ? 'تعديل تفاصيل المركبة'
                                                : 'Edit vehicle details',
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (driver.vehiclePhotoUrl.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.network(
                                        driver.vehiclePhotoUrl,
                                        height: 120,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Text(
                                    '${l10n.monthlyRidesCount}: ${driver.monthlyRideCount}',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${l10n.completedRidesCount}: ${driver.completedRidesCount}',
                                  ),
                                  Text(
                                    '${l10n.lifetimeProfitLabel}: ${fareService.formatIqd(driver.totalPlatformCommissionIqd, locale: l10n.localeName)}',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  if (driver.owedPlatformCommissionIqd > 0)
                                    Text(
                                      '${l10n.outstandingProfitLabel}: ${fareService.formatIqd(driver.owedPlatformCommissionIqd, locale: l10n.localeName)}',
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  if (driver.pendingBonusIqd > 0)
                                    Text(
                                      '${l10n.pendingBonusLabel}: ${fareService.formatIqd(driver.pendingBonusIqd, locale: l10n.localeName)}',
                                    ),
                                  if (lastReceived != null)
                                    Text(
                                      '${l10n.lastProfitReceivedLabel}: ${DateFormat.yMMMd(l10n.localeName).add_jm().format(lastReceived)}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  Text(
                                    '${l10n.cancelledRidesCount}: ${driver.cancelledRidesCount}',
                                  ),
                                  if (driver.isBlocked)
                                    Text(
                                      l10n.blockedLabel,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  Text(
                                    l10n.localeName.startsWith('ar')
                                        ? 'العمولة تُخصم تلقائياً من محفظة السائق عند إكمال الرحلة.'
                                        : 'Commission is taken automatically from the driver wallet when a ride completes.',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    isAr ? 'الحساب' : 'Account',
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            AdminAccountActions.changePhone(
                                          context,
                                          userId: driver.uid,
                                          role: 'driver',
                                          currentPhone: driver.phone,
                                        ),
                                        icon: const Icon(Icons.phone_iphone),
                                        label: Text(
                                          isAr
                                              ? 'تغيير الهاتف'
                                              : 'Change phone',
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            AdminAccountActions.resetPassword(
                                          context,
                                          userId: driver.uid,
                                          role: 'driver',
                                          displayName: driver.name.isEmpty
                                              ? driver.phone
                                              : driver.name,
                                        ),
                                        icon: const Icon(Icons.password),
                                        label: Text(
                                          isAr
                                              ? 'إعادة تعيين كلمة المرور'
                                              : 'Reset password',
                                        ),
                                      ),
                                      if (driver.hasDriverRecord) ...[
                                        FilledButton.tonalIcon(
                                          onPressed: driver.isBlocked
                                              ? null
                                              : () => _setBlocked(
                                                    context,
                                                    driverService,
                                                    driver.uid,
                                                    true,
                                                    isAr,
                                                  ),
                                          icon: const Icon(Icons.block),
                                          label: Text(
                                            isAr
                                                ? 'حظر السائق'
                                                : 'Block driver',
                                          ),
                                        ),
                                        FilledButton.tonalIcon(
                                          onPressed: driver.isBlocked
                                              ? () => _setBlocked(
                                                    context,
                                                    driverService,
                                                    driver.uid,
                                                    false,
                                                    isAr,
                                                  )
                                              : null,
                                          icon: const Icon(Icons.lock_open),
                                          label: Text(
                                            isAr
                                                ? 'إلغاء الحظر'
                                                : 'Unblock driver',
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  AdminAccountControlPanel(
                                    userId: driver.uid,
                                    role: 'driver',
                                    displayName: driver.name,
                                    phone: driver.phone,
                                  ),
                                  if (!driver.hasDriverRecord)
                                    Text(
                                      isAr
                                          ? 'هذا حساب سائق بدون ملف سائق، لذلك لا يمكن حظره أو تعيين منطقة عمل له.'
                                          : 'This driver account has no driver file, so it cannot be blocked or assigned a work area.',
                                    ),
                                  if (driver.hasDriverRecord) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      isAr
                                          ? 'الحظر يُخرج السائق من الخدمة فوراً ويمنعه من استلام طلبات جديدة.'
                                          : 'Blocking takes the driver offline immediately and stops new ride requests.',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      isAr ? 'منطقة العمل' : 'Work area',
                                      style: Theme.of(context).textTheme.titleSmall,
                                    ),
                                    const SizedBox(height: 8),
                                    AdminDriverDistrictPanel(driver: driver),
                                  ],
                                  if (driver.hasDriverRecord &&
                                      (driver.approvalStatus ==
                                              DriverApprovalStatus.pending ||
                                          driver.approvalStatus ==
                                              DriverApprovalStatus.rejected)) ...[
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        FilledButton.icon(
                                          onPressed: () async {
                                            final approved = await approveDriver(
                                              context,
                                              driverId: driver.uid,
                                            );
                                            if (approved) {
                                              widget.onApproved?.call(driver.uid);
                                            }
                                          },
                                          icon: const Icon(Icons.check_circle_outline),
                                          label: Text(l10n.approve),
                                        ),
                                        if (driver.approvalStatus ==
                                            DriverApprovalStatus.pending)
                                          OutlinedButton.icon(
                                            onPressed: () => rejectDriver(
                                              context,
                                              driverId: driver.uid,
                                            ),
                                            icon: const Icon(Icons.cancel_outlined),
                                            label: Text(l10n.reject),
                                          ),
                                      ],
                                    ),
                                  ],
                                  if (widget.isManager && driver.isFakeDriver) ...[
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _toggleFakeDriver(context, driver),
                                      icon: const Icon(Icons.smart_toy_outlined),
                                      label: Text(
                                        driver.isOnline
                                            ? l10n.deactivateFakeDriver
                                            : l10n.activateFakeDriver,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            _confirmArchive(context, driver),
                                        icon: const Icon(Icons.archive_outlined),
                                        label: Text(isAr ? 'أرشفة الحساب' : 'Archive account'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            _confirmDelete(context, driver),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              Theme.of(context).colorScheme.error,
                                        ),
                                        icon: const Icon(Icons.delete_outline),
                                        label: Text(l10n.removeDriver),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      ..._driverRideSlivers(
                        context: context,
                        l10n: l10n,
                        isAr: isAr,
                        fareService: fareService,
                        title: isAr
                            ? 'المشاوير المكتملة (${completed.length})'
                            : 'Completed rides (${completed.length})',
                        emptyLabel: isAr
                            ? 'لا توجد مشاوير مكتملة'
                            : 'No completed rides',
                        rides: completed,
                        cancelled: false,
                      ),
                      ..._driverRideSlivers(
                        context: context,
                        l10n: l10n,
                        isAr: isAr,
                        fareService: fareService,
                        title: isAr
                            ? 'المشاوير الملغاة (${cancelled.length})'
                            : 'Cancelled rides (${cancelled.length})',
                        emptyLabel: isAr
                            ? 'لا توجد مشاوير ملغاة'
                            : 'No cancelled rides',
                        rides: cancelled,
                        cancelled: true,
                      ),
                      if (other.isNotEmpty)
                        ..._driverRideSlivers(
                          context: context,
                          l10n: l10n,
                          isAr: isAr,
                          fareService: fareService,
                          title: isAr
                              ? 'مشاوير أخرى (${other.length})'
                              : 'Other rides (${other.length})',
                          emptyLabel: '',
                          rides: other,
                          cancelled: false,
                        ),
                    ],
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

class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.title,
    required this.child,
    required this.onOpen,
  });

  final String title;
  final Widget child;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(height: 110, width: 160, child: child),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 160,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE4E7EC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
