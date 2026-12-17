import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';

class DriverDispatchStatusLabel {
  const DriverDispatchStatusLabel(this.label, this.background, this.foreground);

  final String label;
  final Color background;
  final Color foreground;
}

/// Separate busy, stale GPS, missing notifications, and dispatch eligibility.
/// GPS age uses the 60-minute dispatch window. Heartbeat time is not a substitute.
List<DriverDispatchStatusLabel> driverDispatchStatusLabels(
  DriverProfile driver, {
  required bool isAr,
}) {
  final labels = <DriverDispatchStatusLabel>[];
  if (driver.hasActiveRide) {
    labels.add(DriverDispatchStatusLabel(
      isAr ? 'مشغول' : 'Busy',
      const Color(0xFFEFF6FF),
      const Color(0xFF1D4ED8),
    ));
  }
  if (driver.isOnline && !driver.gpsFreshForDispatch) {
    labels.add(DriverDispatchStatusLabel(
      isAr ? 'موقع قديم' : 'GPS stale',
      const Color(0xFFFFFBEB),
      const Color(0xFFB45309),
    ));
  }
  if (driver.isOnline && !driver.hasNotificationToken) {
    labels.add(DriverDispatchStatusLabel(
      isAr ? 'الإشعار غير متاح' : 'Notifications unavailable',
      const Color(0xFFFEF2F2),
      const Color(0xFFB91C1C),
    ));
  }
  if (driver.dispatchEligible) {
    labels.add(DriverDispatchStatusLabel(
      isAr ? 'مؤهل للإرسال' : 'Dispatch eligible',
      const Color(0xFFECFDF5),
      const Color(0xFF047857),
    ));
  }
  return labels;
}
