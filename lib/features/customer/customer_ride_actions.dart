import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomerTripReports {
  CustomerTripReports._();
  static const _key = 'customer_trip_completed_v1';
  static final ids = <String>{};
  static var _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      ids.addAll(prefs.getStringList(_key) ?? const []);
    } catch (_) {}
    _loaded = true;
  }

  static bool has(String rideId) => ids.contains(rideId);

  static Future<void> mark(String rideId) async {
    ids.add(rideId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, ids.toList());
    } catch (_) {}
  }
}

const _cancelRed = Color(0xFFC62828);
const _cancelGreen = Color(0xFF1B7A3A);

bool _cancelDialogOpen = false;
final Set<String> _cancelInFlight = {};

bool _assignedForOfflineConflict(Ride? ride) {
  final driverId = ride?.driverId?.trim() ?? '';
  if (ride == null || driverId.isEmpty) return false;
  return ride.status == RideStatus.accepted ||
      ride.status == RideStatus.inProgress ||
      ride.status == RideStatus.awaitingCashPayment;
}

/// Leave the waiting screen without changing ride status.
void leaveCustomerRideWithoutCancelling(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
}

/// Asks before cancelling. Back/close leaves the trip active.
/// If a driver is assigned, asks whether the trip already completed so a
/// disconnected driver can still sync arrival/start/cash later.
Future<bool> cancelCustomerRideAndExit(
  BuildContext context,
  String rideId, {
  Ride? ride,
}) async {
  if (_cancelDialogOpen || _cancelInFlight.contains(rideId)) return false;
  await CustomerTripReports.load();
  _cancelDialogOpen = true;
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final services = context.read<AppState>().rideService;
  final isAr = l10n.localeName.startsWith('ar');

  var tripCompleted = false;
  if (_assignedForOfflineConflict(ride)) {
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(isAr ? 'هل اكتملت الرحلة؟' : 'Did the trip complete?'),
        content: Text(
          isAr
              ? 'إذا كان السائق بدون إنترنت واكتملت الرحلة، اختر نعم حتى لا تُلغى.'
              : 'If the driver is offline and the trip already finished, choose Yes so it is not cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(isAr ? 'استمرار المشوار' : 'Continue Ride'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(isAr ? 'لم تكتمل' : 'Not completed'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAr ? 'نعم، اكتملت' : 'Yes, completed'),
          ),
        ],
      ),
    );
    if (completed == null) {
      _cancelDialogOpen = false;
      return false;
    }
    tripCompleted = completed;
    if (!tripCompleted) {
      final plan = planCustomerCancel(
        status: ride!.status,
        tripCompleted: false,
      );
      if (plan == CustomerRideLeavePlan.blocked) {
        _cancelDialogOpen = false;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isAr
                  ? 'لا يمكن إلغاء المشوار بعد بدايته.'
                  : 'This ride can no longer be cancelled after it has started.',
            ),
          ),
        );
        return false;
      }
    }
  }

  if (!tripCompleted) {
    if (!context.mounted) {
      _cancelDialogOpen = false;
      return false;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var busy = false;
        return StatefulBuilder(
          builder: (context, setLocal) => AlertDialog(
            title: Text(isAr ? 'إلغاء المشوار' : 'Cancel ride'),
            content: Text(
              isAr
                  ? 'هل أنت متأكد من إلغاء المشوار؟'
                  : 'Are you sure you want to cancel the ride?',
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _cancelRed,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              if (_cancelInFlight.contains(rideId)) return;
                              _cancelInFlight.add(rideId);
                              setLocal(() => busy = true);
                              try {
                                await services
                                    .cancelRide(rideId)
                                    .timeout(const Duration(seconds: 20));
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop(true);
                                }
                              } on TimeoutException {
                                _cancelInFlight.remove(rideId);
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop(false);
                                }
                                messenger.showSnackBar(
                                  SnackBar(content: Text(l10n.bookRideFailed)),
                                );
                              } catch (_) {
                                _cancelInFlight.remove(rideId);
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop(false);
                                }
                                messenger.showSnackBar(
                                  SnackBar(content: Text(l10n.bookRideFailed)),
                                );
                              }
                            },
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isAr ? 'إلغاء المشوار' : 'Cancel Ride'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _cancelGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: busy
                          ? null
                          : () => Navigator.of(dialogContext).pop(false),
                      child: Text(isAr ? 'استمرار المشوار' : 'Continue Ride'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    _cancelDialogOpen = false;
    if (confirmed == true) {
      _cancelInFlight.remove(rideId);
      if (context.mounted) {
        leaveCustomerRideWithoutCancelling(context);
      }
      return true;
    }
    return false;
  }

  _cancelInFlight.add(rideId);
  await CustomerTripReports.mark(rideId);
  // Never call cancelRide here: production cancelRide ignores tripCompleted
  // and would drop an accepted fare while the driver is offline.
  unawaited(services.reportCustomerTripCompleted(rideId));
  _cancelDialogOpen = false;
  _cancelInFlight.remove(rideId);
  if (context.mounted) {
    leaveCustomerRideWithoutCancelling(context);
  }
  return true;
}

bool customerCanCancelRide(
  RideStatus status, {
  String? rideId,
  bool reported = false,
}) {
  if (reported || (rideId != null && CustomerTripReports.has(rideId))) {
    return false;
  }
  return status != RideStatus.inProgress &&
      status != RideStatus.awaitingCashPayment &&
      status != RideStatus.completed &&
      status != RideStatus.cancelled;
}
