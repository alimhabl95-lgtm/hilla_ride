/// Pure GPS reminder decisions for an accepted ride.
/// Never changes ride status — the driver must press Arrived / Start Ride.
class DriverRideReminderLogic {
  const DriverRideReminderLogic({
    this.nearMeters = 200,
    this.awayMeters = 200,
    this.maxAccuracyMeters = 80,
    this.maxLocationAge = const Duration(seconds: 45),
    this.sustainedNearSamples = 2,
    this.arrivalCooldownoldown = const Duration(minutes: 3),
    this.startCooldownoldown = const Duration(minutes: 2),
  });

  final double nearMeters;
  final double awayMeters;
  final double maxAccuracyMeters;
  final Duration maxLocationAge;
  final int sustainedNearSamples;
  final Duration arrivalCooldownoldown;
  final Duration startCooldownoldown;

  bool locationUsable({
    required DateTime now,
    required DateTime? locationAt,
    required double? accuracyMeters,
  }) {
    if (locationAt == null) return false;
    if (now.difference(locationAt) > maxLocationAge) return false;
    if (accuracyMeters != null && accuracyMeters > maxAccuracyMeters) {
      return false;
    }
    return true;
  }

  DriverRideReminderDecision evaluate({
    required DriverRideReminderState state,
    required DateTime now,
    required double distanceToPickupMeters,
    required DateTime? locationAt,
    required double? accuracyMeters,
    required bool arrivedPressed,
    required bool rideStarted,
  }) {
    if (rideStarted) {
      return DriverRideReminderDecision(
        next: state.copyWith(nearStreak: 0, wasNearPickup: false),
      );
    }
    if (!locationUsable(
      now: now,
      locationAt: locationAt,
      accuracyMeters: accuracyMeters,
    )) {
      return DriverRideReminderDecision(next: state.copyWith(nearStreak: 0));
    }

    final near = distanceToPickupMeters <= nearMeters;
    final away = distanceToPickupMeters >= awayMeters;
    var next = state;
    DriverRideReminderKind? kind;

    if (!arrivedPressed) {
      if (near) {
        final streak = state.nearStreak + 1;
        next = state.copyWith(nearStreak: streak, wasNearPickup: true);
        final cooled = state.lastArrivalReminderAt == null ||
            now.difference(state.lastArrivalReminderAt!) >= arrivalCooldownoldown;
        if (streak >= sustainedNearSamples &&
            !state.arrivalReminderShown &&
            cooled) {
          kind = DriverRideReminderKind.arrival;
          next = next.copyWith(
            arrivalReminderShown: true,
            lastArrivalReminderAt: now,
          );
        }
      } else {
        next = state.copyWith(nearStreak: 0);
      }
    } else {
      next = state.copyWith(nearStreak: 0, wasNearPickup: true);
    }

    if (near && state.customerStillBoarding) {
      next = next.copyWith(
        nearAgainSinceStartReminder: true,
        customerStillBoarding: false,
      );
    }

    if (kind == null &&
        !rideStarted &&
        (arrivedPressed || state.wasNearPickup) &&
        away &&
        !state.customerStillBoarding) {
      final cooled = state.lastStartReminderAt == null ||
          now.difference(state.lastStartReminderAt!) >= startCooldownoldown;
      final allowRepeat =
          !state.startReminderShown || state.nearAgainSinceStartReminder;
      if (cooled && allowRepeat) {
        kind = DriverRideReminderKind.startRide;
        next = next.copyWith(
          startReminderShown: true,
          lastStartReminderAt: now,
          nearAgainSinceStartReminder: false,
        );
      }
    }

    return DriverRideReminderDecision(kind: kind, next: next);
  }
}

enum DriverRideReminderKind { arrival, startRide }

class DriverRideReminderState {
  const DriverRideReminderState({
    this.nearStreak = 0,
    this.wasNearPickup = false,
    this.arrivalReminderShown = false,
    this.startReminderShown = false,
    this.nearAgainSinceStartReminder = false,
    this.customerStillBoarding = false,
    this.lastArrivalReminderAt,
    this.lastStartReminderAt,
  });

  final int nearStreak;
  final bool wasNearPickup;
  final bool arrivalReminderShown;
  final bool startReminderShown;
  final bool nearAgainSinceStartReminder;
  final bool customerStillBoarding;
  final DateTime? lastArrivalReminderAt;
  final DateTime? lastStartReminderAt;

  DriverRideReminderState copyWith({
    int? nearStreak,
    bool? wasNearPickup,
    bool? arrivalReminderShown,
    bool? startReminderShown,
    bool? nearAgainSinceStartReminder,
    bool? customerStillBoarding,
    DateTime? lastArrivalReminderAt,
    DateTime? lastStartReminderAt,
  }) {
    return DriverRideReminderState(
      nearStreak: nearStreak ?? this.nearStreak,
      wasNearPickup: wasNearPickup ?? this.wasNearPickup,
      arrivalReminderShown: arrivalReminderShown ?? this.arrivalReminderShown,
      startReminderShown: startReminderShown ?? this.startReminderShown,
      nearAgainSinceStartReminder:
          nearAgainSinceStartReminder ?? this.nearAgainSinceStartReminder,
      customerStillBoarding:
          customerStillBoarding ?? this.customerStillBoarding,
      lastArrivalReminderAt:
          lastArrivalReminderAt ?? this.lastArrivalReminderAt,
      lastStartReminderAt: lastStartReminderAt ?? this.lastStartReminderAt,
    );
  }
}

class DriverRideReminderDecision {
  const DriverRideReminderDecision({this.kind, required this.next});

  final DriverRideReminderKind? kind;
  final DriverRideReminderState next;
}
