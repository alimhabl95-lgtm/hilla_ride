import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

const _cancelTitle = 'إلغاء المشوار';
const _cancelMessage = 'هل أنت متأكد من رغبتك في إلغاء المشوار؟';
const _cancelStay = 'الاستمرار بالمشوار';
const _cancelYes = 'نعم، إلغاء';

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
      return StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text(_cancelTitle),
          content: const Text(_cancelMessage),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(dialogContext).pop(false),
              child: const Text(_cancelStay),
            ),
            FilledButton(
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
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(_cancelYes),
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
