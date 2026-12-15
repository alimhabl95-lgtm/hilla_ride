import 'package:hilla_ride/core/models/app_models.dart';

enum RideOfflineAction { arrived, start, complete, cash }

class RideQueuedAction {
  const RideQueuedAction({
    required this.rideId,
    required this.action,
    required this.clientEventId,
    required this.atMs,
    required this.seq,
    this.synced = false,
  });

  final String rideId;
  final RideOfflineAction action;
  final String clientEventId;
  final int atMs;
  final int seq;
  final bool synced;

  RideQueuedAction copyWith({bool? synced}) {
    return RideQueuedAction(
      rideId: rideId,
      action: action,
      clientEventId: clientEventId,
      atMs: atMs,
      seq: seq,
      synced: synced ?? this.synced,
    );
  }

  Map<String, Object> toMap() => {
        'rideId': rideId,
        'action': action.name,
        'clientEventId': clientEventId,
        'atMs': atMs,
        'seq': seq,
        'synced': synced,
      };

  static RideQueuedAction? fromMap(Map<String, dynamic> data) {
    final rideId = '${data['rideId'] ?? ''}';
    RideOfflineAction? parsed;
    for (final value in RideOfflineAction.values) {
      if (value.name == '${data['action'] ?? ''}') parsed = value;
    }
    if (rideId.isEmpty || parsed == null) return null;
    return RideQueuedAction(
      rideId: rideId,
      action: parsed,
      clientEventId: '${data['clientEventId'] ?? ''}',
      atMs: (data['atMs'] as num?)?.toInt() ?? 0,
      seq: (data['seq'] as num?)?.toInt() ?? 0,
      synced: data['synced'] == true,
    );
  }
}

RideStatus overlayRideStatus(
  RideStatus status, {
  required Iterable<RideOfflineAction> pending,
  bool customerReportedCompleted = false,
}) {
  var next = status;
  if (next == RideStatus.cancelled && !customerReportedCompleted) {
    return next;
  }
  for (final action in pending) {
    switch (action) {
      case RideOfflineAction.arrived:
        break;
      case RideOfflineAction.start:
        if (next == RideStatus.accepted ||
            (next == RideStatus.cancelled && customerReportedCompleted)) {
          next = RideStatus.inProgress;
        }
      case RideOfflineAction.complete:
        if (next == RideStatus.accepted ||
            next == RideStatus.inProgress ||
            (next == RideStatus.cancelled && customerReportedCompleted)) {
          next = RideStatus.awaitingCashPayment;
        }
      case RideOfflineAction.cash:
        if (next == RideStatus.inProgress ||
            next == RideStatus.awaitingCashPayment ||
            (next == RideStatus.cancelled && customerReportedCompleted)) {
          next = RideStatus.completed;
        }
    }
  }
  return next;
}

/// Driver home must not fall back to a cached assigned ride after the live
/// stream has emitted (including a confirmed null). Overlay-completed and
/// cash-collected rides close immediately.
Ride? resolveDriverHomeRide({
  required Ride? streamRide,
  required Ride? cachedRide,
  required bool streamReady,
  required String driverId,
  required Ride Function(Ride ride) overlay,
  bool optimisticActive = false,
}) {
  final raw = streamReady ? streamRide : cachedRide;
  if (raw == null) return null;
  final ride = overlay(raw);
  final assignedDriverId = ride.driverId;
  if (assignedDriverId != null &&
      assignedDriverId.isNotEmpty &&
      assignedDriverId != driverId) {
    return null;
  }
  if (ride.status == RideStatus.completed ||
      ride.status == RideStatus.cancelled ||
      ride.cashCollectedByDriver) {
    return null;
  }
  if (ride.status == RideStatus.accepted ||
      ride.status == RideStatus.inProgress ||
      ride.status == RideStatus.awaitingCashPayment) {
    return ride;
  }
  if (optimisticActive &&
      (ride.status == RideStatus.matched ||
          ride.status == RideStatus.searching)) {
    return ride;
  }
  return null;
}

enum CustomerRideLeavePlan { noop, cancel, reportCompleted, blocked }

CustomerRideLeavePlan planCustomerCancel({
  required RideStatus status,
  required bool tripCompleted,
}) {
  if (status == RideStatus.completed || status == RideStatus.cancelled) {
    return CustomerRideLeavePlan.noop;
  }
  if (tripCompleted) {
    if (status == RideStatus.searching || status == RideStatus.matched) {
      return CustomerRideLeavePlan.cancel;
    }
    return CustomerRideLeavePlan.reportCompleted;
  }
  if (status == RideStatus.inProgress ||
      status == RideStatus.awaitingCashPayment) {
    return CustomerRideLeavePlan.blocked;
  }
  return CustomerRideLeavePlan.cancel;
}

bool isOfflineRideError(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('unavailable') ||
      text.contains('network') ||
      text.contains('socket') ||
      text.contains('deadline') ||
      text.contains('timeout') ||
      text.contains('offline') ||
      text.contains('failed host lookup') ||
      text.contains('connection');
}

/// `syncDriverRideActions` is not on production yet. Fall back to startRide /
/// endRideAwaitingCash / confirmCashCollected so reconnect still writes.
bool isMissingRideSyncCallable(Object error) {
  final text = error.toString().toLowerCase();
  if (text.contains('ride_not_found') ||
      text.contains('not your ride') ||
      text.contains('ride_cancelled') ||
      text.contains('ride_unavailable') ||
      text.contains('ride_not_ready')) {
    return false;
  }
  return text.contains('not-found') ||
      text.contains('not_found') ||
      text.contains('notfound') ||
      text.contains('unimplemented') ||
      text.contains('not found');
}
