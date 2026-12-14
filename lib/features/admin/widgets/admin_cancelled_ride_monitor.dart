import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_ride_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Compact cancelled-ride investigation view using snapshotted distances.
class AdminCancelledRideMonitorPanel extends StatefulWidget {
  const AdminCancelledRideMonitorPanel({super.key, this.cancelledByDriver});

  final bool? cancelledByDriver;

  @override
  State<AdminCancelledRideMonitorPanel> createState() =>
      _AdminCancelledRideMonitorPanelState();
}

class _AdminCancelledRideMonitorPanelState
    extends State<AdminCancelledRideMonitorPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;
  String _party = 'all';
  String _stage = 'all';
  final _driverQuery = TextEditingController();
  final _customerQuery = TextEditingController();
  static const _fare = FareService();
  static const _iraq = Duration(hours: 3);

  @override
  void dispose() {
    _driverQuery.dispose();
    _customerQuery.dispose();
    super.dispose();
  }

  DateTime? _iraqTime(DateTime? value) {
    if (value == null) return null;
    return value.toUtc().add(_iraq);
  }

  String _fmt(DateTime? value, String locale, {required bool isAr}) {
    final local = _iraqTime(value);
    if (local == null) return isAr ? 'غير متوفر' : 'Unavailable';
    return DateFormat.yMMMd(locale).add_jm().format(local);
  }

  String _meters(double? meters, {required bool isAr}) {
    if (meters == null) return isAr ? 'غير متوفر' : 'Unavailable';
    final rounded = meters.round();
    return isAr ? '$rounded م (خط مستقيم)' : '$rounded m (straight-line)';
  }

  String _elapsed(Duration? value, {required bool isAr}) {
    if (value == null) return isAr ? 'غير متوفر' : 'Unavailable';
    final minutes = value.inMinutes;
    final seconds = value.inSeconds % 60;
    return isAr ? '$minutes د $seconds ث' : '${minutes}m ${seconds}s';
  }

  /// Normalizes stored or inferred cancel stage to filter values.
  String _stageOf(Ride ride) {
    final raw = ride.statusBeforeCancel.trim().toLowerCase();
    if (raw.isNotEmpty) {
      if (raw.contains('progress') || raw == 'started' || raw == 'in_progress') {
        return 'inProgress';
      }
      if (raw.contains('arriv')) return 'arrived';
      if (raw.contains('accept')) return 'accepted';
      if (raw.contains('match')) return 'matched';
      if (raw.contains('search') || raw == 'requested' || raw == 'pending') {
        return 'searching';
      }
      return raw;
    }
    if (ride.startedAt != null) return 'inProgress';
    if (ride.driverArrivedAtPickupAt != null) return 'arrived';
    if (ride.acceptedAt != null) return 'accepted';
    // Driver assigned / offer matched but not yet accepted.
    if ((ride.driverId ?? '').isNotEmpty) return 'matched';
    return 'searching';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final admin = context.read<AppState>().adminService;
    final drivers = context.read<AppState>().driverService;
    final catalog = ServiceAreaCatalog.instance;

    return StreamBuilder<List<Ride>>(
      stream: admin.watchCancelledRides(),
      builder: (context, snapshot) {
        final rides = (snapshot.data ?? const <Ride>[]).where((ride) {
          if (widget.cancelledByDriver == true && !ride.cancelledByDriver) {
            return false;
          }
          if (widget.cancelledByDriver == false && !ride.cancelledByCustomer) {
            return false;
          }
          if (_party == 'driver' && !ride.cancelledByDriver) return false;
          if (_party == 'customer' && !ride.cancelledByCustomer) return false;
          if (_party == 'system' &&
              ride.cancelledBy.trim().toLowerCase() != 'system') {
            return false;
          }
          if (_stage != 'all' && _stageOf(ride) != _stage) return false;
          if (!_filters.matchesGeo(
            provinceId: catalog.provinceIdForDistrict(ride.districtId),
            districtId: ride.districtId,
            subDistrictId: ride.subDistrictId,
          )) {
            return false;
          }
          if (!_filters.matchesDate(ride.cancelledAt ?? ride.createdAt)) {
            return false;
          }
          final driverQ = _driverQuery.text.trim();
          final customerQ = _customerQuery.text.trim();
          if (driverQ.isNotEmpty && !(ride.driverId ?? '').contains(driverQ)) {
            return false;
          }
          if (customerQ.isNotEmpty && !ride.customerId.contains(customerQ)) {
            return false;
          }
          final q = _filters.query.trim().toLowerCase();
          if (q.isNotEmpty) {
            final hay =
                '${ride.rideNumber} ${ride.id} ${ride.pickupLabel} ${ride.destinationLabel}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList()
          ..sort((a, b) {
            final aWhen = a.cancelledAt ?? a.createdAt;
            final bWhen = b.cancelledAt ?? b.createdAt;
            if (aWhen == null && bWhen == null) return 0;
            if (aWhen == null) return 1;
            if (bWhen == null) return -1;
            return bWhen.compareTo(aWhen);
          });

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: AdminFilterBar(
                value: _filters,
                onChanged: (value) => setState(() => _filters = value),
                hintText: isAr ? 'بحث برقم المشوار' : 'Search ride number',
                fields: const [
                  AdminFilterField.province,
                  AdminFilterField.district,
                  AdminFilterField.subDistrict,
                  AdminFilterField.dateRange,
                  AdminFilterField.search,
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  DropdownButton<String>(
                    value: _party,
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(isAr ? 'كل الأطراف' : 'All parties'),
                      ),
                      DropdownMenuItem(
                        value: 'customer',
                        child: Text(isAr ? 'الزبون' : 'Customer'),
                      ),
                      DropdownMenuItem(
                        value: 'driver',
                        child: Text(isAr ? 'السائق' : 'Driver'),
                      ),
                      DropdownMenuItem(
                        value: 'system',
                        child: Text(isAr ? 'النظام' : 'System'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _party = value ?? 'all'),
                  ),
                  DropdownButton<String>(
                    value: _stage,
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(isAr ? 'كل المراحل' : 'All stages'),
                      ),
                      DropdownMenuItem(
                        value: 'searching',
                        child: Text(isAr ? 'قبل القبول' : 'Before accept'),
                      ),
                      DropdownMenuItem(
                        value: 'matched',
                        child: Text(isAr ? 'مطابقة' : 'Matched'),
                      ),
                      DropdownMenuItem(
                        value: 'accepted',
                        child: Text(isAr ? 'بعد القبول' : 'After accept'),
                      ),
                      DropdownMenuItem(
                        value: 'arrived',
                        child: Text(isAr ? 'عند نقطة الالتقاط' : 'At pickup'),
                      ),
                      DropdownMenuItem(
                        value: 'inProgress',
                        child: Text(isAr ? 'بعد البدء' : 'After start'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _stage = value ?? 'all'),
                  ),
                  SizedBox(
                    width: 180,
                    child: TextField(
                      controller: _driverQuery,
                      decoration: InputDecoration(
                        labelText: isAr ? 'معرّف السائق' : 'Driver id',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: TextField(
                      controller: _customerQuery,
                      decoration: InputDecoration(
                        labelText: isAr ? 'معرّف الزبون' : 'Customer id',
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: rides.isEmpty
                  ? Center(
                      child: Text(
                        isAr ? 'لا مشاوير ملغاة' : 'No cancelled rides',
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(24),
                      itemCount: rides.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final ride = rides[index];
                        return FutureBuilder<AppUser?>(
                          future: ride.customerId.isEmpty
                              ? Future.value(null)
                              : admin.getUser(ride.customerId),
                          builder: (context, customerSnap) {
                            return StreamBuilder<DriverProfile?>(
                              stream: (ride.driverId == null ||
                                      ride.driverId!.isEmpty)
                                  ? Stream.value(null)
                                  : drivers.watchDriver(ride.driverId!),
                              builder: (context, driverSnap) {
                                final customerName =
                                    customerSnap.data?.name.trim();
                                final driverName =
                                    driverSnap.data?.name.trim();
                                final area = catalog.localizedSubName(
                                  ride.subDistrictId,
                                  isAr: isAr,
                                );
                                return Card(
                                  child: InkWell(
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            AdminRideDetailScreen(ride: ride),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  ride.rideNumber.isNotEmpty
                                                      ? '#${ride.rideNumber} • ${ride.id}'
                                                      : ride.id,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall,
                                                ),
                                              ),
                                              if (ride
                                                  .cancelNearDestinationReview)
                                                Chip(
                                                  label: Text(
                                                    isAr
                                                        ? 'مراجعة: قرب الوجهة دون بدء'
                                                        : 'Review: near destination, not started',
                                                  ),
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            '${isAr ? 'الزبون' : 'Customer'}: ${customerName == null || customerName.isEmpty ? (isAr ? 'غير متوفر' : 'Unavailable') : customerName}'
                                            ' • ${isAr ? 'السائق' : 'Driver'}: ${driverName == null || driverName.isEmpty ? (isAr ? 'غير متوفر' : 'Unavailable') : driverName}',
                                          ),
                                          Text(
                                            '${isAr ? 'المنطقة' : 'Area'}: ${area.isEmpty ? (isAr ? 'غير متوفر' : 'Unavailable') : area}',
                                          ),
                                          Text(
                                            '${ride.localizedPickup(isAr: isAr)} → ${ride.localizedDestination(isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'المسافة الطريقية' : 'Road distance'}: '
                                            '${ride.distanceKm > 0 ? '${ride.distanceKm.toStringAsFixed(2)} km' : (isAr ? 'غير متوفر' : 'Unavailable')}'
                                            ' • ${isAr ? 'الأجرة' : 'Fare'}: '
                                            '${_fare.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}',
                                          ),
                                          const Divider(),
                                          Text(
                                            '${isAr ? 'الطلب' : 'Requested'}: ${_fmt(ride.createdAt, l10n.localeName, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'القبول' : 'Accepted'}: ${_fmt(ride.acceptedAt, l10n.localeName, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'وصول السائق' : 'Driver arrived'}: ${_fmt(ride.driverArrivedAtPickupAt, l10n.localeName, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'بدء الرحلة' : 'Started'}: ${_fmt(ride.startedAt, l10n.localeName, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'الإلغاء' : 'Cancelled'}: ${_fmt(ride.cancelledAt, l10n.localeName, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'المدة بعد القبول' : 'Elapsed after accept'}: ${_elapsed(ride.acceptanceToCancelElapsed, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'الحالة قبل الإلغاء' : 'Status before cancel'}: '
                                            '${ride.statusBeforeCancel.isEmpty ? (isAr ? 'غير متوفر' : 'Unavailable') : ride.statusBeforeCancel}',
                                          ),
                                          Text(
                                            '${isAr ? 'الملغي' : 'Cancelled by'}: ${ride.cancellationLabel(isAr: isAr)}'
                                            '${ride.cancelReason.isEmpty ? '' : ' • ${ride.cancelReason}'}',
                                          ),
                                          Text(
                                            '${isAr ? 'بعد القبول عن الانطلاق' : 'At accept → pickup'}: ${_meters(ride.acceptanceDistanceToPickupM, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'عند الإلغاء عن الانطلاق' : 'At cancel → pickup'}: ${_meters(ride.cancelDistanceToPickupM, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'عند الإلغاء عن الوجهة' : 'At cancel → destination'}: ${_meters(ride.cancelDistanceToDestinationM, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'عند الإلغاء عن موقع الزبون' : 'At cancel → customer GPS'}: ${_meters(ride.cancelDistanceToCustomerM, isAr: isAr)}',
                                          ),
                                          Text(
                                            '${isAr ? 'دقة GPS عند الإلغاء' : 'Cancel GPS accuracy'}: '
                                            '${ride.cancelGpsAccuracyM == null ? (isAr ? 'غير متوفر' : 'Unavailable') : '${ride.cancelGpsAccuracyM!.round()} m'}'
                                            '${ride.cancelGpsAtMs == null ? '' : ' • ${_fmt(DateTime.fromMillisecondsSinceEpoch(ride.cancelGpsAtMs!), l10n.localeName, isAr: isAr)}'}',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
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
