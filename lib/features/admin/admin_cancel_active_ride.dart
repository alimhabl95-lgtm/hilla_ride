/// Whether the admin ride page may offer administrative cancellation.
/// Managers may always cancel an active, unsettled ride. Assistants need
/// active-ride or ride-history permission, matching adminCancelActiveRide.
bool adminCanCancelActiveRide({
  required bool isManager,
  required bool hasActiveRidesPermission,
  required bool hasRideHistoryPermission,
  required String status,
  required bool earningsApplied,
  required bool cashCollected,
}) {
  final allowed = isManager ||
      hasActiveRidesPermission ||
      hasRideHistoryPermission;
  if (!allowed) return false;
  if (status == 'completed' || status == 'cancelled') return false;
  if (earningsApplied || cashCollected) return false;
  const active = {
    'searching',
    'matched',
    'accepted',
    'inProgress',
    'awaitingCashPayment',
  };
  return active.contains(status);
}

bool adminRideIsFinanciallySettled({
  required bool earningsApplied,
  required bool cashCollected,
}) {
  return earningsApplied || cashCollected;
}
