import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/features/driver/widgets/driver_incoming_offer_page.dart';

/// Opens the approved incoming-request screen. This is the screen a driver
/// sees when a ride offer arrives, including from a notification tap.
class DriverRideOfferDialog {
  DriverRideOfferDialog._();

  static String? _showingRideId;

  static Future<void> showIfNeeded(
    BuildContext context, {
    required String rideId,
    Ride? initialRide,
  }) async {
    if (rideId.isEmpty) return;
    if (_showingRideId == rideId) return;
    if (NotificationService.wasDriverOfferSuppressed(rideId)) return;

    _showingRideId = rideId;
    try {
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => DriverIncomingOfferPage(
            rideId: rideId,
            initialRide: initialRide,
          ),
        ),
      );
    } finally {
      if (_showingRideId == rideId) _showingRideId = null;
    }
  }
}
