import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_assistants_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customers_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_bonuses_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_earnings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_leaderboard_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_pricing_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_control_center_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_promotions_hub_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_quick_offer_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_ratings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_support_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_complaints_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_notifications_hub_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_performance_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_reports_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_audit_log_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_app_settings_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_wallet_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_business_partners_panel.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/features/admin/widgets/admin_broadcast_actions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_fake_driver_controls.dart';
import 'package:hilla_ride/features/admin/widgets/admin_profile_button.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_card.dart';
import 'package:hilla_ride/features/admin/widgets/admin_global_search.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/features/admin/widgets/admin_live_map_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_overview_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_service_areas_panel.dart';
import 'package:hilla_ride/features/admin/admin_hub_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_hub_shell.dart';
import 'package:hilla_ride/features/admin/widgets/admin_hub_side_nav.dart';
import 'package:hilla_ride/features/admin/screens/admin_ride_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ride_promo_summary.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.adminUser});

  final AppUser adminUser;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  AdminHubId _hub = AdminHubId.controlCenter;
  var _subIndex = 0;
  var _loginAuditLogged = false;
  var _sidebarCollapsed = false;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _logAdminLoginOnce();
  }

  Future<void> _logAdminLoginOnce() async {
    if (_loginAuditLogged) return;
    _loginAuditLogged = true;
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('logAdminLogin');
      await callable.call();
    } catch (_) {
      // Best-effort audit; dashboard still loads if CF unavailable.
    }
  }

  List<AdminHubSection> _hubSections(AppLocalizations l10n) {
    final isAr = l10n.localeName.startsWith('ar');
    final all = <AdminHubSection>[
      AdminHubSection(
        id: AdminHubId.controlCenter,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.overview,
            pageId: 'quick',
            label: isAr ? 'نظرة سريعة' : 'Quick view',
            build: (user, onNavigate) => AdminControlCenterPanel(
              adminUser: user,
              onNavigate: onNavigate,
            ),
          ),
          AdminHubPage(
            permission: AdminPermissions.overview,
            pageId: 'full',
            label: isAr ? 'تفاصيل وإحصائيات' : 'Full dashboard',
            build: (_, __) => const AdminOverviewPanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.operations,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.liveMap,
            label: l10n.liveMapTab,
            build: (_, __) => const AdminLiveMapPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.activeRides,
            label: l10n.activeRidesTab,
            build: (_, __) => const _ActiveRidesPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.rideHistory,
            label: l10n.rideHistoryTab,
            build: (_, __) => const _RideHistoryPanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.people,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.pendingDrivers,
            label: l10n.pendingDriversTab,
            build: (_, __) => const _PendingDriversPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.allDrivers,
            label: l10n.allDriversTab,
            build: (user, __) => _AllDriversPanel(adminUser: user),
          ),
          AdminHubPage(
            permission: AdminPermissions.customers,
            label: l10n.customersTab,
            build: (_, __) => const AdminCustomersPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.driverReviews,
            label: l10n.driverReviewsTab,
            build: (_, __) => const AdminDriverRatingsPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.driverPerformance,
            label: isAr ? 'أداء السائقين' : 'Driver performance',
            build: (_, __) => const AdminDriverPerformancePanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.finance,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.rewards,
            pageId: 'quick_offer',
            label: isAr ? 'إنشاء عرض سريع' : 'Quick offer',
            canOpen: AdminPromotionsHubPanel.canOpen,
            build: (user, nav) => AdminQuickOfferPanel(adminUser: user, onNavigate: nav),
          ),
          AdminHubPage(
            permission: AdminPermissions.earnings,
            pageId: 'earnings',
            label: l10n.earningsTab,
            build: (_, __) => const AdminEarningsPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.wallet,
            label: isAr ? 'المحفظة' : 'Wallet',
            build: (_, __) => const AdminWalletPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.earnings,
            pageId: 'bonuses',
            label: l10n.driverBonusesTab,
            build: (_, __) => const AdminBonusesPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.rewards,
            pageId: 'promotions',
            label: isAr ? 'المكافآت والعروض' : 'Rewards & promotions',
            canOpen: AdminPromotionsHubPanel.canOpen,
            build: (user, __) => AdminPromotionsHubPanel(adminUser: user),
          ),
          AdminHubPage(
            permission: AdminPermissions.monthlyLeaderboard,
            label: l10n.monthlyLeaderboardTab,
            build: (_, __) => const AdminLeaderboardPanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.business,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.businessPartners,
            label: isAr ? 'شركاء الأعمال' : 'Business partners',
            build: (_, __) => const AdminBusinessPartnersPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.serviceAreas,
            label: isAr ? 'مناطق الخدمة' : 'Service areas',
            build: (_, __) => const AdminServiceAreasPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.pricing,
            label: l10n.pricingTab,
            build: (_, __) => const AdminPricingPanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.inbox,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.notifications,
            label: isAr ? 'الإشعارات والإعلانات' : 'Notifications & ads',
            build: (_, __) => const AdminNotificationsHubPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.supportInbox,
            label: l10n.supportInboxTab,
            build: (_, __) => const AdminSupportPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.complaints,
            label: isAr ? 'الشكاوى' : 'Complaints',
            build: (_, __) => const AdminComplaintsPanel(),
          ),
        ],
      ),
      AdminHubSection(
        id: AdminHubId.system,
        pages: [
          AdminHubPage(
            permission: AdminPermissions.reports,
            label: isAr ? 'التقارير' : 'Reports',
            build: (_, __) => const AdminReportsPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.auditLog,
            label: isAr ? 'سجل التدقيق' : 'Audit log',
            build: (_, __) => const AdminAuditLogPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.appSettings,
            label: isAr ? 'إعدادات التطبيق' : 'App settings',
            build: (_, __) => const AdminAppSettingsPanel(),
          ),
          AdminHubPage(
            permission: AdminPermissions.manageAssistants,
            label: l10n.assistantsTab,
            build: (_, __) => const AdminAssistantsPanel(),
          ),
        ],
      ),
    ];

    return all
        .map(
          (section) => AdminHubSection(
            id: section.id,
            pages: section.pages.where((p) => p.visibleFor(widget.adminUser)).toList(),
          ),
        )
        .where((section) => section.pages.isNotEmpty)
        .toList();
  }

  List<AdminHubSection> _visibleHubs(AppLocalizations l10n) => _hubSections(l10n);

  void _navigateHub(
    AdminHubId hub, {
    String? permission,
    String? pageId,
    required bool isWide,
  }) {
    final sections = _visibleHubs(AppLocalizations.of(context)!);
    final section = sections.cast<AdminHubSection?>().firstWhere(
          (s) => s!.id == hub,
          orElse: () => null,
        );
    if (section == null) return;
    var index = 0;
    if (pageId != null) {
      final i = section.pages.indexWhere((p) => p.id == pageId);
      if (i >= 0) index = i;
    } else if (permission != null) {
      final i = section.pages.indexWhere((p) => p.permission == permission);
      if (i >= 0) index = i;
    }
    setState(() {
      _hub = hub;
      _subIndex = index;
    });
    if (!isWide) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 900;
    final isTablet = width >= 700 && width < 900;
    final hubs = _visibleHubs(l10n);

    if (hubs.isEmpty) {
      return Scaffold(
        body: Center(child: Text(l10n.assistantNoPermissions)),
      );
    }

    final currentSection = hubs.cast<AdminHubSection?>().firstWhere(
          (s) => s!.id == _hub,
          orElse: () => hubs.first,
        )!;
    if (currentSection.id != _hub) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _hub = currentSection.id;
            _subIndex = 0;
          });
        }
      });
    }

    final pages = currentSection.pages;
    final safeSub = _subIndex.clamp(0, pages.length - 1);
    if (safeSub != _subIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _subIndex = safeSub);
      });
    }

    final page = pages[safeSub];
    final hubTitle = currentSection.id.title(isAr);
    final pageContent = page.build(widget.adminUser, (hub, {permission, pageId}) {
      _navigateHub(hub, permission: permission, pageId: pageId, isWide: isWide);
    });

    final dateLabel =
        DateFormat.yMMMMEEEEd(l10n.localeName).format(DateTime.now());

    final sideNav = AdminHubSideNav(
      sections: hubs,
      selectedHub: currentSection.id,
      collapsed: isWide && _sidebarCollapsed,
      onToggleCollapse: isWide
          ? () => setState(() => _sidebarCollapsed = !_sidebarCollapsed)
          : null,
      onSelected: (hub) {
        setState(() {
          _hub = hub;
          _subIndex = 0;
        });
        if (!isWide) {
          _scaffoldKey.currentState?.closeDrawer();
        }
      },
      width: isTablet ? 220 : 248,
    );

    final baseTheme = Theme.of(context);
    final adminTheme = baseTheme.copyWith(
      scaffoldBackgroundColor: AdminChrome.contentBg,
      cardTheme: baseTheme.cardTheme.copyWith(
        color: Colors.white,
        elevation: 0,
        margin: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AdminChrome.cardBorder),
        ),
      ),
      colorScheme: baseTheme.colorScheme.copyWith(
        primary: AppBrandAssets.brandTeal,
        secondary: AppBrandAssets.brandTealDark,
      ),
    );

    return Theme(
      data: adminTheme,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: AdminChrome.contentBg,
        drawer: isWide
            ? null
            : Drawer(
                backgroundColor: AdminChrome.sidebarBg,
                width: 280,
                child: SafeArea(child: sideNav),
              ),
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide) sideNav,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      color: Colors.white,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            bottom: BorderSide(color: AdminChrome.cardBorder),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (!isWide)
                              TextButton(
                                onPressed: () =>
                                    _scaffoldKey.currentState?.openDrawer(),
                                child: Text(isAr ? 'القائمة' : 'Menu'),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    hubTitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF111827),
                                        ),
                                  ),
                                  Text(
                                    '${page.label} · $dateLabel',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: AdminChrome.sidebarMuted,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            if (isWide || isTablet)
                              const SizedBox(
                                width: 280,
                                child: AdminGlobalSearchField(),
                              )
                            else
                              const AdminGlobalSearchField(compact: true),
                            const SizedBox(width: 8),
                            AdminBroadcastActions(adminUser: widget.adminUser),
                            const AdminProfileButton(),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: AdminHubShell(
                        hubTitle: hubTitle,
                        pages: pages,
                        selectedIndex: safeSub,
                        onSelected: (i) => setState(() => _subIndex = i),
                        child: pageContent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
class _PendingDriversPanel extends StatefulWidget {
  const _PendingDriversPanel();

  @override
  State<_PendingDriversPanel> createState() => _PendingDriversPanelState();
}

class _PendingDriversPanelState extends State<_PendingDriversPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  bool _matchesDriverFilter(DriverProfile driver) {
    final catalog = ServiceAreaCatalog.instance;
    if (!_filters.matchesGeo(
      provinceId: catalog.provinceIdForDistrict(driver.assignedDistrictId),
      districtId: driver.assignedDistrictId,
      subDistrictId: driver.assignedSubDistrictId,
    )) {
      return false;
    }
    return _filters.matchesDate(driver.createdAt);
  }

  Widget _bonusBanner(BuildContext context, bool isAr, int bonusIqd) {
    if (bonusIqd <= 0) return const SizedBox.shrink();
    final fare = FareService();
    final amount = fare.formatIqd(
      bonusIqd,
      locale: isAr ? 'ar' : 'en',
    );
    return Material(
      color: const Color(0xFFECFDF5),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.account_balance_wallet_outlined,
                color: Color(0xFF059669)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isAr
                    ? 'الموافقة تضيف $amount تلقائياً لمحفظة السائق'
                    : 'Approving credits $amount to the driver wallet automatically',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF065F46),
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final adminService = context.read<AppState>().adminService;
    final walletService = context.read<AppState>().walletService;

    return StreamBuilder<WalletConfig>(
      stream: walletService.watchConfig(),
      builder: (context, walletSnap) {
        final bonusIqd = walletSnap.data?.registrationBonusIqd ?? 0;
        return StreamBuilder<List<DriverProfile>>(
          stream: adminService.watchAllDrivers(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        l10n.pendingDriversLoadError,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              );
            }

            final drivers = (snapshot.data ?? const [])
                .where((driver) =>
                    driver.approvalStatus == DriverApprovalStatus.pending)
                .where(_matchesDriverFilter)
                .toList()
              ..sort(
                (a, b) =>
                    (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                        .compareTo(
                            a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
              );

            if (drivers.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _bonusBanner(context, isAr, bonusIqd),
                        if (bonusIqd > 0) const SizedBox(height: 12),
                        AdminFilterBar(
                          value: _filters,
                          onChanged: (v) => setState(() => _filters = v),
                          fields: const [
                            AdminFilterField.province,
                            AdminFilterField.district,
                            AdminFilterField.subDistrict,
                            AdminFilterField.dateRange,
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(l10n.noPendingDrivers,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            Text(
                              l10n.checkAllDriversTab,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(24),
              itemCount: drivers.length + 1,
              separatorBuilder: (_, index) {
                if (index == 0) return const SizedBox(height: 12);
                return const SizedBox(height: 12);
              },
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _bonusBanner(context, isAr, bonusIqd),
                      if (bonusIqd > 0) const SizedBox(height: 12),
                      AdminFilterBar(
                        value: _filters,
                        onChanged: (v) => setState(() => _filters = v),
                        fields: const [
                          AdminFilterField.province,
                          AdminFilterField.district,
                          AdminFilterField.subDistrict,
                          AdminFilterField.dateRange,
                        ],
                      ),
                    ],
                  );
                }
                return AdminDriverCard(driver: drivers[index - 1]);
              },
            );
          },
        );
      },
    );
  }
}

class _ActiveRidesPanel extends StatefulWidget {
  const _ActiveRidesPanel();

  @override
  State<_ActiveRidesPanel> createState() => _ActiveRidesPanelState();
}

class _ActiveRidesPanelState extends State<_ActiveRidesPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    final catalog = ServiceAreaCatalog.instance;

    return StreamBuilder<List<Ride>>(
      stream: adminService.watchActiveRides(),
      builder: (context, snapshot) {
        final rides = snapshot.data ?? const [];
        final filtered = rides.where((ride) {
          if (!_filters.matchesGeo(
            provinceId: catalog.provinceIdForDistrict(ride.districtId),
            districtId: ride.districtId,
            subDistrictId: ride.subDistrictId,
          )) {
            return false;
          }
          if (_filters.rideStatus != null &&
              ride.status.value != _filters.rideStatus) {
            return false;
          }
          return _filters.matchesDate(ride.createdAt);
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFilterBar(
              value: _filters,
              onChanged: (v) => setState(() => _filters = v),
              fields: const [
                AdminFilterField.province,
                AdminFilterField.district,
                AdminFilterField.subDistrict,
                AdminFilterField.rideStatus,
                AdminFilterField.dateRange,
              ],
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(l10n.noActiveRides))
                  : ListView.separated(
                      padding: const EdgeInsets.all(24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => _RideCard(
                        ride: filtered[index],
                        localeName: l10n.localeName,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _AllDriversPanel extends StatefulWidget {
  const _AllDriversPanel({required this.adminUser});

  final AppUser adminUser;

  @override
  State<_AllDriversPanel> createState() => _AllDriversPanelState();
}

class _AllDriversPanelState extends State<_AllDriversPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  bool _matchesDriverFilter(DriverProfile driver) {
    final catalog = ServiceAreaCatalog.instance;
    if (!_filters.matchesGeo(
      provinceId: catalog.provinceIdForDistrict(driver.assignedDistrictId),
      districtId: driver.assignedDistrictId,
      subDistrictId: driver.assignedSubDistrictId,
    )) {
      return false;
    }
    if (_filters.driverStatus != null) {
      final status = _filters.driverStatus!;
      switch (status) {
        case 'online':
          if (!driver.isOnline) return false;
        case 'offline':
          if (driver.isOnline) return false;
        case 'approved':
          if (!driver.isApproved) return false;
        case 'pending':
          if (driver.approvalStatus != DriverApprovalStatus.pending) {
            return false;
          }
        case 'blocked':
          if (!driver.isBlocked) return false;
        case 'busy':
          if (!driver.hasActiveRide) return false;
      }
    }
    return _filters.matchesDate(driver.createdAt);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    final isManager = widget.adminUser.isOwnerManager;

    return StreamBuilder<List<DriverProfile>>(
      stream: adminService.watchAllDrivers(),
      builder: (context, snapshot) {
        final drivers = List<DriverProfile>.from(snapshot.data ?? const [])
          ..retainWhere(_matchesDriverFilter)
          ..sort(
            (a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
          );

        return ListView.separated(
          padding: const EdgeInsets.all(24),
          itemCount: drivers.isEmpty ? 2 : drivers.length + 2,
          separatorBuilder: (_, index) {
            if (index <= 1) return const SizedBox(height: 12);
            return const SizedBox(height: 12);
          },
          itemBuilder: (context, index) {
            if (index == 0) {
              return AdminFilterBar(
                value: _filters,
                onChanged: (v) => setState(() => _filters = v),
                fields: const [
                  AdminFilterField.province,
                  AdminFilterField.district,
                  AdminFilterField.subDistrict,
                  AdminFilterField.driverStatus,
                  AdminFilterField.dateRange,
                ],
              );
            }
            if (index == 1) {
              return AdminFakeDriverBar(isManager: isManager);
            }
            if (drivers.isEmpty) {
              return Center(child: Text(l10n.noDriversYet));
            }
            final driver = drivers[index - 2];
            return AdminDriverCard(
              driver: driver,
              isManager: isManager,
            );
          },
        );
      },
    );
  }
}

class _RideHistoryPanel extends StatefulWidget {
  const _RideHistoryPanel();

  @override
  State<_RideHistoryPanel> createState() => _RideHistoryPanelState();
}

class _RideHistoryPanelState extends State<_RideHistoryPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final adminService = context.read<AppState>().adminService;
    const fareService = FareService();
    final catalog = ServiceAreaCatalog.instance;
    final isAr = l10n.localeName.startsWith('ar');

    return StreamBuilder<List<Ride>>(
      stream: adminService.watchRecentRides(),
      builder: (context, snapshot) {
        final rides = snapshot.data ?? const [];
        final filtered = rides.where((ride) {
          if (!_filters.matchesGeo(
            provinceId: catalog.provinceIdForDistrict(ride.districtId),
            districtId: ride.districtId,
            subDistrictId: ride.subDistrictId,
          )) {
            return false;
          }
          if (_filters.rideStatus != null &&
              ride.status.value != _filters.rideStatus) {
            return false;
          }
          final q = _filters.query.trim().toLowerCase();
          if (q.isNotEmpty) {
            final haystack =
                '${ride.rideNumber} ${ride.id} ${ride.pickupLabel} ${ride.destinationLabel}'
                    .toLowerCase();
            if (!haystack.contains(q)) return false;
          }
          final when = ride.completedAt ?? ride.createdAt;
          return _filters.matchesDate(when);
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFilterBar(
              value: _filters,
              onChanged: (v) => setState(() => _filters = v),
              hintText: l10n.searchRideByNumber,
              fields: const [
                AdminFilterField.province,
                AdminFilterField.district,
                AdminFilterField.subDistrict,
                AdminFilterField.rideStatus,
                AdminFilterField.dateRange,
                AdminFilterField.search,
              ],
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(l10n.noRideHistory))
                  : ListView.separated(
                      padding: const EdgeInsets.all(24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final ride = filtered[index];
                        final when = ride.completedAt ?? ride.createdAt;
                        final dateLabel = when == null
                            ? '—'
                            : DateFormat.yMMMd(l10n.localeName)
                                .add_jm()
                                .format(when);
                        final cityLabel = ride.districtId.isEmpty
                            ? ''
                            : catalog.localizedDistrictName(
                                ride.districtId,
                                isAr: isAr,
                              );
                        final subLabel = ride.subDistrictId.isEmpty
                            ? ''
                            : catalog.localizedSubName(
                                ride.subDistrictId,
                                isAr: isAr,
                              );

                        return ListTile(
                          title: Text(
                            ride.rideNumber.isNotEmpty
                                ? '${l10n.rideNumberLabel(ride.rideNumber)} • ${ride.pickupLabel} → ${ride.destinationLabel}'
                                : '${ride.pickupLabel} → ${ride.destinationLabel}',
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${l10n.tripDateTime}: $dateLabel'),
                              Text(
                                [
                                  if (cityLabel.isNotEmpty) cityLabel,
                                  if (subLabel.isNotEmpty) subLabel,
                                  ride.status.name,
                                  fareService.formatIqd(
                                    ride.fareAmountIqd,
                                    locale: l10n.localeName,
                                  ),
                                ].join(' • '),
                              ),
                              AdminRidePromoSummary(ride: ride, compact: true),
                            ],
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AdminRideDetailScreen(ride: ride),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({
    required this.ride,
    this.localeName = 'en',
  });

  final Ride ride;
  final String localeName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const fareService = FareService();
    final catalog = ServiceAreaCatalog.instance;
    final isAr = localeName.startsWith('ar');
    final cityLabel = ride.districtId.isEmpty
        ? ''
        : catalog.localizedDistrictName(ride.districtId, isAr: isAr);
    final subLabel = ride.subDistrictId.isEmpty
        ? ''
        : catalog.localizedSubName(ride.subDistrictId, isAr: isAr);

    return Card(
      child: ListTile(
        title: Text(
          ride.rideNumber.isNotEmpty
              ? '${l10n.rideNumberLabel(ride.rideNumber)} • ${ride.pickupLabel} → ${ride.destinationLabel}'
              : '${ride.pickupLabel} → ${ride.destinationLabel}',
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ride.createdAt != null)
              Text(
                '${l10n.tripDateTime}: ${DateFormat.yMMMd(l10n.localeName).add_jm().format(ride.createdAt!)}',
              ),
            if (cityLabel.isNotEmpty || subLabel.isNotEmpty)
              Text(
                [
                  if (cityLabel.isNotEmpty) cityLabel,
                  if (subLabel.isNotEmpty) subLabel,
                ].join(' • '),
              ),
            Text(
              '${ride.status.name} • ${fareService.formatIqd(ride.fareAmountIqd, locale: l10n.localeName)}',
            ),
            AdminRidePromoSummary(ride: ride, compact: true),
          ],
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AdminRideDetailScreen(ride: ride),
          ),
        ),
      ),
    );
  }
}
