import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

const _cancelRed = Color(0xFFC62828);
const _cancelGreen = Color(0xFF1B7A3A);

bool _cancelDialogOpen = false;
final Set<String> _cancelInFlight = {};

/// Asks before cancelling. The ride stays active until the customer confirms.
Future<bool> cancelCustomerRideAndExit(
  BuildContext context,
  String rideId,
) async {
  if (_cancelDialogOpen || _cancelInFlight.contains(rideId)) return false;
  _cancelDialogOpen = true;
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  final services = context.read<AppState>().rideService;
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      var busy = false;
      final isAr = l10n.localeName.startsWith('ar');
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
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    return true;
  }
  return false;
}

bool customerCanCancelRide(RideStatus status) {
  return status != RideStatus.inProgress &&
      status != RideStatus.awaitingCashPayment &&
      status != RideStatus.completed &&
      status != RideStatus.cancelled;
}
