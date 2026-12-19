import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/features/admin/admin_cancel_active_ride.dart';
import 'package:hilla_ride/features/admin/screens/admin_customer_detail_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_detail_screen.dart';
import 'package:hilla_ride/features/admin/utils/admin_ride_raw_fields.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ride_promo_summary.dart';
import 'package:hilla_ride/features/admin/widgets/admin_trip_investigation_map.dart';
import 'package:hilla_ride/features/shared/widgets/ride_earnings_summary.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AdminRideDetailScreen extends StatelessWidget {
  const AdminRideDetailScreen({super.key, required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    final driverService = context.read<AppState>().driverService;
    const fareService = FareService();
    final isAr = l10n.localeName.startsWith('ar');
    final dateFmt = DateFormat('yyyy-MM-dd HH:mm', l10n.localeName);

    String formatTime(DateTime? value) {
      if (value == null) return '—';
      return dateFmt.format(value.toLocal());
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tripDetailsTitle)),
      body: FutureBuilder<AppUser?>(
        future: ride.customerId.isEmpty
            ? Future.value(null)
            : adminService.getUser(ride.customerId),
        builder: (context, customerSnapshot) {
          final customer = customerSnapshot.data;

          return StreamBuilder<DriverProfile?>(
            stream: ride.driverId == null || ride.driverId!.isEmpty
                ? Stream.value(null)
                : driverService.watchDriver(ride.driverId!),
            builder: (context, driverSnapshot) {
              final driver = driverSnapshot.data;

              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('rides')
                    .doc(ride.id)
                    .snapshots(),
                builder: (context, rideDocSnap) {
                  final raw = rideDocSnap.data?.data() ?? const {};
                  final recordedRoute = adminRecordedRouteFromRaw(raw);
                  final notifiedIds = adminRideStringList(raw['notifiedDriverIds']);
                  final offeredCount = ride.offeredDriverIds.isNotEmpty
                      ? ride.offeredDriverIds.length
                      : adminRideStringList(raw['offeredDriverIds']).length;
                  final pickup = adminPickupFromRide(ride);
                  final destination = adminDestinationFromRide(ride);

                  return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (ride.privateTesting)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                l10n.localeName.startsWith('ar')
                                    ? 'اختبار خاص — هذه الرحلة لا تدخل في المكافآت أو العمولات أو الإحصاءات'
                                    : 'Private test — excluded from rewards, commissions, and statistics',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          Text(
                            l10n.tripStatusLabel,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            ride.status == RideStatus.cancelled
                                ? '${l10n.statusLabel}: ${ride.cancellationLabel(isAr: l10n.localeName.startsWith('ar'))}'
                                : '${l10n.statusLabel}: ${ride.status.name}',
                          ),
                          if (ride.rideNumber.isNotEmpty)
                            Text(
                              isAr
                                  ? 'رقم المشوار: ${ride.rideNumber}'
                                  : 'Ride #${ride.rideNumber}',
                            ),
                          Text(
                            isAr
                                ? 'سائقون شُرِّع عليهم العرض: $offeredCount'
                                : 'Drivers offered: $offeredCount',
                          ),
                          Text(
                            isAr
                                ? 'سائقون تلقّوا إشعاراً: ${notifiedIds.length}'
                                : 'Drivers notified: ${notifiedIds.length}',
                          ),
                          if (ride.cancelledBy.trim().isNotEmpty)
                            Text(
                              isAr
                                  ? 'ألغاها: ${ride.cancellationLabel(isAr: true)}'
                                  : 'Cancelled by: ${ride.cancelledBy}',
                            ),
                          if (ride.cancelReason.trim().isNotEmpty)
                            Text(
                              isAr
                                  ? 'سبب الإلغاء: ${ride.cancelReason}'
                                  : 'Cancel reason: ${ride.cancelReason}',
                            ),
                          if (ride.statusBeforeCancel.trim().isNotEmpty)
                            Text(
                              isAr
                                  ? 'الحالة قبل الإلغاء: ${ride.statusBeforeCancel}'
                                  : 'Status before cancel: ${ride.statusBeforeCancel}',
                            ),
                          StreamBuilder(
                            stream: context
                                .read<AppState>()
                                .adminService
                                .watchRideAcceptanceEvents(ride.id),
                            builder: (context, snap) {
                              final events = snap.data ?? const <Map<String, dynamic>>[];
                              if (events.isEmpty) return const SizedBox.shrink();
                              final isAr = l10n.localeName.startsWith('ar');
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 8),
                                  Text(isAr ? 'سجل القبول' : 'Acceptance history'),
                                  for (final event in events)
                                    Text(
                                      '${event['driverName'] ?? event['driverId'] ?? ''}',
                                    ),
                                ],
                              );
                            },
                          ),
                          Text(
                            '${l10n.cashFare}: ${fareService.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}',
                          ),
                          if (ride.status == RideStatus.completed)
                            RideEarningsSummary(ride: ride),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _AdminCancelActiveRideButton(rideId: ride.id),
                  if (ride.usedPromo) ...[
                    const SizedBox(height: 16),
                    AdminRidePromoSummary(ride: ride),
                  ],
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.customerDetails,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: customer == null
                                ? null
                                : () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => AdminCustomerDetailScreen(customer: customer),
                                      ),
                                    ),
                            child: Text('${l10n.fullName}: ${customer?.name ?? '—'}'),
                          ),
                          Text('${l10n.phoneHint}: ${customer?.phone ?? '—'}'),
                          const SizedBox(height: 8),
                          Text(
                            '${l10n.pickup}: ${ride.localizedPickup(isAr: isAr)}',
                          ),
                          Text(
                            '${l10n.destination}: ${ride.localizedDestination(isAr: isAr)}',
                          ),
                        ],
                      ),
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
                            l10n.driverDetails,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          if (driver == null)
                            Text(l10n.noDriverAssigned)
                          else ...[
                            TextButton(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => AdminDriverDetailScreen(driver: driver),
                                ),
                              ),
                              child: Text('${l10n.fullName}: ${driver.name}'),
                            ),
                            Text('${l10n.phoneHint}: ${driver.phone}'),
                            Text('${l10n.vehicleType}: ${driver.vehicleType}'),
                            Text('${l10n.vehiclePlate}: ${driver.vehiclePlate}'),
                          ],
                        ],
                      ),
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
                            isAr ? 'الأوقات' : 'Timestamps',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text('${isAr ? 'طُلب' : 'Created'}: ${formatTime(ride.createdAt)}'),
                          Text('${isAr ? 'مطابقة' : 'Matched'}: ${formatTime(ride.matchedAt)}'),
                          Text('${isAr ? 'قُبل' : 'Accepted'}: ${formatTime(ride.acceptedAt)}'),
                          Text(
                            '${isAr ? 'وصل السائق' : 'Driver at pickup'}: '
                            '${formatTime(ride.driverArrivedAtPickupAt)}',
                          ),
                          Text('${isAr ? 'بدأ' : 'Started'}: ${formatTime(ride.startedAt)}'),
                          Text('${isAr ? 'اكتمل' : 'Completed'}: ${formatTime(ride.completedAt)}'),
                          Text('${isAr ? 'أُلغي' : 'Cancelled'}: ${formatTime(ride.cancelledAt)}'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.tripMapTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (pickup == null && destination == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isAr
                            ? 'لا توجد إحداثيات صالحة لهذه الرحلة.'
                            : 'No valid coordinates are stored for this ride.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  else if (recordedRoute.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isAr
                            ? 'لا يوجد مسار مسجّل على الخادم. يُعرض خط مباشر بين الانطلاق والوجهة فقط عند توفرهما.'
                            : 'No recorded route is stored on the server. A straight pickup–destination line is shown when both points exist.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isAr ? 'المسار المسجّل على الرحلة' : 'Recorded route from ride data',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  AdminTripInvestigationMap(
                    pickup: pickup,
                    destination: destination,
                    tripPolyline: recordedRoute,
                    serviceAreaDistrictId: ride.districtId,
                    serviceAreaSubDistrictId: ride.subDistrictId,
                    height: 320,
                  ),
                ],
              );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _AdminCancelActiveRideButton extends StatefulWidget {
  const _AdminCancelActiveRideButton({required this.rideId});

  final String rideId;

  @override
  State<_AdminCancelActiveRideButton> createState() =>
      _AdminCancelActiveRideButtonState();
}

