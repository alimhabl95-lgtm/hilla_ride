import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';

class DriverDashboardHeader extends StatelessWidget {
  const DriverDashboardHeader({
    super.key,
    required this.onMenu,
    required this.onWallet,
    this.onNotifications,
    this.unreadNotifications = 0,
  });

  final VoidCallback onMenu;
  final VoidCallback onWallet;
  final VoidCallback? onNotifications;
  final int unreadNotifications;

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
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/images/app_logo.png',
                    height: 28,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Hello TukTuk',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: CustomerPalette.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            _DashboardIconButton(
              label: isAr ? 'الإشعارات' : 'Notifications',
              icon: Icons.notifications_none,
              badgeCount: unreadNotifications,
              onPressed: onNotifications ?? onMenu,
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
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final int badgeCount;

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
    icon: Badge(
      isLabelVisible: badgeCount > 0,
      backgroundColor: const Color(0xFFE11D48),
      label: Text(badgeCount > 9 ? '9+' : '$badgeCount'),
      child: Icon(icon),
    ),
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
          Text(
            isOnline
                ? (isAr
                    ? 'أنت متاح لاستقبال طلبات المشاوير'
                    : 'You are available for ride requests')
                : (isAr
                    ? 'أنت غير متاح لاستقبال طلبات المشاوير'
                    : 'You are not available for ride requests'),
            style: text.bodyMedium?.copyWith(
              color: CustomerPalette.navy,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            key: const ValueKey('driver-availability-action'),
            onPressed: isUpdating || !hasWorkArea
                ? null
                : () => onToggleOnline(!isOnline),
            style: FilledButton.styleFrom(
              backgroundColor: isOnline
                  ? const Color(0xFF1D4ED8)
                  : const Color(0xFFDC2626),
              disabledBackgroundColor: isOnline
                  ? const Color(0xFF1D4ED8).withValues(alpha: 0.7)
                  : const Color(0xFFDC2626).withValues(alpha: 0.7),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            child: isUpdating
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.power_settings_new_rounded,
                            color: isOnline
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFFDC2626),
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(isOnline ? (isAr ? 'مفتوح' : 'Open') : (isAr ? 'مغلق' : 'Closed')),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
