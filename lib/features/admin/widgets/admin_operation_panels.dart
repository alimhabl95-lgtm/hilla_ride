import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_create_driver_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_ride_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_card.dart';
import 'package:hilla_ride/features/admin/widgets/admin_fake_driver_controls.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ride_promo_summary.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

List<DropdownMenuItem<String?>> driverAccountStatusItems(bool isAr) {
  return [
    DropdownMenuItem(value: null, child: Text(isAr ? 'الكل' : 'All')),
    DropdownMenuItem(
      value: 'pending',
      child: Text(isAr ? 'بانتظار الموافقة' : 'Pending'),
    ),
    DropdownMenuItem(
      value: 'approved',
      child: Text(isAr ? 'مقبول' : 'Approved'),
    ),
    DropdownMenuItem(
      value: 'rejected',
      child: Text(isAr ? 'مرفوض' : 'Rejected'),
    ),
    DropdownMenuItem(
      value: 'blocked',
      child: Text(isAr ? 'محظور' : 'Blocked'),
    ),
    DropdownMenuItem(
      value: 'online',
      child: Text(isAr ? 'متصل' : 'Online'),
    ),
    DropdownMenuItem(
      value: 'offline',
      child: Text(isAr ? 'غير متصل' : 'Offline'),
    ),
    DropdownMenuItem(
      value: 'busy',
      child: Text(isAr ? 'في رحلة' : 'On a ride'),
    ),
    DropdownMenuItem(
      value: 'wallet_blocked',
      child: Text(isAr ? 'الرصيد يمنع العروض' : 'Wallet blocks offers'),
    ),
    DropdownMenuItem(
      value: 'area_changed',
      child: Text(isAr ? 'المنطقة النشطة تختلف عن التسجيل' : 'Active area differs from registration'),
    ),
  ];
}

bool driverMatchesAccountStatus(DriverProfile driver, String? status) {
  switch (status) {
    case null:
    case '':
      return true;
    case 'approved':
      return driver.isApproved;
    case 'pending':
      return driver.approvalStatus == DriverApprovalStatus.pending;
    case 'rejected':
      return driver.approvalStatus == DriverApprovalStatus.rejected;
    case 'blocked':
      return driver.isBlocked;
    case 'online':
      return driver.isOnline;
    case 'offline':
      return !driver.isOnline;
    case 'busy':
      return driver.hasActiveRide;
    case 'wallet_blocked':
      return driver.walletBalanceIqd <= 0 || driver.walletStatus == 'blocked';
    case 'area_changed':
      return driver.registeredSubDistrictId.isNotEmpty &&
          driver.registeredSubDistrictId != driver.assignedSubDistrictId;
    default:
      return true;
  }
}

bool driverMatchesSearch(DriverProfile driver, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (driver.name.toLowerCase().contains(q)) return true;
  if (driver.phone.toLowerCase().contains(q)) return true;
  final digits = q.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return false;
  return driver.phone.replaceAll(RegExp(r'\D'), '').contains(digits);
}

class AdminPendingDriversPanel extends StatefulWidget {
  const AdminPendingDriversPanel({this.onDriverApproved});

  final ValueChanged<String>? onDriverApproved;

  @override
  State<AdminPendingDriversPanel> createState() => AdminPendingDriversPanelState();
}

