/// Lets the app bar "Current ride" control reopen the active-ride UI from home.
class CustomerRideNavigation {
  CustomerRideNavigation._();

  static void Function(String rideId)? openActiveRideSession;
  static void Function()? minimizeActiveRideSession;

  /// Set when a notification is tapped before the customer home is on screen.
  static String? pendingRideId;

  static void openSession(String rideId) {
    if (rideId.isEmpty) return;
    pendingRideId = rideId;
    openActiveRideSession?.call(rideId);
  }

  static void minimizeSession() {
    minimizeActiveRideSession?.call();
  }
}
