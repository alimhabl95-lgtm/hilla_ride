import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/driver_monthly_ride_stats_service.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Completed/cancelled counts for today (local day).
class DriverDashboardDailyStatCards extends StatelessWidget {
  const DriverDashboardDailyStatCards({super.key, required this.driverId});

  final String driverId;

  @override
  Widget build(BuildContext context) {
    final statsService = context.read<AppState>().driverMonthlyRideStatsService;

    return StreamBuilder<DriverCalendarDayStats>(
      stream: statsService.watchTodayStats(driverId),
      builder: (context, snapshot) => DriverDailyCounts(stats: snapshot.data),
    );
  }
}

class DriverDailyCounts extends StatelessWidget {
  const DriverDailyCounts({super.key, required this.stats});

  final DriverCalendarDayStats? stats;

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context)!.localeName.startsWith('ar');
    return Row(
      children: [
        Expanded(
          child: _DashboardDayStatCard(
            value: stats == null ? '—' : '${stats!.completed}',
            label: isAr ? 'رحلات اليوم المكتملة' : 'Completed rides today',
            tint: const Color(0xFFF0FDF4),
            iconBackground: const Color(0xFF166534),
            icon: Icons.check,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: _DashboardDayStatCard(
            value: stats == null ? '—' : '${stats!.cancelled}',
            label: isAr ? 'رحلات اليوم الملغاة' : 'Cancelled rides today',
            tint: const Color(0xFFFDECEC),
            iconBackground: AppBrandAssets.brandDanger,
            icon: Icons.close,
          ),
        ),
      ],
    );
  }
}

class _DashboardDayStatCard extends StatelessWidget {
  const _DashboardDayStatCard({
    required this.value,
    required this.label,
    required this.tint,
    required this.iconBackground,
    required this.icon,
  });

  final String value;
  final String label;
  final Color tint;
  final Color iconBackground;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBackground,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: CustomerPalette.navy,
              height: 1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: CustomerPalette.textSecondary,
              fontWeight: FontWeight.w700,
              height: 1.25,
              fontSize: 12,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
