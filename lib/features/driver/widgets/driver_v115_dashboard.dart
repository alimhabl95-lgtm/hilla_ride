import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:hilla_ride/core/diagnostics/ride_alert_diagnostics.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/driver_monthly_ride_stats_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/constants/babil_regions.dart';
import 'package:hilla_ride/core/widgets/google_map_view.dart';
import 'package:hilla_ride/core/widgets/map_marker_icons.dart';
import 'package:hilla_ride/features/driver/screens/driver_ride_diagnostics_screen.dart';
import 'package:hilla_ride/features/driver/screens/driver_trip_history_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_incoming_offer_page.dart';
import 'package:hilla_ride/features/driver/screens/driver_wallet_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_offer_queue.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

/// Approved v1.1.5 idle driver home. Uses existing wallet, rating, rewards,
/// and today's completed-ride counts. No new level system.
class DriverV115Dashboard extends StatefulWidget {
  const DriverV115Dashboard({
    super.key,
    required this.driver,
    required this.isUpdatingOnline,
    required this.walletConfig,
    required this.onToggleOnline,
    required this.onChangeWorkArea,
    required this.onMenu,
    this.requestsFocus = 0,
  });

  final DriverProfile driver;
  final bool isUpdatingOnline;
  final Stream<WalletConfig> walletConfig;
  final ValueChanged<bool> onToggleOnline;
  final VoidCallback onChangeWorkArea;
  final VoidCallback onMenu;
  final int requestsFocus;

  @override
  State<DriverV115Dashboard> createState() => _DriverV115DashboardState();
}

class _DriverV115DashboardState extends State<DriverV115Dashboard> {
  var _tab = 0;

  @override
  void initState() {
    super.initState();
    if (widget.requestsFocus > 0) _tab = 1;
  }

  @override
  void didUpdateWidget(DriverV115Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestsFocus != oldWidget.requestsFocus) {
      _tab = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Column(
      children: [
        Expanded(
          child: switch (_tab) {
            1 => DriverIncomingOfferPage(
                driver: widget.driver,
                embedded: true,
              ),
            2 => _RidesTab(driverId: widget.driver.uid),
            3 => _WalletTab(driver: widget.driver),
            4 => _ProfileTab(driver: widget.driver, onMenu: widget.onMenu),
            _ => _HomeTab(
                driver: widget.driver,
                isAr: isAr,
                isUpdatingOnline: widget.isUpdatingOnline,
                walletConfig: widget.walletConfig,
                onToggleOnline: widget.onToggleOnline,
                onChangeWorkArea: widget.onChangeWorkArea,
              ),
          },
        ),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) => setState(() => _tab = index),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: isAr ? 'الرئيسية' : 'Home',
            ),
            NavigationDestination(
              icon: _RequestBadge(
                driverId: widget.driver.uid,
                child: const Icon(Icons.inbox_outlined),
              ),
              selectedIcon: _RequestBadge(
                driverId: widget.driver.uid,
                child: const Icon(Icons.inbox),
              ),
              label: isAr ? 'الطلبات' : 'Requests',
            ),
            NavigationDestination(
              icon: const Icon(Icons.schedule),
              label: isAr ? 'رحلاتي' : 'My rides',
            ),
            NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: isAr ? 'المحفظة' : 'Wallet',
            ),
            NavigationDestination(
              icon: const Icon(Icons.person_outline),
              label: isAr ? 'الملف' : 'Profile',
            ),
          ],
        ),
      ],
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.driver,
    required this.isAr,
    required this.isUpdatingOnline,
    required this.walletConfig,
    required this.onToggleOnline,
    required this.onChangeWorkArea,
  });

  final DriverProfile driver;
  final bool isAr;
  final bool isUpdatingOnline;
  final Stream<WalletConfig> walletConfig;
  final ValueChanged<bool> onToggleOnline;
  final VoidCallback onChangeWorkArea;

  @override
  Widget build(BuildContext context) {
    final catalog = ServiceAreaCatalog.instance;
    final lat = driver.latitude ?? 32.47;
    final lng = driver.longitude ?? 44.43;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ProfileAvatarCircle.driver(
              driverId: driver.uid,
              name: driver.name,
              profilePhotoUrl: driver.profilePhotoUrl,
              radius: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    driver.name.trim().isEmpty
                        ? (isAr ? 'كابتن' : 'Captain')
                        : driver.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(Icons.star, size: 16, color: Color(0xFFF59E0B)),
                      const SizedBox(width: 4),
                      Text(
                        driver.rating.toStringAsFixed(1),
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (driver.approvalStatus == DriverApprovalStatus.approved) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.verified, size: 18, color: Color(0xFF2563EB)),
                      ],
                    ],
                  ),
                  Text(
                    isAr
                        ? 'الرحلات المكتملة ${driver.completedRidesCount}'
                        : 'Completed rides ${driver.completedRidesCount}',
                    style: const TextStyle(
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _PowerToggle(
          isOnline: driver.isOnline,
          isUpdating: isUpdatingOnline,
          enabled: driver.hasAssignedWorkArea,
          isAr: isAr,
          onPressed: () => onToggleOnline(!driver.isOnline),
        ),
        const SizedBox(height: 8),
        Text(
          driver.isOnline
              ? (isAr
                  ? 'أنت متاح لاستقبال طلبات المشاوير'
                  : 'You are available for ride requests')
              : (isAr
                  ? 'أنت غير متاح لاستقبال طلبات المشاوير'
                  : 'You are not available for ride requests'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: driver.isOnline
                ? const Color(0xFF166534)
                : const Color(0xFF991B1B),
            fontWeight: FontWeight.w700,
          ),
        ),
        StreamBuilder<WalletConfig>(
          stream: walletConfig,
          builder: (context, snapshot) {
            final config = snapshot.data ?? const WalletConfig();
            final blocked = driver.walletStatus == 'blocked' ||
                driver.walletBalanceIqd < config.minBalanceIqd;
            if (!blocked) return const SizedBox(height: 12);
            return Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Text(
                isAr
                    ? 'رصيد المحفظة غير كافٍ لاستقبال طلبات جديدة'
                    : 'Wallet balance is too low for new requests',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFB45309)),
              ),
            );
          },
        ),
        StreamBuilder<DriverCalendarDayStats>(
          stream: _todayStats(context, driver.uid),
          builder: (context, stats) {
            return StreamBuilder<WalletConfig>(
              stream: walletConfig,
              builder: (context, wallet) {
                return Row(
                  children: [
                    _StatTile(
                      icon: Icons.account_balance_wallet_outlined,
                      label: isAr ? 'الرصيد' : 'Balance',
                      value: _iqd(driver.walletBalanceIqd),
                    ),
                    _StatTile(
                      icon: Icons.route,
                      label: isAr ? 'مشاوير اليوم' : 'Today',
                      value: '${_todayCompleted(driver, stats.data?.completed ?? 0)}',
                    ),
                    _StatTile(
                      icon: Icons.emoji_events_outlined,
                      label: isAr ? 'المكافآت' : 'Rewards',
                      value: _iqd(driver.totalRewardsEarnedIqd),
                    ),
                  ],
                );
              },
            );
          },
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: _DriverPositionMap(latitude: lat, longitude: lng),
          ),
        ),
        const SizedBox(height: 10),
        ListenableBuilder(
          listenable: catalog,
          builder: (context, _) => Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              avatar: const Icon(Icons.electric_rickshaw, color: Color(0xFF2563EB)),
              label: Text(
                driver.hasAssignedWorkArea
                    ? _arabicWorkArea(catalog, driver, isAr)
                    : (isAr ? 'حدد منطقة العمل' : 'Choose a work area'),
              ),
              onPressed: driver.hasActiveRide ? null : onChangeWorkArea,
            ),
          ),
        ),
      ],
      ),
    );
  }
}

