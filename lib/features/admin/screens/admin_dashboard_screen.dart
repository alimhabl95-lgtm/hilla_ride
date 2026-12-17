import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/config/firebase_config.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
import 'package:hilla_ride/features/admin/referral/admin_referral_programme_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_broadcast_actions.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_console_pages.dart';
import 'package:hilla_ride/features/admin/widgets/admin_customers_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_global_search.dart';
import 'package:hilla_ride/features/admin/widgets/admin_home_dashboard.dart';
import 'package:hilla_ride/features/admin/widgets/admin_live_map_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_main_side_nav.dart';
import 'package:hilla_ride/features/admin/widgets/admin_notifications_center_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_people_workspace.dart';
import 'package:hilla_ride/features/admin/widgets/admin_fare_escalation_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_campaigns_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_pricing_management_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_profile_button.dart';
import 'package:hilla_ride/features/admin/widgets/admin_reports_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_financial_requests_page.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_cancellations_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_cost_monitoring_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_failed_bookings_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_help_center_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_ride_feedback_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_commercial_ads_screen.dart';
import 'package:hilla_ride/features/admin/screens/admin_places_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_app_updates_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_private_testing_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_service_area_tree.dart';
import 'package:hilla_ride/features/admin/widgets/admin_simple_finance_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_driver_wallets_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_platform_revenue_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_announcements_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_competitions_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_leaderboard_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_more_menu.dart';
import 'package:hilla_ride/features/admin/widgets/admin_simple_rewards_page.dart';
import 'package:hilla_ride/features/admin/widgets/admin_rides_workspace.dart';
import 'package:hilla_ride/features/admin/widgets/admin_support_workspace.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.adminUser});

  final AppUser adminUser;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late AdminMainNav _nav;
  var _loginAuditLogged = false;
  var _sidebarCollapsed = false;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    final items = AdminMainNavX.forUser(widget.adminUser);
    _nav = items.isNotEmpty ? items.first : AdminMainNav.overview;
    _logAdminLoginOnce();
  }

  Future<void> _logAdminLoginOnce() async {
    if (_loginAuditLogged) return;
    _loginAuditLogged = true;
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('logAdminLogin')
          .call();
    } catch (_) {}
  }

  void _go(AdminMainNav dest, {int tabIndex = 0}) {
    setState(() => _nav = dest);
    if (!(_scaffoldKey.currentState?.isDrawerOpen ?? false)) return;
    _scaffoldKey.currentState?.closeDrawer();
  }

  Widget _body() {
    final user = widget.adminUser;
    switch (_nav) {
      case AdminMainNav.overview:
        return AdminHomeDashboard(adminUser: user, onNavigate: _go);
      case AdminMainNav.customers:
        return const AdminCustomersPanel();
      case AdminMainNav.drivers:
        return AdminPeopleWorkspace(adminUser: user, driversOnly: true);
      case AdminMainNav.driverCancellations:
        return const AdminDriverCancellationsScreen();
      case AdminMainNav.liveMap:
        return const AdminLiveMapPanel();
      case AdminMainNav.trips:
        return AdminRidesWorkspace(adminUser: user, tripsOnly: true);
      case AdminMainNav.failedBookings:
        return const AdminFailedBookingsScreen();
      case AdminMainNav.rideFeedback:
        return const AdminRideFeedbackScreen();
      case AdminMainNav.rewards:
        return const AdminSimpleRewardsPage();
      case AdminMainNav.referralRewards:
        return _nav.visibleFor(user)
            ? const AdminReferralProgrammeScreen()
            : const SizedBox.shrink();
      case AdminMainNav.finance:
        return const AdminSimpleFinancePage();
      case AdminMainNav.driverWallets:
        return const AdminDriverWalletsPage();
      case AdminMainNav.platformRevenue:
        return const AdminPlatformRevenuePage();
      case AdminMainNav.financialRequests:
        return const AdminFinancialRequestsPage();
      case AdminMainNav.campaigns:
        return const AdminCampaignsPage();
      case AdminMainNav.pricing:
        return const AdminPricingManagementPage();
      case AdminMainNav.fareEscalation:
        return const AdminFareEscalationPanel();
      case AdminMainNav.serviceAreas:
        return const AdminServiceAreaTree();
      case AdminMainNav.places:
        return const AdminPlacesScreen();
      case AdminMainNav.notifications:
        return const AdminNotificationsCenterPanel();
      case AdminMainNav.announcements:
        return const AdminAnnouncementsPage();
      case AdminMainNav.commercialAds:
        return const AdminCommercialAdsScreen();
      case AdminMainNav.competitions:
        return const AdminCompetitionsPage();
      case AdminMainNav.monthlyLeaderboard:
        return const AdminLeaderboardPanel();
      case AdminMainNav.reports:
        return const AdminReportsPanel();
      case AdminMainNav.costs:
        return const AdminCostMonitoringScreen();
      case AdminMainNav.support:
        return AdminSupportWorkspace(adminUser: user);
      case AdminMainNav.helpCenter:
        return const AdminHelpCenterScreen();
      case AdminMainNav.appUpdates:
        return const AdminAppUpdatesPage();
      case AdminMainNav.privateTesting:
        return const AdminPrivateTestingPage();
      case AdminMainNav.settings:
        return AdminSettingsWorkspace(adminUser: user);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 900;
    final navItems = AdminMainNavX.forUser(widget.adminUser);

    if (navItems.isEmpty) {
      return Scaffold(
        body: Center(child: Text(l10n.assistantNoPermissions)),
      );
    }

    if (!navItems.contains(_nav)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _nav = navItems.first);
      });
    }

    final sideNav = AdminMainSideNav(
      items: navItems,
      selected: _nav,
      collapsed: isWide && _sidebarCollapsed,
      onToggleCollapse: isWide
          ? () => setState(() => _sidebarCollapsed = !_sidebarCollapsed)
          : null,
      onSelected: (n) => setState(() => _nav = n),
    );

    final adminTheme = Theme.of(context).copyWith(
      visualDensity: VisualDensity.compact,
      scaffoldBackgroundColor: AdminChrome.contentBg,
      dataTableTheme: const DataTableThemeData(
        dataRowMinHeight: 36,
        dataRowMaxHeight: 44,
        headingRowHeight: 36,
        horizontalMargin: 12,
        columnSpacing: 16,
      ),
      colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: AdminChrome.teal,
            secondary: AdminChrome.sidebarAccent,
          ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        labelStyle: const TextStyle(fontSize: 13, color: AdminChrome.label),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AdminChrome.inputBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AdminChrome.inputBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AdminChrome.teal, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AdminChrome.teal,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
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
                width: 300,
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
                      color: AdminChrome.teal,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            if (!isWide)
                              IconButton(
                                onPressed: () =>
                                    _scaffoldKey.currentState?.openDrawer(),
                                icon: const Icon(Icons.menu, color: Colors.white),
                              ),
                            Expanded(
                              child: Text(
                                FirebaseConfig.useStaging
                                    ? (isAr
                                        ? 'لوحة الإدارة التجريبية · بناء 209 · ليست بيانات الإنتاج'
                                        : 'Isolated staging admin · Build 209 · not production data')
                                    : _nav.title(isAr),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: isWide ? 260 : 44,
                              child: isWide
                                  ? const AdminGlobalSearchField()
                                  : const AdminGlobalSearchField(compact: true),
                            ),
                            AdminBroadcastActions(adminUser: widget.adminUser),
                            if (AdminMainNav.settings.visibleFor(widget.adminUser))
                              IconButton(
                                tooltip: isAr ? 'إدارة النظام' : 'System management',
                                icon: const Icon(
                                  Icons.settings_suggest_outlined,
                                  color: Colors.white,
                                ),
                                onPressed: () {
                                  if (AdminMainNav.settings.visibleFor(
                                    widget.adminUser,
                                  )) {
                                    setState(
                                      () => _nav = AdminMainNav.settings,
                                    );
                                  } else {
                                    showAdminMoreMenu(context, widget.adminUser);
                                  }
                                },
                              ),
                            IconButton(
                              tooltip: isAr ? 'المزيد' : 'More',
                              icon: const Icon(
                                Icons.more_horiz,
                                color: Colors.white,
                              ),
                              onPressed: () =>
                                  showAdminMoreMenu(context, widget.adminUser),
                            ),
                            const AdminProfileButton(),
                          ],
                        ),
                      ),
                    ),
                    Expanded(child: _body()),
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
