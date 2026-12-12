import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';

class DriverDashboardHeader extends StatelessWidget {
  const DriverDashboardHeader({
    super.key,
    required this.onMenu,
    required this.onWallet,
  });

  final VoidCallback onMenu;
  final VoidCallback onWallet;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            _DashboardIconButton(
              label: isAr ? 'المحفظة' : 'Wallet',
              icon: Icons.account_balance_wallet_outlined,
              onPressed: onWallet,
            ),
            Expanded(
              child: Text(
                isAr ? 'لوحة السائق' : 'Driver dashboard',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: CustomerPalette.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            _DashboardIconButton(
              label: isAr ? 'القائمة' : 'Menu',
              icon: Icons.menu,
              onPressed: onMenu,
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardIconButton extends StatelessWidget {
  const _DashboardIconButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    style: IconButton.styleFrom(
      backgroundColor: CustomerPalette.card,
      foregroundColor: CustomerPalette.navy,
      side: const BorderSide(color: CustomerPalette.cardBorder),
      minimumSize: const Size.square(48),
    ),
    onPressed: onPressed,
    icon: Icon(icon),
  );
}

class DriverDashboardGreeting extends StatelessWidget {
  const DriverDashboardGreeting({super.key, required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        ProfileAvatarCircle.driver(
          driverId: driver.uid,
          name: driver.name,
          profilePhotoUrl: driver.profilePhotoUrl,
          radius: 25,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr ? 'أهلاً بك، كابتن' : 'Welcome, Captain',
                style: text.bodyMedium?.copyWith(
                  color: CustomerPalette.textSecondary,
                ),
              ),
              Text(
                driver.name.trim().isEmpty
                    ? (isAr ? 'حساب السائق' : 'Driver account')
                    : driver.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleLarge?.copyWith(
                  color: CustomerPalette.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class DriverAvailabilityCard extends StatelessWidget {
  const DriverAvailabilityCard({
    super.key,
    required this.isOnline,
    required this.isUpdating,
    required this.hasWorkArea,
    required this.workArea,
    required this.canChangeArea,
    required this.onChangeWorkArea,
    required this.onToggleOnline,
  });

  final bool isOnline;
  final bool isUpdating;
  final bool hasWorkArea;
  final String workArea;
  final bool canChangeArea;
  final VoidCallback onChangeWorkArea;
  final ValueChanged<bool> onToggleOnline;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final text = Theme.of(context).textTheme;
    final statusColor = isOnline
        ? const Color(0xFF166534)
        : CustomerPalette.textSecondary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CustomerPalette.card,
        border: Border.all(color: CustomerPalette.cardBorder),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Text(
                  isOnline
                      ? (isAr ? 'متصل' : 'Online')
                      : (isAr ? 'غير متصل' : 'Offline'),
                  style: text.labelMedium?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: CustomerPalette.orangeDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'منطقة العمل' : 'Work area',
                      style: text.labelMedium?.copyWith(
                        color: CustomerPalette.textSecondary,
                      ),
                    ),
                    Text(
                      workArea,
                      style: text.titleSmall?.copyWith(
                        color: CustomerPalette.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: canChangeArea ? onChangeWorkArea : null,
                style: TextButton.styleFrom(
                  foregroundColor: CustomerPalette.orangeDark,
                ),
                child: Text(isAr ? 'تغيير' : 'Change'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('driver-availability-action'),
            onPressed: isUpdating || !hasWorkArea
                ? null
                : () => onToggleOnline(!isOnline),
            style: FilledButton.styleFrom(
              backgroundColor: isOnline
                  ? CustomerPalette.navySecondary
                  : CustomerPalette.orange,
              foregroundColor: isOnline ? Colors.white : CustomerPalette.navy,
              minimumSize: const Size.fromHeight(48),
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
            icon: isUpdating
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isOnline ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
            label: Text(
              isOnline
                  ? (isAr ? 'إيقاف العمل' : 'Stop working')
                  : (isAr ? 'ابدأ استقبال الطلبات' : 'Start receiving trips'),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