String _iqd(int amount) {
  final digits = amount.abs().toString();
  final groups = <String>[];
  for (var i = digits.length; i > 0; i -= 3) {
    final start = i - 3 < 0 ? 0 : i - 3;
    groups.add(digits.substring(start, i));
  }
  final text = groups.reversed.join(',');
  return amount < 0 ? '-$text د.ع' : '$text د.ع';
}

int _todayCompleted(DriverProfile driver, int fromHistory) {
  final todayKey = DriverMonthlyRideStatsService.dayKeyFor(DateTime.now());
  final fromAccount =
      driver.completedDayKey == todayKey ? driver.completedDayCount : 0;
  return fromHistory > fromAccount ? fromHistory : fromAccount;
}

Stream<DriverCalendarDayStats> _todayStats(BuildContext context, String driverId) {
  try {
    return context
        .read<AppState>()
        .driverMonthlyRideStatsService
        .watchTodayStats(driverId);
  } catch (_) {
    return Stream<DriverCalendarDayStats>.value(DriverCalendarDayStats.zero)
        .asBroadcastStream();
  }
}

String _arabicWorkArea(
  ServiceAreaCatalog catalog,
  DriverProfile driver,
  bool isAr,
) {
  final id = driver.assignedSubDistrictId;
  final named = catalog.localizedSubName(id, isAr: isAr);
  if (named.isNotEmpty && named != id) return named;
  final sub = BabilRegions.subDistrictById(driver.assignedDistrictId, id);
  final fallback = isAr ? sub.nameAr : sub.nameEn;
  if (fallback.trim().isNotEmpty) return fallback;
  return named;
}

class _PowerToggle extends StatelessWidget {
  const _PowerToggle({
    required this.isOnline,
    required this.isUpdating,
    required this.enabled,
    required this.isAr,
    required this.onPressed,
  });

