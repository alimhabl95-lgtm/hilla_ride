import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/features/driver/driver_ride_reminder_logic.dart';
import 'package:provider/provider.dart';

/// Watches the driver's existing location stream for an accepted ride and
/// shows local reminders. Never changes ride status by itself.
class DriverRideReminderHost extends StatefulWidget {
  const DriverRideReminderHost({
    super.key,
    required this.ride,
    required this.arrivedAtPickup,
    required this.onArrivedPressed,
    required this.child,
  });

  final Ride ride;
  final bool arrivedAtPickup;
  final VoidCallback onArrivedPressed;
  final Widget child;

  @override
  State<DriverRideReminderHost> createState() => _DriverRideReminderHostState();
}

class _DriverRideReminderHostState extends State<DriverRideReminderHost> {
  static const _logic = DriverRideReminderLogic();
  var _state = const DriverRideReminderState();
  var _dialogOpen = false;
  StreamSubscription<Position>? _sub;
  String? _rideId;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant DriverRideReminderHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ride.id != widget.ride.id ||
        oldWidget.ride.status != widget.ride.status) {
      _state = const DriverRideReminderState();
      _bind();
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  void _bind() {
    unawaited(_sub?.cancel());
    _sub = null;
    _rideId = widget.ride.id;
    if (widget.ride.status != RideStatus.accepted) return;
    _sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      ),
    ).listen(_onPosition, onError: (_) {});
  }

  void _onPosition(Position position) {
    if (!mounted || widget.ride.status != RideStatus.accepted) return;
    if (_rideId != widget.ride.id) return;
    final distance = Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      widget.ride.pickupLat,
      widget.ride.pickupLng,
    );
    final decision = _logic.evaluate(
      state: _state,
      now: DateTime.now(),
      distanceToPickupMeters: distance,
      locationAt: position.timestamp,
      accuracyMeters: position.accuracy.isFinite ? position.accuracy : null,
      arrivedPressed: widget.arrivedAtPickup,
      rideStarted: false,
    );
    _state = decision.next;
    final kind = decision.kind;
    if (kind == null || _dialogOpen) return;
    unawaited(_present(kind));
  }

  Future<void> _present(DriverRideReminderKind kind) async {
    if (!mounted || _dialogOpen) return;
    _dialogOpen = true;
    final isAr =
        Localizations.localeOf(context).languageCode.toLowerCase().startsWith('ar');
    final title = isAr ? 'تذكير الرحلة' : 'Ride reminder';
    final body = kind == DriverRideReminderKind.arrival
        ? (isAr
            ? 'كابتن، وصلت لموقع الزبون؟ لا تنسى تضغط زر وصلت إلى الزبون.'
            : 'Captain, did you reach the customer? Remember to press Arrived.')
        : (isAr
            ? 'كابتن، لا تنسى بدء الرحلة!'
            : 'Captain, do not forget to start the ride!');

    try {
      HapticFeedback.heavyImpact();
      await NotificationService.notifyDriverRideReminder(
        title: title,
        body: body,
        rideId: widget.ride.id,
      );
    } catch (_) {}

    if (!mounted) {
      _dialogOpen = false;
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        if (kind == DriverRideReminderKind.arrival) {
          return AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(isAr ? 'لاحقاً' : 'Later'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  widget.onArrivedPressed();
                  unawaited(
                    context.read<AppState>().rideService.markArrivedAtPickup(
                          widget.ride.id,
                        ),
                  );
                },
                child: Text(isAr ? 'وصلت إلى الزبون' : 'Arrived at customer'),
              ),
            ],
          );
        }
        return AlertDialog(
          title: Text(title),
          content: Text(body),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () {
                _state = _state.copyWith(customerStillBoarding: true);
                Navigator.of(dialogContext).pop();
              },
              child: Text(isAr ? 'الزبون لم يصعد بعد' : 'Customer not boarded yet'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1B7A3A),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(
                  context.read<AppState>().rideService.startRide(widget.ride.id),
                );
              },
              child: Text(isAr ? 'بدء الرحلة' : 'Start ride'),
            ),
          ],
        );
      },
    );
    _dialogOpen = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