class _AdminCancelActiveRideButtonState
    extends State<_AdminCancelActiveRideButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return const SizedBox.shrink();
    final adminService = context.read<AppState>().adminService;
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');

    return FutureBuilder<AppUser?>(
      future: adminService.getUser(uid),
      builder: (context, userSnap) {
        final user = userSnap.data;
        if (user == null) return const SizedBox.shrink();
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('rides')
              .doc(widget.rideId)
              .snapshots(),
          builder: (context, rideSnap) {
            final data = rideSnap.data?.data();
            if (data == null) return const SizedBox.shrink();
            final status = (data['status'] as String?) ?? '';
            final earningsApplied = data['earningsApplied'] == true;
            final cashCollected = data['cashCollectedByDriver'] == true;
            final allowed = adminCanCancelActiveRide(
              isManager: user.isOwnerManager,
              hasActiveRidesPermission:
                  user.hasAdminPermission(AdminPermissions.activeRides),
              hasRideHistoryPermission:
                  user.hasAdminPermission(AdminPermissions.rideHistory),
              status: status,
              earningsApplied: earningsApplied,
              cashCollected: cashCollected,
            );
            final active = status == 'searching' ||
                status == 'matched' ||
                status == 'accepted' ||
                status == 'inProgress' ||
                status == 'awaitingCashPayment';
            if (!active) return const SizedBox.shrink();
            if (!allowed &&
                adminRideIsFinanciallySettled(
                  earningsApplied: earningsApplied,
                  cashCollected: cashCollected,
                ) &&
                (user.isOwnerManager ||
                    user.hasAdminPermission(AdminPermissions.activeRides) ||
                    user.hasAdminPermission(AdminPermissions.rideHistory))) {
              return Text(
                isAr
                    ? 'لا يمكن إلغاء رحلة مكتملة أو مُسوّاة مالياً.'
                    : 'A completed or financially settled ride cannot be cancelled.',
              );
            }
            if (!allowed) return const SizedBox.shrink();
            return SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                onPressed: _busy ? null : () => _cancel(isAr),
                child: Text(
                  _busy
                      ? (isAr ? 'جارٍ الإلغاء…' : 'Cancelling…')
                      : 'إلغاء الرحلة إدارياً',
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _cancel(bool isAr) async {
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء الرحلة إدارياً'),
        content: TextField(
          controller: reasonController,
          autofocus: true,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: isAr ? 'اكتب سبب الإلغاء' : 'Cancellation reason',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(isAr ? 'رجوع' : 'Back'),
          ),
          FilledButton(
            onPressed: () {
              final text = reasonController.text.trim();
              if (text.length < 3) return;
              Navigator.pop(context, text);
            },
            child: Text(isAr ? 'متابعة' : 'Continue'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'تأكيد الإلغاء' : 'Confirm cancellation'),
        content: Text(
          isAr
              ? 'سيتم إلغاء الرحلة وإبلاغ الزبون والسائق، وتحرير السائق. لن يُخصم رصيد ولن تُعاد عمولة.\n\nالسبب: $reason'
              : 'This cancels the ride, notifies the customer and driver, and releases the driver. Wallets and commissions are not changed.\n\nReason: $reason',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(isAr ? 'رجوع' : 'Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(isAr ? 'تأكيد الإلغاء' : 'Confirm cancellation'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('adminCancelActiveRide')
          .call({
        'rideId': widget.rideId,
        'reason': reason,
        'confirmed': true,
      });
      if (!mounted) return;
      final cancelled = result.data is Map && result.data['cancelled'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cancelled
                ? (isAr ? 'تم إلغاء الرحلة إدارياً' : 'Ride cancelled')
                : (isAr
                    ? 'الرحلة لم تُلغَ. قد تكون مكتملة أو ملغاة مسبقاً.'
                    : 'The ride was not cancelled.'),
          ),
        ),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      final settled = (error.message ?? '').contains('settled');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            settled
                ? (isAr
                    ? 'لا يمكن إلغاء رحلة مُسوّاة مالياً.'
                    : 'A financially settled ride cannot be cancelled.')
                : (error.message ?? error.code),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
