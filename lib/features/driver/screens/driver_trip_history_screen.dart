import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/driver_monthly_ride_stats_service.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/shared/screens/ride_history_screen.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class DriverTripHistoryScreen extends StatelessWidget {
  const DriverTripHistoryScreen({super.key, required this.driverId});

  final String driverId;

  static void open(BuildContext context, String driverId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DriverTripHistoryScreen(driverId: driverId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RideHistoryScreen(
      driverId: driverId,
      title: l10n.myTripsTitle,
      driverOverview: (rides) =>
          _DriverTripOverview(driverId: driverId, rides: rides),
    );
  }
}

class _DriverTripOverview extends StatelessWidget {
  const _DriverTripOverview({required this.driverId, required this.rides});

  final String driverId;
  final List<Ride> rides;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final week = driverHistoryWeek(rides, now: DateTime.now());
    final statsService = context.read<AppState>().driverMonthlyRideStatsService;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CustomerPalette.card,
        border: Border.all(color: CustomerPalette.cardBorder),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PeriodSummary(
            title: isAr ? 'هذا الأسبوع' : 'This week',
            completed: week.completed,
            cancelled: week.cancelled,
            detail: isAr
                ? 'من الرحلات الأخيرة في السجل'
                : 'From recent trip history',
          ),
          const Divider(color: CustomerPalette.cardBorder, height: 20),
          StreamBuilder<DriverCalendarMonthStats>(
            stream: statsService.watchCalendarMonthStats(driverId),
            builder: (context, snapshot) {
              final month = snapshot.data;
              return _PeriodSummary(
                title: isAr ? 'هذا الشهر' : 'This month',
                completed: month?.completed,
                cancelled: month?.cancelled,
                detail: month == null
                    ? null
                    : '${l10n.yourEarningsTitle}: '
                          '${const FareService().formatIqd(month.earningsIqd, locale: l10n.localeName)}',
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PeriodSummary extends StatelessWidget {
  const _PeriodSummary({
    required this.title,
    required this.completed,
    required this.cancelled,
    this.detail,
  });

  final String title;
  final int? completed;
  final int? cancelled;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          '${l10n.completedRidesCount}: ${completed ?? '—'}  ·  '
          '${l10n.cancelledRidesCount}: ${cancelled ?? '—'}',
          style: text.bodyMedium,
        ),
        if (detail != null)
          Text(
            detail!,
            style: text.bodySmall?.copyWith(
              color: CustomerPalette.textSecondary,
            ),
          ),
      ],
    );
  }
}

/// Calendar-week summary for the displayed history, not a server-wide total.
({int completed, int cancelled}) driverHistoryWeek(
  Iterable<Ride> rides, {
  required DateTime now,
}) {
  final local = now.toLocal();
  final start = DateTime(
    local.year,
    local.month,
    local.day - (local.weekday - DateTime.monday),
  );
  var completed = 0;
  var cancelled = 0;
  for (final ride in rides) {
    final date = driverHistoryRideDate(ride);
    if (date == null || date.isBefore(start) || date.isAfter(local)) continue;
    if (ride.status == RideStatus.completed) completed++;
    if (ride.status == RideStatus.cancelled) cancelled++;
  }
  return (completed: completed, cancelled: cancelled);
}
