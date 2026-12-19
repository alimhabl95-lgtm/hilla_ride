import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/ride_offline_sync.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/services/ride_action_outbox.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/services/notification_service.dart';
import 'package:hilla_ride/core/theme/customer_palette.dart';
import 'package:hilla_ride/core/utils/android_waze_navigation.dart';
import 'package:hilla_ride/core/utils/driver_place_label.dart';
import 'package:hilla_ride/core/utils/driver_accepted_ride_preview.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/driver/driver_ride_reminder_host.dart';
import 'package:hilla_ride/features/driver/screens/driver_wallet_screen.dart';
import 'package:hilla_ride/features/driver/widgets/driver_android_side_menu.dart';
import 'package:hilla_ride/features/driver/widgets/driver_dashboard_controls.dart';
import 'package:hilla_ride/features/driver/widgets/driver_incoming_offer_page.dart';
import 'package:hilla_ride/features/driver/widgets/driver_v115_dashboard.dart';
import 'package:hilla_ride/features/driver/widgets/driver_ride_map_panel.dart';
import 'package:hilla_ride/features/shared/screens/announcements_screen.dart';
import 'package:hilla_ride/features/shared/screens/ride_chat_screen.dart';
import 'package:hilla_ride/features/shared/widgets/profile_avatar_circle.dart';
import 'package:hilla_ride/features/shared/widgets/ride_earnings_summary.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key, required this.driver});

  final DriverProfile driver;

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen>
    with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isUpdatingOnline = false;
  var _requestsFocus = 0;
  final _pendingRideActions = <String>{};
  final _arrivedAtPickupRideIds = <String>{};
  late final Stream<DriverProfile?> _driverStream;
  late final Stream<WalletConfig> _walletConfig;
  Stream<Ride?>? _assignedRideStream;
  StreamSubscription<Ride?>? _locationKickSubscription;
  Ride? _cachedAssignedRide;

  String _actionKey(String rideId, String action) => '$rideId:$action';

  bool _isActionPending(String rideId, String action) =>
      _pendingRideActions.contains(_actionKey(rideId, action));

  Future<void> _runRideAction({
    required String rideId,
    required String action,
    required Future<void> Function() task,
  }) async {
    final key = _actionKey(rideId, action);
    if (_pendingRideActions.contains(key)) return;
    HapticFeedback.lightImpact();
    setState(() => _pendingRideActions.add(key));
    try {
      await task();
    } finally {
      if (mounted) setState(() => _pendingRideActions.remove(key));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.listenForNativeRideAction(() {
      unawaited(_applyNativeRideAction());
    });
    final driverService = context.read<AppState>().driverService;
    _driverStream = driverService.watchDriver(widget.driver.uid);
    _walletConfig = context.read<AppState>().walletService.watchConfig();
    _assignedRideStream = context
        .read<AppState>()
        .rideService
        .watchAssignedRideForDriver(widget.driver.uid);
    if (widget.driver.isOnline) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(NotificationService.unlockAudioIfNeeded());
        unawaited(
          driverService.refreshOnlineMatchingProfile(widget.driver.uid),
        );
        unawaited(driverService.recoverPresence(widget.driver.uid));
        unawaited(_applyNativeRideAction());
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_applyNativeRideAction());
      });
    }
    _locationKickSubscription = _assignedRideStream?.listen((ride) {
      final onTrip =
          ride != null &&
          (ride.status == RideStatus.accepted ||
              ride.status == RideStatus.inProgress ||
              ride.status == RideStatus.awaitingCashPayment);
      driverService.setPublishesOutsideWorkArea(onTrip);
      if (ride == null) return;
      if (onTrip) {
        unawaited(driverService.ensureLocationUpdates(widget.driver.uid));
      }
      if (ride.status == RideStatus.completed ||
          ride.status == RideStatus.cancelled) {
        _arrivedAtPickupRideIds.remove(ride.id);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_locationKickSubscription?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final driver = widget.driver;
    unawaited(_applyNativeRideAction());
    if (!driver.isOnline && !driver.hasActiveRide) return;
    unawaited(
      context.read<AppState>().driverService.recoverPresence(driver.uid),
    );
  }

  Future<void> _applyNativeRideAction() async {
    final pending = await NotificationService.consumeNativeRideAction();
    if (pending == null || !mounted) return;
    final rideId = pending.rideId;
    final action = pending.action;
    if (action == 'accepted') {
      NotificationService.markAndroidDriverAccepted(rideId);
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    if (action == 'open') {
      NotificationService.presentDriverOffer(rideId);
      return;
    }
    final rideService = context.read<AppState>().rideService;
    try {
      if (action == 'accept') {
        await rideService.acceptRide(rideId: rideId, driverId: widget.driver.uid);
        NotificationService.markAndroidDriverAccepted(rideId);
        return;
      }
      if (action == 'reject') {
        await rideService.rejectRide(rideId: rideId, driverId: widget.driver.uid);
        return;
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_rideActionError(error))),
      );
    }
  }

  String _rideActionError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('ride_unavailable') || text.contains('ride_taken')) {
      return 'لم يعد هذا الطلب متاحاً';
    }
    if (text.contains('driver_busy')) return 'لديك رحلة نشطة بالفعل';
    if (text.contains('wallet')) return 'المحفظة لا تسمح بقبول الرحلة';
    if (text.contains('network') || text.contains('timeout')) {
      return 'تعذر الاتصال. تحقق من الشبكة وحاول مرة أخرى';
    }
    return 'تعذر تنفيذ الطلب';
  }

  Future<void> _changeWorkArea(DriverProfile driver) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final catalog = ServiceAreaCatalog.instance;
    if (!catalog.hasSynced) {
      final ready = Completer<void>();
      void onAreas() {
        if (catalog.hasSynced && !ready.isCompleted) ready.complete();
      }

      catalog.addListener(onAreas);
      onAreas();
      await ready.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
      catalog.removeListener(onAreas);
    }
    if (!mounted) return;
    if (driver.hasActiveRide) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'لا يمكن تغيير المنطقة أثناء رحلة'
                : 'The work area cannot change during a ride',
          ),
        ),
      );
      return;
    }
    var districtId = 'hashimiya';
    for (final district in catalog.activeDistrictsForProvince(null)) {
      if (district.id == 'hashimiya' || district.nameAr.contains('الهاشمية')) {
        districtId = district.id;
        break;
      }
    }
    var subs = catalog
        .activeSubsForDistrict(districtId)
        .where((sub) => sub.supportsRide)
        .toList();
    if (subs.isEmpty) {
      subs = catalog
          .activeSubsForDistrict(null)
          .where((sub) => sub.supportsRide)
          .toList();
    }
    if (subs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'لا توجد مناطق عمل مفعّلة من لوحة الإدارة'
                : 'No active work areas are available from the admin dashboard',
          ),
        ),
      );
      return;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(isAr ? 'محافظة بابل' : 'Babil Governorate'),
              subtitle: Text(isAr ? 'قضاء الهاشمية' : 'Hashimiya District'),
            ),
            ListTile(
              title: Text(isAr ? 'منطقة العمل الحالية' : 'Active work area'),
              subtitle: Text(
                catalog.localizedSubName(
                  driver.assignedSubDistrictId,
                  isAr: isAr,
                ),
              ),
            ),
            for (final sub in subs)
              ListTile(
                title: Text(isAr ? sub.nameAr : sub.nameEn),
                trailing: sub.id == driver.assignedSubDistrictId
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, sub.id),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      await context.read<AppState>().driverService.changeWorkArea(
            subDistrictId: selected,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تم حفظ منطقة العمل' : 'Work area saved',
          ),
        ),
      );
    } on StateError catch (error) {
      if (!mounted) return;
      final text = switch (error.message) {
        'area_inactive' => isAr
            ? 'هذه المنطقة غير مفعّلة من لوحة الإدارة'
            : 'This area is not active in the admin dashboard',
        'ride_in_progress' => isAr
            ? 'لا يمكن تغيير المنطقة أثناء رحلة'
            : 'The work area cannot change during a ride',
        'not_approved' => isAr
            ? 'الحساب غير مقبول لتغيير منطقة العمل'
            : 'This account cannot change the work area',
        _ => isAr ? 'تعذر حفظ منطقة العمل' : 'Could not save the work area',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تعذر حفظ منطقة العمل' : 'Could not save the work area',
          ),
        ),
      );
    }
  }

  Future<void> _toggleOnline(bool value) async {
    setState(() => _isUpdatingOnline = true);
    try {
      if (value) {
        unawaited(NotificationService.unlockAudioIfNeeded());
        unawaited(NotificationService.ensureAndroidAlertPermissions());
      }
      await context.read<AppState>().driverService.setOnlineStatus(
            driverId: widget.driver.uid,
            isOnline: value,
          );
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final isAr = l10n.localeName.startsWith('ar');
      final message = error is StateError &&
              error.message == 'location_disclosure_declined'
          ? (isAr
              ? 'يلزم الموافقة على إذن الموقع لبدء العمل.'
              : 'Location permission is required to go online.')
          : error is StateError && error.message == 'location_permission_denied'
              ? (isAr
                  ? 'يلزم إذن الموقع دائماً حتى يبقى السائق متصلاً في الخلفية.'
                  : 'Always location permission is required so the driver stays online in the background.')
          : error is StateError && error.message == 'location_disabled'
              ? (isAr
                  ? 'فعّل خدمة الموقع في الهاتف قبل الاتصال.'
                  : 'Turn on location services before going online.')
          : error is StateError && error.message == 'location_unavailable'
              ? (isAr
                  ? 'تعذر قراءة موقع GPS حديث. حاول مرة أخرى في مكان مفتوح.'
                  : 'A fresh GPS location could not be read. Try again in an open area.')
          : error is StateError && error.message == 'work_area_required'
              ? l10n.driverWorkDistrictRequired
              : error is StateError && error.message == 'wallet_blocked'
                  ? (isAr
                      ? 'رصيد المحفظة غير كافٍ — اشحن المحفظة أولاً'
                      : 'Wallet balance too low — recharge first')
                  : l10n.accountBlockedTitle;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingOnline = false);
    }
  }

  Future<void> _confirmCashCollected(Ride ride) async {
    final l10n = AppLocalizations.of(context)!;
    final rideService = context.read<AppState>().rideService;
    try {
      await rideService.confirmCashCollected(ride.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.rideCompleted)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  void _openWallet(DriverProfile driver) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DriverWalletScreen(driver: driver)),
    );
  }

  Widget _actionButton({
    required String rideId,
    required String action,
    required String label,
    required Future<void> Function() onPressed,
    IconData? icon,
  }) {
    return AppPrimaryButton(
      label: label,
      icon: icon,
      isLoading: _isActionPending(rideId, action),
      onPressed: _isActionPending(rideId, action)
          ? null
          : () =>
                _runRideAction(rideId: rideId, action: action, task: onPressed),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const fareService = FareService();

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: CustomerPalette.background,
      endDrawer: DriverAndroidSideMenu(driver: widget.driver),
      body: StreamBuilder<DriverProfile?>(
        stream: _driverStream,
        builder: (context, driverSnapshot) {
          final driver = driverSnapshot.data ?? widget.driver;

          return Column(
            children: [
              StreamBuilder(
                stream: context
                    .read<AppState>()
                    .announcementService
                    .watchDriverInbox(),
                builder: (context, inboxSnapshot) {
                  final items = inboxSnapshot.data ?? const [];
                  return StreamBuilder<Set<String>>(
                    stream: context
                        .read<AppState>()
                        .announcementService
                        .watchReadIds(),
                    builder: (context, readSnapshot) {
                      final unread = context
                          .read<AppState>()
                          .announcementService
                          .unreadCount(
                            items,
                            readSnapshot.data ?? const {},
                          );
                      return DriverDashboardHeader(
                        onMenu: () =>
                            _scaffoldKey.currentState?.openEndDrawer(),
                        onWallet: () => _openWallet(driver),
                        unreadNotifications: unread,
                        onNotifications: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AnnouncementsScreen(
                                audience: 'drivers',
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
              Expanded(
                child: ValueListenableBuilder<String?>(
                  valueListenable: NotificationService.pendingDriverOfferId,
                  builder: (context, _, _) {
                    return ValueListenableBuilder<String?>(
                      valueListenable:
                          NotificationService.androidOptimisticActiveRideId,
                      builder: (context, _, _) {
                        return ValueListenableBuilder<int>(
                          valueListenable: RideActionOutbox.instance.revision,
                          builder: (context, _, _) {
                            return StreamBuilder<Ride?>(
                          stream: _assignedRideStream,
                          builder: (context, snapshot) {
                            final streamReady = snapshot.connectionState ==
                                    ConnectionState.active ||
                                snapshot.connectionState ==
                                    ConnectionState.done;
                            final optimisticId = NotificationService
                                .androidOptimisticActiveRideId
                                .value;
                            var activeRide = resolveDriverHomeRide(
                              streamRide: snapshot.data,
                              cachedRide: _cachedAssignedRide,
                              streamReady: streamReady,
                              driverId: driver.uid,
                              overlay: RideActionOutbox.instance.overlay,
                              optimisticActive:
                                  NotificationService.isAndroidOptimisticActive(
                                snapshot.data?.id ??
                                    _cachedAssignedRide?.id ??
                                    optimisticId,
                              ),
                            );
                            NotificationService.syncAndroidOptimisticActiveRide(
                              activeRide ?? snapshot.data,
                            );
                            if (activeRide != null &&
                                NotificationService.isAndroidOptimisticActive(
                                  activeRide.id,
                                ) &&
                                (activeRide.status == RideStatus.matched ||
                                    activeRide.status ==
                                        RideStatus.searching)) {
                              activeRide = driverAcceptedRidePreview(
                                activeRide,
                                driver.uid,
                              );
                            }
                            if (activeRide != null &&
                                (activeRide.status == RideStatus.matched ||
                                    (activeRide.status == RideStatus.searching &&
                                        activeRide.offeredDriverIds
                                            .contains(driver.uid))) &&
                                !NotificationService.isAndroidOptimisticActive(
                                  activeRide.id,
                                )) {
                              return DriverIncomingOfferPage(
                                rideId: activeRide.id,
                                initialRide: activeRide,
                                driver: driver,
                                embedded: true,
                              );
                            }
                            if (activeRide != null) {
                              _cachedAssignedRide = activeRide;
                              final panelRide = activeRide;
                              final arrived = _arrivedAtPickupRideIds
                                      .contains(panelRide.id) ||
                                  RideActionOutbox.instance.has(
                                    panelRide.id,
                                    RideOfflineAction.arrived,
                                  ) ||
                                  panelRide.driverArrivedAtPickupAt != null;
                              void markArrived() {
                                setState(() {
                                  _arrivedAtPickupRideIds.add(panelRide.id);
                                });
                                unawaited(
                                  context
                                      .read<AppState>()
                                      .rideService
                                      .markArrivedAtPickup(panelRide.id),
                                );
                              }
                              final panel = _ActiveRidePanel(
                                ride: panelRide,
                                driver: driver,
                                l10n: l10n,
                                fareService: fareService,
                                isActionPending: _isActionPending,
                                runRideAction: _runRideAction,
                                actionButton: _actionButton,
                                onConfirmCash: _confirmCashCollected,
                                arrivedAtPickup: arrived,
                                onArrivedAtPickup: markArrived,
                              );
                              if (panelRide.status == RideStatus.accepted) {
                                return DriverRideReminderHost(
                                  ride: panelRide,
                                  arrivedAtPickup: arrived,
                                  onArrivedPressed: markArrived,
                                  child: panel,
                                );
                              }
                              final pendingSync = RideActionOutbox.instance.hasUnsynced(
                                panelRide.id,
                              );
                              if (!pendingSync) return panel;
                              return Column(
                                children: [
                                  const Material(
                                    color: Color(0xFFFFF7ED),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        'جاري مزامنة إنهاء الرحلة. لا تغلق الرحلة حتى تكتمل المزامنة.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(child: panel),
                                ],
                              );
                            }
                            if (streamReady) {
                              _cachedAssignedRide = null;
                            }

                            return DriverV115Dashboard(
                              driver: driver,
                              isUpdatingOnline: _isUpdatingOnline,
                              walletConfig: _walletConfig,
                              onToggleOnline: _toggleOnline,
                              onChangeWorkArea: () => _changeWorkArea(driver),
                              onMenu: () =>
                                  _scaffoldKey.currentState?.openEndDrawer(),
                              requestsFocus: _requestsFocus,
                            );
                          },
                        );
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ActiveRidePanel extends StatelessWidget {
  const _ActiveRidePanel({
    required this.ride,
    required this.driver,
    required this.l10n,
    required this.fareService,
    required this.isActionPending,
    required this.runRideAction,
    required this.actionButton,
    required this.onConfirmCash,
    required this.arrivedAtPickup,
    required this.onArrivedAtPickup,
  });

  final Ride ride;
  final DriverProfile driver;
  final AppLocalizations l10n;
  final FareService fareService;
  final bool Function(String rideId, String action) isActionPending;
  final Future<void> Function({
    required String rideId,
    required String action,
    required Future<void> Function() task,
  }) runRideAction;
  final Widget Function({
    required String rideId,
    required String action,
    required String label,
    required Future<void> Function() onPressed,
    IconData? icon,
  }) actionButton;
  final Future<void> Function(Ride ride) onConfirmCash;
  final bool arrivedAtPickup;
  final VoidCallback onArrivedAtPickup;

  @override
  Widget build(BuildContext context) {
    final rideService = context.read<AppState>().rideService;
    final isAr = l10n.localeName.startsWith('ar');
    final isMatched = ride.status == RideStatus.matched ||
        (ride.status == RideStatus.searching &&
            ride.offeredDriverIds.contains(driver.uid));

    return Column(
      children: [
        Expanded(
          child: DriverRideMapPanel(
            ride: ride,
            driver: driver,
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: AppFloatingPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isMatched) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: AppBanner(
                        message: l10n.newRideRequest,
                        icon: Icons.notifications_active_outlined,
                        tone: AppBannerTone.warning,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: AppSecondaryButton(
                            label: l10n.rejectRide,
                            destructive: true,
                            isLoading: isActionPending(ride.id, 'reject'),
                            onPressed: isActionPending(ride.id, 'reject')
                                ? null
                                : () => runRideAction(
                                      rideId: ride.id,
                                      action: 'reject',
                                      task: () async {
                                        final stats = context
                                            .read<AppState>()
                                            .driverMonthlyRideStatsService;
                                        final saveRejection =
                                            stats.recordRejection(
                                          driverId: driver.uid,
                                          rideId: ride.id,
                                        );
                                        await rideService.rejectRide(
                                          rideId: ride.id,
                                          driverId: driver.uid,
                                        );
                                        await saveRejection;
                                        NotificationService
                                            .suppressDriverRideOffer(ride.id);
                                      },
                                    ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: actionButton(
                            rideId: ride.id,
                            action: 'accept',
                            label: l10n.acceptRide,
                            icon: Icons.check_rounded,
                            onPressed: () async {
                              try {
                                await rideService.acceptRide(
                                  rideId: ride.id,
                                  driverId: driver.uid,
                                  expectedFareIqd: ride.fareAmountIqd,
                                );
                                NotificationService.markAndroidDriverAccepted(
                                  ride.id,
                                );
                              } catch (error) {
                                if (!context.mounted) return;
                                final isAr =
                                    l10n.localeName.startsWith('ar');
                                final message = error is StateError &&
                                        error.message == 'wallet_blocked'
                                    ? (isAr
                                        ? 'رصيد المحفظة غير كافٍ — اشحن المحفظة أولاً'
                                        : 'Wallet balance too low — recharge first')
                                    : '$error';
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  StreamBuilder<AppUser?>(
                    stream: context
                        .read<AppState>()
                        .authService
                        .watchUser(ride.customerId),
                    builder: (context, customerSnapshot) {
                      final customer = customerSnapshot.data;
                      return Row(
                        children: [
                          ProfileAvatarCircle.customer(
                            userId: ride.customerId,
                            name: customer?.name ?? '',
                            profilePhotoUrl: customer?.profilePhotoUrl ?? '',
                            radius: 28,
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.newRideRequest,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: AppBrandAssets.brandNavy,
                                      ),
                                ),
                                if (customer?.name.isNotEmpty == true)
                                  Text(
                                    customer!.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: AppBrandAssets.brandMuted,
                                        ),
                                  ),
                                if (ride.isLoyaltyFreeRide)
                                  Text(
                                    l10n.localeName.startsWith('ar')
                                        ? 'مشوار مجاني للزبون وتتحمله Hello Tuk-Tuk. تعويضك ${fareService.formatIqd(ride.platformCompensationIqd, locale: l10n.localeName)}'
                                        : 'Free for the customer. Covered by Hello Tuk-Tuk. Your compensation is ${fareService.formatIqd(ride.platformCompensationIqd, locale: l10n.localeName)}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: AppBrandAssets.brandGold
                                  .withValues(alpha: 0.15),
                              borderRadius:
                                  BorderRadius.circular(AppRadii.pill),
                            ),
                            child: Text(
                              fareService.formatIqd(
                                ride.isLoyaltyFreeRide
                                    ? ride.platformCompensationIqd
                                    : ride.fareAmountIqd,
                                locale: l10n.localeName,
                              ),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppBrandAssets.brandGoldDark,
                                  ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _TripLocationTile(
                    icon: Icons.trip_origin,
                    iconColor: AppBrandAssets.brandSuccess,
                    title: l10n.pickup,
                    label: driverPlaceLabel(
                      label: ride.localizedPickup(isAr: isAr),
                      latitude: ride.pickupLat,
                      longitude: ride.pickupLng,
                      isAr: isAr,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _TripLocationTile(
                    icon: Icons.flag_rounded,
                    iconColor: AppBrandAssets.brandDanger,
                    title: l10n.destination,
                    label: driverPlaceLabel(
                      label: ride.localizedDestination(isAr: isAr),
                      latitude: ride.destinationLat,
                      longitude: ride.destinationLng,
                      isAr: isAr,
                    ),
                  ),
                  if (ride.status == RideStatus.completed) ...[
                    const SizedBox(height: AppSpacing.md),
                    RideEarningsSummary(
                      ride: ride,
                      showDriverNet: true,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (ride.status == RideStatus.accepted) ...[
                    if (AndroidWazeNavigation.isSupported) ...[
                      AppPrimaryButton(
                        label: l10n.navigateToCustomer,
                        icon: Icons.navigation_outlined,
                        onPressed: () => _openAndroidNavigation(
                          context,
                          latitude: ride.pickupLat,
                          longitude: ride.pickupLng,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    if (!arrivedAtPickup)
                      AppPrimaryButton(
                        label: l10n.localeName.startsWith('ar')
                            ? 'وصلت إلى نقطة الانطلاق'
                            : 'Arrived at pickup',
                        icon: Icons.place_outlined,
                        onPressed: onArrivedAtPickup,
                      )
                    else
                      actionButton(
                        rideId: ride.id,
                        action: 'start',
                        label: l10n.startRide,
                        icon: Icons.play_arrow_rounded,
                        onPressed: () async {
                          rideService.startRide(ride.id);
                        },
                      ),
                  ],
                  if (ride.status == RideStatus.inProgress) ...[
                    if (AndroidWazeNavigation.isSupported) ...[
                      AppPrimaryButton(
                        label: l10n.navigateToDestination,
                        icon: Icons.navigation_outlined,
                        onPressed: () => _openAndroidNavigation(
                          context,
                          latitude: ride.destinationLat,
                          longitude: ride.destinationLng,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    actionButton(
                      rideId: ride.id,
                      action: 'end',
                      label: l10n.localeName.startsWith('ar')
                          ? 'إكمال الرحلة'
                          : 'Complete trip',
                      icon: Icons.flag_circle_outlined,
                      onPressed: () async {
                        rideService.endRideAwaitingCash(ride.id);
                      },
                    ),
                  ],
                  if (ride.status == RideStatus.awaitingCashPayment &&
                      !ride.cashCollectedByDriver)
                    actionButton(
                      rideId: ride.id,
                      action: 'cash',
                      label: ride.isLoyaltyFreeRide ||
                              (ride.campaignDiscountIqd > 0 &&
                                  ride.fareAmountIqd == 0)
                          ? (l10n.localeName.startsWith('ar')
                              ? 'لا تجمع نقداً من الزبون'
                              : 'Do not collect cash from the customer')
                          : l10n.cashCollected,
                      icon: Icons.payments_outlined,
                      onPressed: () => onConfirmCash(ride),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  AppSecondaryButton(
                    label: l10n.openChat,
                    icon: Icons.chat_bubble_outline,
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RideChatScreen(
                            rideId: ride.id,
                            currentUserId: driver.uid,
                            currentUserRole: UserRole.driver,
                            currentUserName: driver.name,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openAndroidNavigation(
    BuildContext context, {
    required double latitude,
    required double longitude,
  }) async {
    final opened = await AndroidWazeNavigation.start(
      latitude: latitude,
      longitude: longitude,
    );
    if (opened || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.navigationAppUnavailable)),
    );
  }
}

class _TripLocationTile extends StatelessWidget {
  const _TripLocationTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.label,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppRadii.sm),
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppBrandAssets.brandMuted,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppBrandAssets.brandNavy,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