class AdminPendingDriversPanelState extends State<AdminPendingDriversPanel>
    with AutomaticKeepAliveClientMixin {
  Stream<List<DriverProfile>>? _drivers;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drivers ??= context.read<AppState>().adminService.watchDriverRecords();
  }
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  bool _matchesDriverFilter(DriverProfile driver) {
    final catalog = ServiceAreaCatalog.instance;
    if (!_filters.matchesDriverWorkArea(
      assignedDistrictId: driver.assignedDistrictId,
      assignedSubDistrictId: driver.assignedSubDistrictId,
      registeredDistrictId: driver.registeredDistrictId,
      registeredSubDistrictId: driver.registeredSubDistrictId,
      activeProvinceId: catalog.provinceIdForDistrict(driver.assignedDistrictId),
      registeredProvinceId:
          catalog.provinceIdForDistrict(driver.registeredDistrictId),
    )) {
      return false;
    }
    if (!driverMatchesAccountStatus(driver, _filters.driverStatus)) {
      return false;
    }
    if (!driverMatchesSearch(driver, _filters.query)) return false;
    if (driver.createdAt == null) return true;
    return _filters.matchesDate(driver.createdAt);
  }

  Widget _bonusBanner(BuildContext context, bool isAr, int bonusIqd) {
    return Material(
      color: const Color(0xFFECFDF5),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.account_balance_wallet_outlined,
                color: Color(0xFF059669)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isAr
                    ? 'عند الموافقة حدّد الرصيد الترويجي والمحافظة والقضاء والناحية. الرصيد الترويجي غير قابل للسحب ويُستخدم للعمولة فقط.${bonusIqd > 0 ? ' المقترح $bonusIqd د.ع.' : ''}'
                    : 'On approval, set the promotional balance, governorate, district, and subdistrict. That balance cannot be withdrawn and pays commission only.${bonusIqd > 0 ? ' Suggested $bonusIqd IQD.' : ''}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF065F46),
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final walletService = context.read<AppState>().walletService;

    return StreamBuilder<WalletConfig>(
      stream: walletService.watchConfig(),
      builder: (context, walletSnap) {
        final bonusIqd = walletSnap.data?.registrationBonusIqd ?? 0;
        return StreamBuilder<List<DriverProfile>>(
          stream: _drivers,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        l10n.pendingDriversLoadError,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              );
            }

            final drivers = (snapshot.data ?? const [])
                .where((driver) =>
                    driver.approvalStatus == DriverApprovalStatus.pending)
                .where(_matchesDriverFilter)
                .toList()
              ..sort(
                (a, b) =>
                    (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                        .compareTo(
                            a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
              );

            if (drivers.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _bonusBanner(context, isAr, bonusIqd),
                        if (bonusIqd > 0) const SizedBox(height: 12),
                        AdminFilterBar(
                          value: _filters,
                          onChanged: (v) => setState(() => _filters = v),
                          hintText: isAr ? 'الاسم أو الهاتف' : 'Name or phone',
                          driverStatusLabel:
                              isAr ? 'حالة الحساب' : 'Account status',
                          driverStatusItems: driverAccountStatusItems(isAr),
                          fields: const [
                            AdminFilterField.province,
                            AdminFilterField.district,
                            AdminFilterField.subDistrict,
                            AdminFilterField.driverAreaScope,
                            AdminFilterField.driverStatus,
                            AdminFilterField.search,
                            AdminFilterField.dateRange,
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(l10n.noPendingDrivers,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            Text(
                              l10n.checkAllDriversTab,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(24),
              itemCount: drivers.length + 1,
              separatorBuilder: (_, index) {
                if (index == 0) return const SizedBox(height: 12);
                return const SizedBox(height: 12);
              },
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _bonusBanner(context, isAr, bonusIqd),
                      if (bonusIqd > 0) const SizedBox(height: 12),
                      AdminFilterBar(
                        value: _filters,
                        onChanged: (v) => setState(() => _filters = v),
                        hintText: isAr ? 'الاسم أو الهاتف' : 'Name or phone',
                        driverStatusLabel:
                            isAr ? 'حالة الحساب' : 'Account status',
                        driverStatusItems: driverAccountStatusItems(isAr),
                        fields: const [
                          AdminFilterField.province,
                          AdminFilterField.district,
                          AdminFilterField.subDistrict,
                          AdminFilterField.driverAreaScope,
                          AdminFilterField.driverStatus,
                          AdminFilterField.search,
                          AdminFilterField.dateRange,
                        ],
                      ),
                    ],
                  );
                }
                return AdminDriverCard(
                  driver: drivers[index - 1],
                  onApproved: widget.onDriverApproved,
                );
              },
            );
          },
        );
      },
    );
  }
}

class AdminActiveRidesPanel extends StatefulWidget {
  const AdminActiveRidesPanel();

  @override
  State<AdminActiveRidesPanel> createState() => AdminActiveRidesPanelState();
}

