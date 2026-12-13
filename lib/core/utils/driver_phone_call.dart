import 'package:hilla_ride/core/models/app_models.dart';

/// The customer may open the device dialer only after the driver has accepted
/// and while that ride is still active.
bool customerMayCallAssignedDriver(RideStatus status) {
  return status == RideStatus.accepted ||
      status == RideStatus.inProgress ||
      status == RideStatus.awaitingCashPayment;
}

/// Builds a native dialer URI from a registered phone. Returns null when the
/// number is missing or too short to dial. Does not place the call itself.
Uri? driverDialUri(String phone) {
  final trimmed = phone.trim();
  if (trimmed.isEmpty) return null;
  final hasPlus = trimmed.startsWith('+');
  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 8 || digits.length > 15) return null;
  return Uri(scheme: 'tel', path: hasPlus ? '+$digits' : digits);
}
