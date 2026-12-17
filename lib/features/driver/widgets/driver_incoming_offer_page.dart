import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/utils/driver_offer_sort.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/features/driver/widgets/driver_offer_queue.dart';
import 'package:provider/provider.dart';

/// The incoming-request screen the driver actually uses.
/// Pickup distance is straight-line. The booked trip distance is the value
/// already stored on the ride, so this screen does not call Directions.
class DriverIncomingOfferPage extends StatefulWidget {
  const DriverIncomingOfferPage({
    super.key,
    this.rideId,
    this.initialRide,
    this.driver,
    this.embedded = false,
  });

  final String? rideId;
  final Ride? initialRide;
  final DriverProfile? driver;
  final bool embedded;

  @override
  State<DriverIncomingOfferPage> createState() => _DriverIncomingOfferPageState();
}

class _DriverIncomingOfferPageState extends State<DriverIncomingOfferPage> {
  static const _fare = FareService();
  Ride? _selected;
  List<Ride> _offers = const [];
  DriverProfile? _driver;
  var _busy = false;
  Timer? _ticker;
  StreamSubscription<List<Ride>>? _offersSub;
  StreamSubscription<DriverProfile?>? _driverSub;

  @override
  void initState() {
    super.initState();
    _driver = widget.driver;
    _selected = widget.initialRide;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_offersSub?.cancel());
    unawaited(_driverSub?.cancel());
    super.dispose();
  }

  void _listen() {
    if (!mounted) return;
    final uid = _driver?.uid ??
        _maybeUserId();
    if (uid == null || uid.isEmpty) return;
    try {
      _offersSub = watchDriverOffers(uid).listen((rides) {
        if (!mounted) return;
        final driver = _driver;
        if (driver?.hasActiveRide == true ||
            NotificationService.androidOptimisticActiveRideId.value != null) {
          setState(() {
            _offers = const [];
            _selected = null;
          });
          return;
        }
        final sorted = sortIncomingOffers(
          rides,
          driverLat: driver?.latitude,
          driverLng: driver?.longitude,
          viewerDriverId: uid,
        );
        final selectedId = _selected?.id ?? widget.rideId;
        Ride? selected;
        if (selectedId != null && selectedId.isNotEmpty) {
          for (final ride in sorted) {
            if (ride.id == selectedId) selected = ride;
          }
        }
        selected ??= sorted.isEmpty ? _selected : sorted.first;
        if (selected != null &&
            !sorted.any((ride) => ride.id == selected!.id) &&
            offerStillOpen(selected, DateTime.now(), viewerDriverId: uid)) {
          sorted.insert(0, selected);
        }
        setState(() {
          _offers = sorted;
          _selected = selected;
        });
      });
    } catch (_) {}
    if (_driver == null) {
      try {
        _driverSub = context.read<AppState>().driverService.watchDriver(uid).listen((driver) {
          if (!mounted || driver == null) return;
          setState(() => _driver = driver);
        });
      } catch (_) {}
    }
  }

  String? _maybeUserId() {
    try {
      return context.read<AppState>().authService.currentUser?.uid;
    } catch (_) {
      return widget.driver?.uid;
    }
  }

  Future<void> _accept(Ride ride) async {
    if (_busy) return;
    final driverId = _driver?.uid ?? _maybeUserId();
    if (driverId == null || driverId.isEmpty) return;
    setState(() => _busy = true);
    HapticFeedback.lightImpact();
    try {
      await context.read<AppState>().rideService.acceptRide(
            rideId: ride.id,
            driverId: driverId,
            expectedFareIqd: ride.fareAmountIqd,
          );
      if (!mounted) return;
      NotificationService.markAndroidDriverAccepted(ride.id);
      NotificationService.stopAlertSound();
      if (!widget.embedded) Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      final raw = '$error';
      if (raw.contains('ride_unavailable') || raw.contains('ride_taken')) {
        NotificationService.clearDriverRideOffer(ride.id);
        if (!widget.embedded) Navigator.of(context).maybePop();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(raw)),
      );
      setState(() => _busy = false);
    }
  }

  Future<void> _reject(Ride ride) async {
    if (_busy) return;
    final driverId = _driver?.uid ?? _maybeUserId();
    if (driverId == null || driverId.isEmpty) return;
    setState(() => _busy = true);
    HapticFeedback.lightImpact();
    try {
      final appState = context.read<AppState>();
      final saveRejection = appState.driverMonthlyRideStatsService.recordRejection(
        driverId: driverId,
        rideId: ride.id,
      );
      await appState.rideService.rejectRide(rideId: ride.id, driverId: driverId);
      await saveRejection;
      if (!mounted) return;
      NotificationService.suppressDriverRideOffer(ride.id);
      NotificationService.stopAlertSound();
      if (!widget.embedded) Navigator.of(context).maybePop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final ride = _selected;
    final page = Column(
      children: [
        Container(
          width: double.infinity,
          color: const Color(0xFF111827),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              if (!widget.embedded)
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              Expanded(
                child: Text(
                  isAr ? 'طلب رحلة جديد' : 'New ride request',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (ride != null) _Countdown(ride: ride),
            ],
          ),
        ),
        Expanded(
          child: ride == null
              ? Center(
                  child: Text(isAr ? 'لا توجد طلبات حالياً' : 'No requests right now'),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: 220,
                        child: _OfferPreviewMap(ride: ride),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _fare.formatIqd(
                        ride.isLoyaltyFreeRide
                            ? ride.platformCompensationIqd
                            : ride.fareAmountIqd,
                        locale: isAr ? 'ar' : 'en',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF16A34A),
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _DetailLine(
                      label: isAr ? 'المسافة إلى نقطة الانطلاق' : 'Distance to pickup',
                      value: _pickupDistance(ride, isAr),
                    ),
                    _DetailLine(
                      label: isAr ? 'مسافة الرحلة المحجوزة' : 'Booked trip distance',
                      value: ride.distanceKm >= 0.05
                          ? '${ride.distanceKm.toStringAsFixed(1)} ${isAr ? 'كم' : 'km'}'
                          : (isAr ? 'غير متوفرة' : 'Unavailable'),
                    ),
                    _DetailLine(
                      label: isAr ? 'الانطلاق' : 'Pickup',
                      value: ride.localizedPickup(isAr: isAr),
                    ),
                    _DetailLine(
                      label: isAr ? 'الوجهة' : 'Destination',
                      value: ride.localizedDestination(isAr: isAr),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 56,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : () => _accept(ride),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                        ),
                        child: Text(
                          isAr ? 'قبول الرحلة' : 'Accept ride',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 56,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : () => _reject(ride),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                        ),
                        child: Text(
                          isAr ? 'رفض' : 'Reject',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (_offers.length > 1) ...[
                      const SizedBox(height: 16),
                      Text(
                        isAr ? 'طلبات أخرى' : 'Other requests',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      for (final other in _offers)
                        _OfferChoice(
                          ride: other,
                          selected: other.id == ride.id,
                          isAr: isAr,
                          onTap: () => setState(() => _selected = other),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
    if (widget.embedded) return page;
    return Scaffold(backgroundColor: Colors.white, body: SafeArea(child: page));
  }

  String _pickupDistance(Ride ride, bool isAr) {
    final km = estimatedPickupKm(
      driverLat: _driver?.latitude,
      driverLng: _driver?.longitude,
      pickupLat: ride.pickupLat,
      pickupLng: ride.pickupLng,
    );
    if (km == null) return isAr ? 'جاري التحديد' : 'Locating';
    return '${km.toStringAsFixed(1)} ${isAr ? 'كم' : 'km'}';
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final remaining = offerRemaining(ride, DateTime.now()) ?? Duration.zero;
    final seconds = remaining.inSeconds.clamp(0, 120);
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: seconds / 120,
            strokeWidth: 4,
            color: const Color(0xFF16A34A),
            backgroundColor: Colors.white24,
          ),
          Text(
            '$seconds',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF6B7280)),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _OfferChoice extends StatelessWidget {
  const _OfferChoice({
    required this.ride,
    required this.selected,
    required this.isAr,
    required this.onTap,
  });

  final Ride ride;
  final bool selected;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? const Color(0xFFEFF6FF) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? const Color(0xFF2563EB) : const Color(0xFFE5E7EB),
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ride.localizedPickup(isAr: isAr),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(ride.localizedDestination(isAr: isAr)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OfferPreviewMap extends StatelessWidget {
  const _OfferPreviewMap({required this.ride});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final inTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inTest) {
      return const ColoredBox(
        color: Color(0xFFE5E7EB),
        child: Center(child: Text('Route preview')),
      );
    }
    final pickup = LatLng(ride.pickupLat, ride.pickupLng);
    final destination = LatLng(ride.destinationLat, ride.destinationLng);
    return GoogleMapView(
      initialPosition: pickup,
      zoom: 13,
      markers: {
        Marker(
          markerId: const MarkerId('pickup'),
          position: pickup,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
        Marker(
          markerId: const MarkerId('destination'),
          position: destination,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      },
      polylines: {
        Polyline(
          polylineId: const PolylineId('booked'),
          points: [pickup, destination],
          color: const Color(0xFF2563EB),
          width: 4,
        ),
      },
    );
  }
}
