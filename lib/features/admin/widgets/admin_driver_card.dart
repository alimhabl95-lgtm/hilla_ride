import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/driver_dispatch_status.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

/// Compact driver row: name, phone, work area, and account status.
///
/// The name opens the driver profile.
class AdminDriverCard extends StatelessWidget {
  const AdminDriverCard({
    super.key,
    required this.driver,
    this.isManager = false,
    this.highlighted = false,
    this.onApproved,
  });

  final DriverProfile driver;
  final bool isManager;
  final bool highlighted;
  final ValueChanged<String>? onApproved;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final displayName = driver.name.trim().isNotEmpty
        ? driver.name.trim()
        : l10n.unnamedDriver;
    final displayPhone =
        driver.phone.trim().isNotEmpty ? driver.phone.trim() : '—';

    return Container(
          decoration: BoxDecoration(
            color: highlighted ? const Color(0xFFECFDF5) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlighted ? const Color(0xFF059669) : AdminChrome.cardBorder,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextButton(
                      onPressed: () => _openDetails(context),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      child: Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.primary,
                              decoration: TextDecoration.underline,
                            ),
                      ),
                    ),
                    if (driver.hasDriverRecord)
                      Text(
                        Localizations.localeOf(context).languageCode == 'ar'
                            ? '${driver.completedRidesCount} مكتملة • ${driver.cancelledRidesCount} ملغاة'
                            : '${driver.completedRidesCount} completed • ${driver.cancelledRidesCount} cancelled',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Text(
                  displayPhone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: _WorkAreaLabel(driver: driver),
              ),
              const SizedBox(width: 12),
              _StatusChips(driver: driver),
            ],
          ),
    );
  }

  void _openDetails(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AdminDriverDetailScreen(
          driver: driver,
          isManager: isManager,
          onApproved: onApproved,
        ),
      ),
    );
  }
}

class _WorkAreaLabel extends StatelessWidget {
  const _WorkAreaLabel({required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return ListenableBuilder(
      listenable: ServiceAreaCatalog.instance,
      builder: (context, _) {
        final missing = !driver.hasAssignedWorkArea;
        final label = missing
            ? (isAr ? 'منطقة العمل غير محددة' : 'Work area not assigned')
            : _areaLabel(ServiceAreaCatalog.instance, isAr);
        return Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: missing ? Theme.of(context).colorScheme.error : null,
              ),
        );
      },
    );
  }

  String _areaLabel(ServiceAreaCatalog catalog, bool isAr) {
    final provinceId = catalog.provinceIdForDistrict(driver.assignedDistrictId);
    final parts = <String>[
      if (provinceId != null && provinceId.isNotEmpty)
        catalog.localizedProvinceName(provinceId, isAr: isAr),
      if (driver.assignedDistrictId.isNotEmpty)
        catalog.localizedDistrictName(driver.assignedDistrictId, isAr: isAr),
      if (driver.assignedSubDistrictId.isNotEmpty)
        catalog.localizedSubName(driver.assignedSubDistrictId, isAr: isAr),
    ].where((part) => part.trim().isNotEmpty).toList();
    final active = parts.isEmpty ? '—' : parts.join(' • ');
    final registeredParts = <String>[
      if (driver.registeredDistrictId.isNotEmpty)
        catalog.localizedDistrictName(driver.registeredDistrictId, isAr: isAr),
      if (driver.registeredSubDistrictId.isNotEmpty)
        catalog.localizedSubName(driver.registeredSubDistrictId, isAr: isAr),
    ].where((part) => part.trim().isNotEmpty).toList();
    if (registeredParts.isEmpty) return active;
    final registered = registeredParts.join(' • ');
    return isAr
        ? 'المنطقة النشطة: $active\nمنطقة التسجيل: $registered'
        : 'Active area: $active\nRegistered area: $registered';
  }
}

class _StatusChips extends StatelessWidget {
  const _StatusChips({required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    if (!driver.hasDriverRecord) {
      return _Chip(
        label: isAr ? 'حساب بدون ملف سائق' : 'Account without driver file',
        background: const Color(0xFFF2F4F7),
        foreground: const Color(0xFF344054),
      );
    }
    final (label, bg, fg) = switch (driver.approvalStatus) {
      DriverApprovalStatus.approved => (
          isAr ? 'مقبول' : 'Approved',
          const Color(0xFFECFDF5),
          const Color(0xFF047857),
        ),
      DriverApprovalStatus.pending => (
          isAr ? 'بانتظار الموافقة' : 'Pending',
          const Color(0xFFFFFBEB),
          const Color(0xFFB45309),
        ),
      DriverApprovalStatus.rejected => (
          isAr ? 'مرفوض' : 'Rejected',
          const Color(0xFFFEF2F2),
          const Color(0xFFB91C1C),
        ),
    };
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        _PresenceIcon(isOnline: driver.isOnline),
        _Chip(label: label, background: bg, foreground: fg),
        for (final status in driverDispatchStatusLabels(driver, isAr: isAr))
          _Chip(
            label: status.label,
            background: status.background,
            foreground: status.foreground,
          ),
        if (driver.isBlocked)
          _Chip(
            label: isAr ? 'محظور' : 'Blocked',
            background: const Color(0xFFFEF2F2),
            foreground: const Color(0xFFB91C1C),
          ),
      ],
    );
  }
}

class _PresenceIcon extends StatelessWidget {
  const _PresenceIcon({required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final color = isOnline ? const Color(0xFF16A34A) : const Color(0xFF98A2B3);
    final label = isOnline
        ? (isAr ? 'متصل' : 'Online')
        : (isAr ? 'غير متصل' : 'Offline');
    return Tooltip(
      message: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOnline ? Icons.circle : Icons.circle_outlined,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