  final bool isOnline;
  final bool isUpdating;
  final bool enabled;
  final bool isAr;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = isOnline ? const Color(0xFF2563EB) : const Color(0xFFDC2626);
    return SizedBox(
      height: 64,
      child: FilledButton(
        onPressed: !enabled || isUpdating ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          disabledBackgroundColor: color.withValues(alpha: 0.55),
          shape: const StadiumBorder(),
        ),
        child: isUpdating
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    const SizedBox(width: 18),
                    Expanded(
                      child: Text(
                      isOnline
                          ? (isAr ? 'مفتوح' : 'Online')
                          : (isAr ? 'مغلق' : 'Offline'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.power_settings_new,
                          color: color,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        elevation: 2,
        shadowColor: const Color(0x33000000),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF2563EB)),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RidesTab extends StatelessWidget {
  const _RidesTab({required this.driverId});

  final String driverId;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FilledButton(
        onPressed: () => DriverTripHistoryScreen.open(context, driverId),
        child: Text(AppLocalizations.of(context)!.myTripsTitle),
      ),
    );
  }
}

class _WalletTab extends StatelessWidget {
  const _WalletTab({required this.driver});

  final DriverProfile driver;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${driver.walletBalanceIqd} ${isAr ? 'د.ع' : 'IQD'}',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DriverWalletScreen(driver: driver),
                ),
              );
            },
            child: Text(isAr ? 'فتح المحفظة' : 'Open wallet'),
          ),
        ],
      ),
    );
  }
}

class _ProfileTab extends StatelessWidget {
  const _ProfileTab({required this.driver, required this.onMenu});

  final DriverProfile driver;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(driver.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
        Text(driver.phone),
        const SizedBox(height: 12),
        ListTile(
          leading: const Icon(Icons.settings),
          title: Text(isAr ? 'إعدادات الحساب' : 'Account settings'),
          onTap: onMenu,
        ),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ListTile(
            leading: const Icon(Icons.battery_alert_outlined),
            title: Text(isAr ? 'البطارية في الخلفية' : 'Background battery'),
            subtitle: Text(
              isAr
                  ? 'التطبيق يستمر بالتنبيهات بدون هذا الإذن. فتح الإعداد اختياري إذا أوقف النظام التطبيق.'
                  : 'Ride alerts continue without this exemption. Open settings only if the system is stopping the app.',
            ),
            onTap: () => NotificationService.openBatteryExemptionSettings(),
          ),
        if (rideAlertDiagnosticsEnabled &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android)
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('تشخيص التنبيهات'),
            subtitle: const Text('شاشة اختبار مؤقتة. لا تظهر في نسخة المتجر'),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DriverRideDiagnosticsScreen(driver: driver),
                ),
              );
            },
          ),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ListTile(
            leading: const Icon(Icons.layers_outlined),
            title: const Text('عرض الطلب فوق التطبيقات'),
            subtitle: const Text(
              'إذا رُفض الإذن تبقى الإشعارات عالية الأولوية هي البديل',
            ),
            onTap: () => NotificationService.openAndroidOverlaySettings(),
          ),
        ListTile(
          leading: const Icon(Icons.location_on_outlined),
          title: Text(isAr ? 'أذونات الموقع والإشعارات' : 'Location and notification permissions'),
          subtitle: Text(
            isAr
                ? 'فعّل الموقع الدقيق والإشعارات وقيود البطارية من إعدادات النظام'
                : 'Enable precise location, notifications, and battery access in system settings',
          ),
          onTap: () => openAppSettings(),
        ),
      ],
    );
  }
}

class _RequestBadge extends StatelessWidget {
  const _RequestBadge({required this.driverId, required this.child});

  final String driverId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Stream<List<Ride>> stream;
    try {
      stream = watchDriverOffers(driverId);
    } catch (_) {
      return child;
    }
    return StreamBuilder<List<Ride>>(
      stream: stream,
      builder: (context, snapshot) {
        final count = snapshot.data?.length ?? 0;
        if (count <= 0) return child;
        return Badge(
          label: Text('$count'),
          child: child,
        );
      },
    );
  }
}

class _DriverPositionMap extends StatefulWidget {
  const _DriverPositionMap({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  @override
  State<_DriverPositionMap> createState() => _DriverPositionMapState();
}

class _DriverPositionMapState extends State<_DriverPositionMap> {
  BitmapDescriptor? _icon;

  @override
  void initState() {
    super.initState();
    final inTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inTest) return;
    MapMarkerIcons.ensureLoaded().then((_) {
      if (!mounted) return;
      setState(() => _icon = MapMarkerIcons.driver);
    });
  }

  @override
  Widget build(BuildContext context) {
    final inTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inTest) {
      return const ColoredBox(
        color: Color(0xFFE5E7EB),
        child: Center(child: Icon(Icons.electric_rickshaw)),
      );
    }
    return GoogleMapView(
      initialPosition: LatLng(widget.latitude, widget.longitude),
      zoom: 15,
      markers: {
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(widget.latitude, widget.longitude),
          icon: _icon ?? BitmapDescriptor.defaultMarker,
        ),
      },
    );
  }
}
