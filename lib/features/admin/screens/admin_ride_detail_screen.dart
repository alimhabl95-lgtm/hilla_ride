import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/features/admin/screens/admin_customer_detail_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ride_promo_summary.dart';
import 'package:hilla_ride/features/shared/widgets/ride_earnings_summary.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class AdminRideDetailScreen extends StatefulWidget {
  const AdminRideDetailScreen({super.key, required this.ride});

  final Ride ride;

  @override
  State<AdminRideDetailScreen> createState() => _AdminRideDetailScreenState();
}

class _AdminRideDetailScreenState extends State<AdminRideDetailScreen> {
  bool _cancelling = false;

  bool get _canAdminCancel {
    final s = widget.ride.status;
    return s != RideStatus.completed && s != RideStatus.cancelled;
  }

  Future<void> _adminCancelRide() async {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final reasonController = TextEditingController();
    try {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'إلغاء المشوار' : 'Cancel ride'),
        content: TextField(
          controller: reasonController,
          decoration: InputDecoration(
            labelText: isAr ? 'سبب الإلغاء (إلزامي)' : 'Cancellation reason (required)',
          ),
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'رجوع' : 'Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'تأكيد الإلغاء' : 'Confirm cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final reason = reasonController.text.trim();
    if (reason.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'أدخل سبب الإلغاء' : 'Enter a cancellation reason',
          ),
        ),
      );
      return;
    }
    setState(() => _cancelling = true);
    try {
      await context.read<AppState>().adminService.adminCancelActiveRide(
            rideId: widget.ride.id,
            reason: reason,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isAr ? 'تم إلغاء المشوار' : 'Ride cancelled'),
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
    } finally {
      reasonController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ride = widget.ride;
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final adminService = context.read<AppState>().adminService;
    final driverService = context.read<AppState>().driverService;
    const fareService = FareService();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tripDetailsTitle),
        actions: [
          if (_canAdminCancel)
            TextButton(
              onPressed: _cancelling ? null : _adminCancelRide,
              child: _cancelling
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(isAr ? 'إلغاء إداري' : 'Admin cancel'),
            ),
        ],
      ),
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

              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                          if (ride.cancelledBy.trim().isNotEmpty)
                            Text(
                              l10n.localeName.startsWith('ar')
                                  ? 'ألغاها: ${ride.cancellationLabel(isAr: true)}'
                                  : 'Cancelled by: ${ride.cancelledBy}',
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
                          Text('${l10n.pickup}: ${ride.pickupLabel}'),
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
                            Text(
                              driver.isOnline ? l10n.goOnline : l10n.goOffline,
                            ),
                            if (driver.latitude != null &&
                                driver.longitude != null)
                              Text(
                                '${driver.latitude!.toStringAsFixed(5)}, ${driver.longitude!.toStringAsFixed(5)}',
                              ),
                          ],
                          const SizedBox(height: 8),
                          Text('${l10n.destination}: ${ride.destinationLabel}'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.tripMapTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 280,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: GoogleMapView(
                        initialPosition: LatLng(ride.pickupLat, ride.pickupLng),
                        zoom: 13,
                        markers: _tripMarkers(ride, driver),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Set<Marker> _tripMarkers(Ride ride, DriverProfile? driver) {
    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('pickup'),
        position: LatLng(ride.pickupLat, ride.pickupLng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(title: ride.pickupLabel),
      ),
      Marker(
        markerId: const MarkerId('destination'),
        position: LatLng(ride.destinationLat, ride.destinationLng),
        icon: BitmapDescriptor.defaultMarker,
        infoWindow: InfoWindow(title: ride.destinationLabel),
      ),
    };

    if (driver?.latitude != null && driver?.longitude != null) {
      markers.add(
        Marker(
          markerId: MarkerId('driver_${driver!.uid}'),
          position: LatLng(driver.latitude!, driver.longitude!),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          infoWindow: InfoWindow(title: driver.name),
        ),
      );
    }

    return markers;
  }
}
