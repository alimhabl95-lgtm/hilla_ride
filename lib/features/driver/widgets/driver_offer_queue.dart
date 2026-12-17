import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/utils/driver_offer_sort.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';

Stream<List<Ride>> watchDriverOffers(String driverId) {
  return FirebaseFirestore.instance
      .collection('rides')
      .where('offeredDriverIds', arrayContains: driverId)
      .limit(20)
      .snapshots()
      .map(
        (snap) => snap.docs
            .map((doc) => Ride.fromMap(doc.id, doc.data()))
            .where((ride) => ride.offeredDriverIds.contains(driverId))
            .toList(),
      );
}

void rememberOfferSound(String rideId) {
  // The Android ride channel already plays the two-second tone once.
  // Playing the asset here as well doubled the alert.
}

class DriverOfferQueue extends StatelessWidget {
  const DriverOfferQueue({super.key, required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return StreamBuilder<List<Ride>>(
      stream: watchDriverOffers(driver.uid),
      builder: (context, snapshot) {
        final now = DateTime.now();
        final hidden = driver.hasActiveRide ||
            NotificationService.androidOptimisticActiveRideId.value != null;
        final offers = hidden
            ? const <Ride>[]
            : sortIncomingOffers(
                snapshot.data ?? const [],
                driverLat: driver.latitude,
                driverLng: driver.longitude,
                now: now,
                viewerDriverId: driver.uid,
              );
        if (offers.isNotEmpty) {
          rememberOfferSound(offers.first.id);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                isAr
                    ? 'طلبات المشاوير (${offers.length})'
                    : 'Ride requests (${offers.length})',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ),
            Expanded(
              child: offers.isEmpty
                  ? Center(
                      child: Text(
                        isAr ? 'لا توجد طلبات حالياً' : 'No requests right now',
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      itemCount: offers.length,
                      itemBuilder: (context, index) {
                        return _OfferCard(
                          key: ValueKey(offers[index].id),
                          ride: offers[index],
                          driver: driver,
                          isAr: isAr,
                          now: now,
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

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    super.key,
    required this.ride,
    required this.driver,
    required this.isAr,
    required this.now,
  });

  final Ride ride;
  final DriverProfile driver;
  final bool isAr;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final pickupKm = estimatedPickupKm(
      driverLat: driver.latitude,
      driverLng: driver.longitude,
      pickupLat: ride.pickupLat,
      pickupLng: ride.pickupLng,
    );
    final remaining = offerRemaining(ride, now);
    final seconds = remaining == null ? null : remaining.inSeconds.clamp(0, 999);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '${ride.fareAmountIqd} ${isAr ? 'د.ع' : 'IQD'}',
                  style: const TextStyle(
                    color: Color(0xFF166534),
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
                const Spacer(),
                if (seconds != null)
                  Text(
                    '$seconds',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? '${ride.localizedPickup(isAr: true)} ← ${ride.localizedDestination(isAr: true)}'
                  : '${ride.pickupLabel} → ${ride.destinationLabel}',
            ),
            Text(
              isAr
                  ? 'بعد عنك تقريباً ${pickupKm == null ? '—' : '${(pickupKm * 1000).round()} متر'} · مسافة المشوار ${ride.distanceKm.toStringAsFixed(1)} كم'
                  : 'About ${pickupKm == null ? '—' : '${(pickupKm * 1000).round()} m'} to pickup · trip ${ride.distanceKm.toStringAsFixed(1)} km',
              style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                    ),
                    onPressed: () => _reject(context),
                    child: Text(isAr ? 'رفض' : 'Reject'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                    ),
                    onPressed: () => _accept(context),
                    child: Text(isAr ? 'قبول الرحلة' : 'Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _accept(BuildContext context) async {
    HapticFeedback.mediumImpact();
    try {
      await context.read<AppState>().rideService.acceptRide(
            rideId: ride.id,
            driverId: driver.uid,
            expectedFareIqd: ride.fareAmountIqd,
          );
      await NotificationService.stopAlertSound();
      NotificationService.markAndroidDriverAccepted(ride.id);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  Future<void> _reject(BuildContext context) async {
    HapticFeedback.selectionClick();
    try {
      await context.read<AppState>().rideService.rejectRide(
            rideId: ride.id,
            driverId: driver.uid,
          );
      NotificationService.suppressDriverRideOffer(ride.id);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }
}