class AdminActiveRidesPanelState extends State<AdminActiveRidesPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    final catalog = ServiceAreaCatalog.instance;

    return StreamBuilder<List<Ride>>(
      stream: adminService.watchActiveRides(),
      builder: (context, snapshot) {
        final rides = snapshot.data ?? const [];
        final filtered = rides.where((ride) {
          if (!_filters.matchesGeo(
            provinceId: catalog.provinceIdForDistrict(ride.districtId),
            districtId: ride.districtId,
            subDistrictId: ride.subDistrictId,
          )) {
            return false;
          }
          if (_filters.rideStatus != null &&
              ride.status.value != _filters.rideStatus) {
            return false;
          }
          return _filters.matchesDate(ride.createdAt);
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFilterBar(
              value: _filters,
              onChanged: (v) => setState(() => _filters = v),
              fields: const [
                AdminFilterField.province,
                AdminFilterField.district,
                AdminFilterField.subDistrict,
                AdminFilterField.rideStatus,
                AdminFilterField.dateRange,
              ],
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(l10n.noActiveRides))
                  : ListView.separated(
                      padding: const EdgeInsets.all(24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => _RideCard(
                        ride: filtered[index],
                        localeName: l10n.localeName,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class AdminAllDriversPanel extends StatefulWidget {
  const AdminAllDriversPanel({
    required this.adminUser,
    this.focusDriverId,
    this.onDriverApproved,
  });

  final AppUser adminUser;
  final String? focusDriverId;
  final ValueChanged<String>? onDriverApproved;

  @override
  State<AdminAllDriversPanel> createState() => AdminAllDriversPanelState();
}

class AdminAllDriversPanelState extends State<AdminAllDriversPanel>
    with AutomaticKeepAliveClientMixin {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;
  Stream<List<DriverProfile>>? _drivers;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drivers ??= context.read<AppState>().adminService.watchDriverDirectory();
  }

  @override
  void didUpdateWidget(covariant AdminAllDriversPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusDriverId != null &&
        widget.focusDriverId != oldWidget.focusDriverId) {
      _filters = AdminFilterCriteria.empty;
    }
  }

  bool _matchesDriverFilter(DriverProfile driver) {
    final catalog = ServiceAreaCatalog.instance;
    if (!_filters.matchesDriverWorkArea(
      assignedDistrictId: driver.assignedDistrictId,
      assignedSubDistrictId: driver.assignedSubDistrictId,
      registeredDistrictId: driver.registeredDistrictId,
      registeredSubDistrictId: driver.registeredSubDistrictId,
      activeProvinceId: catalog.provinceIdForDistrict(driver.assignedDistrictId),
      registeredProvinceId:
          catalog.provinceIdForDistrict(driver.registeredDistrictId),
    )) {
      return false;
    }
    if (!driverMatchesAccountStatus(driver, _filters.driverStatus)) {
      return false;
    }
    if (!driverMatchesSearch(driver, _filters.query)) return false;
    if (driver.createdAt == null) return true;
    return _filters.matchesDate(driver.createdAt);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final isManager = widget.adminUser.isOwnerManager;

    return StreamBuilder<List<DriverProfile>>(
      stream: _drivers,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError && !snapshot.hasData) {
          return Center(child: Text(l10n.pendingDriversLoadError));
        }
        final everyone = snapshot.data ?? const <DriverProfile>[];
        final focusId = widget.focusDriverId;
        final drivers = List<DriverProfile>.from(everyone)
          ..retainWhere(_matchesDriverFilter)
          ..sort((a, b) {
            if (focusId != null) {
              if (a.uid == focusId) return -1;
              if (b.uid == focusId) return 1;
            }
            return (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0));
          });

        return ListView.separated(
          padding: const EdgeInsets.all(24),
          itemCount: drivers.isEmpty ? 2 : drivers.length + 2,
          separatorBuilder: (_, index) {
            if (index <= 1) return const SizedBox(height: 12);
            return const SizedBox(height: 12);
          },
          itemBuilder: (context, index) {
            if (index == 0) {
              return AdminFilterBar(
                value: _filters,
                onChanged: (v) => setState(() => _filters = v),
                hintText: l10n.localeName.startsWith('ar')
                    ? 'الاسم أو الهاتف'
                    : 'Name or phone',
                driverStatusLabel: l10n.localeName.startsWith('ar')
                    ? 'حالة الحساب'
                    : 'Account status',
                driverStatusItems: driverAccountStatusItems(
                  l10n.localeName.startsWith('ar'),
                ),
                fields: const [
                  AdminFilterField.province,
                  AdminFilterField.district,
                  AdminFilterField.subDistrict,
                  AdminFilterField.driverAreaScope,
                  AdminFilterField.driverStatus,
                  AdminFilterField.search,
                  AdminFilterField.dateRange,
                ],
              );
            }
            if (index == 1) {
              final isAr = l10n.localeName.startsWith('ar');
              final approvedShown =
                  drivers.where((driver) => driver.isApproved).length;
              final countLabel = drivers.length == everyone.length
                  ? (isAr
                      ? '${drivers.length} سائق • $approvedShown مقبول'
                      : '${drivers.length} drivers • $approvedShown approved')
                  : (isAr
                      ? '${drivers.length} من ${everyone.length} • $approvedShown مقبول'
                      : '${drivers.length} of ${everyone.length} • $approvedShown approved');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final uid = await Navigator.of(context).push<String>(
                          MaterialPageRoute(
                            builder: (_) => const AdminCreateDriverScreen(),
                          ),
                        );
                        if (uid != null) widget.onDriverApproved?.call(uid);
                      },
                      icon: const Icon(Icons.person_add),
                      label: Text(isAr ? 'إضافة سائق جديد' : 'Add a new driver'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    countLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  AdminFakeDriverBar(isManager: isManager),
                ],
              );
            }
            if (drivers.isEmpty) {
              return Center(
                child: Text(
                  everyone.isEmpty
                      ? l10n.noDriversYet
                      : (l10n.localeName.startsWith('ar')
                          ? 'لا يوجد سائق يطابق التصفية'
                          : 'No drivers match these filters'),
                ),
              );
            }
            final driver = drivers[index - 2];
            return AdminDriverCard(
              driver: driver,
              isManager: isManager,
              highlighted: driver.uid == widget.focusDriverId,
              onApproved: widget.onDriverApproved,
            );
          },
        );
      },
    );
  }
}

/// Cancelled rides split by who cancelled them.
class AdminCancelledRidesPanel extends StatelessWidget {
  const AdminCancelledRidesPanel({required this.cancelledByDriver});

  final bool cancelledByDriver;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final adminService = context.read<AppState>().adminService;
    const fareService = FareService();

    return StreamBuilder<List<Ride>>(
      stream: adminService.watchCancelledRides(),
      builder: (context, snapshot) {
        if (snapshot.hasError && !snapshot.hasData) {
          return Center(child: Text(l10n.pendingDriversLoadError));
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final rides = (snapshot.data ?? const <Ride>[])
            .where(
              (ride) => cancelledByDriver
                  ? ride.cancelledByDriver
                  : ride.cancelledByCustomer,
            )
            .toList();

        if (rides.isEmpty) {
          return Center(
            child: Text(
              cancelledByDriver
                  ? (isAr
                      ? 'لا توجد مشاوير ألغاها السائق'
                      : 'No rides cancelled by drivers')
                  : (isAr
                      ? 'لا توجد مشاوير ألغاها الزبون'
                      : 'No rides cancelled by customers'),
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(24),
          itemCount: rides.length + 1,
          separatorBuilder: (_, index) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Text(
                isAr ? '${rides.length} مشوار' : '${rides.length} rides',
                style: Theme.of(context).textTheme.bodySmall,
              );
            }
            final ride = rides[index - 1];
            final when = ride.cancelledAt ?? ride.createdAt;
            final dateLabel = when == null
                ? '—'
                : DateFormat.yMMMd(l10n.localeName).add_jm().format(when);
            return ListTile(
              title: Text(
                ride.rideNumber.isNotEmpty
                    ? '${l10n.rideNumberLabel(ride.rideNumber)} • ${ride.pickupLabel} → ${ride.destinationLabel}'
                    : '${ride.pickupLabel} → ${ride.destinationLabel}',
              ),
              subtitle: Text(
                '$dateLabel • ${fareService.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => AdminRideDetailScreen(ride: ride),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class AdminRideHistoryPanel extends StatefulWidget {
  const AdminRideHistoryPanel();

  @override
  State<AdminRideHistoryPanel> createState() => AdminRideHistoryPanelState();
}

class AdminRideHistoryPanelState extends State<AdminRideHistoryPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    const fareService = FareService();
    final catalog = ServiceAreaCatalog.instance;
    final isAr = l10n.localeName.startsWith('ar');

    return StreamBuilder<List<Ride>>(
      stream: adminService.watchRecentRides(),
      builder: (context, snapshot) {
        final rides = snapshot.data ?? const [];
        final filtered = rides.where((ride) {
          if (!_filters.matchesGeo(
            provinceId: catalog.provinceIdForDistrict(ride.districtId),
            districtId: ride.districtId,
            subDistrictId: ride.subDistrictId,
          )) {
            return false;
          }
          if (_filters.rideStatus != null &&
              ride.status.value != _filters.rideStatus) {
            return false;
          }
          final q = _filters.query.trim().toLowerCase();
          if (q.isNotEmpty) {
            final haystack =
                '${ride.rideNumber} ${ride.id} ${ride.pickupLabel} ${ride.destinationLabel}'
                    .toLowerCase();
            if (!haystack.contains(q)) return false;
          }
          final when = ride.completedAt ?? ride.createdAt;
          return _filters.matchesDate(when);
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFilterBar(
              value: _filters,
              onChanged: (v) => setState(() => _filters = v),
              hintText: l10n.searchRideByNumber,
              fields: const [
                AdminFilterField.province,
                AdminFilterField.district,
                AdminFilterField.subDistrict,
                AdminFilterField.rideStatus,
                AdminFilterField.dateRange,
                AdminFilterField.search,
              ],
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(l10n.noRideHistory))
                  : ListView.separated(
                      padding: const EdgeInsets.all(24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final ride = filtered[index];
                        final when = ride.status == RideStatus.cancelled
                            ? (ride.cancelledAt ?? ride.createdAt)
                            : (ride.completedAt ?? ride.createdAt);
                        final dateLabel = when == null
                            ? '—'
                            : DateFormat.yMMMd(l10n.localeName)
                                .add_jm()
                                .format(when);
                        final cityLabel = ride.districtId.isEmpty
                            ? ''
                            : catalog.localizedDistrictName(
                                ride.districtId,
                                isAr: isAr,
                              );
                        final subLabel = ride.subDistrictId.isEmpty
                            ? ''
                            : catalog.localizedSubName(
                                ride.subDistrictId,
                                isAr: isAr,
                              );

                        return ListTile(
                          title: Text(
                            ride.rideNumber.isNotEmpty
                                ? '${l10n.rideNumberLabel(ride.rideNumber)} • ${ride.pickupLabel} → ${ride.destinationLabel}'
                                : '${ride.pickupLabel} → ${ride.destinationLabel}',
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (ride.privateTesting)
                                Text(
                                  isAr
                                      ? 'اختبار خاص — غير داخل في الإحصاءات التجارية'
                                      : 'Private test — excluded from commercial totals',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              Text('${l10n.tripDateTime}: $dateLabel'),
                              Text(
                                [
                                  if (cityLabel.isNotEmpty) cityLabel,
                                  if (subLabel.isNotEmpty) subLabel,
                                  ride.status == RideStatus.cancelled
                                      ? ride.cancellationLabel(isAr: isAr)
                                      : ride.status.name,
                                  fareService.formatIqd(
                                    ride.fareAmountIqd,
                                    locale: l10n.localeName,
                                  ),
                                ].join(' • '),
                              ),
                              AdminRidePromoSummary(ride: ride, compact: true),
                            ],
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AdminRideDetailScreen(ride: ride),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({
    required this.ride,
    this.localeName = 'en',
  });

  final Ride ride;
  final String localeName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const fareService = FareService();
    final catalog = ServiceAreaCatalog.instance;
    final isAr = localeName.startsWith('ar');
    final cityLabel = ride.districtId.isEmpty
        ? ''
        : catalog.localizedDistrictName(ride.districtId, isAr: isAr);
    final subLabel = ride.subDistrictId.isEmpty
        ? ''
        : catalog.localizedSubName(ride.subDistrictId, isAr: isAr);

    return Card(
      child: ListTile(
        title: Text(
          ride.rideNumber.isNotEmpty
              ? '${l10n.rideNumberLabel(ride.rideNumber)} • ${ride.pickupLabel} → ${ride.destinationLabel}'
              : '${ride.pickupLabel} → ${ride.destinationLabel}',
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ride.createdAt != null)
              Text(
                '${l10n.tripDateTime}: ${DateFormat.yMMMd(l10n.localeName).add_jm().format(ride.createdAt!)}',
              ),
            if (cityLabel.isNotEmpty || subLabel.isNotEmpty)
              Text(
                [
                  if (cityLabel.isNotEmpty) cityLabel,
                  if (subLabel.isNotEmpty) subLabel,
                ].join(' • '),
              ),
            Text(
              '${ride.status.name} • ${fareService.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}',
            ),
            AdminRidePromoSummary(ride: ride, compact: true),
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
  }
}
