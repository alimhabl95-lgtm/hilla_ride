import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';

/// One sidebar destination per admin job. Tabs stay inside the page.
enum AdminMainNav {
  overview,
  customers,
  drivers,
  liveMap,
  trips,
  failedBookings,
  rideFeedback,
  rewards,
  referralRewards,
  finance,
  driverWallets,
  platformRevenue,
  financialRequests,
  pricing,
  fareEscalation,
  serviceAreas,
  places,
  notifications,
  announcements,
  commercialAds,
  competitions,
  campaigns,
  businessPartners,
  monthlyLeaderboard,
  rideRewardApprovals,
  fraudMonitor,
  reports,
  costs,
  support,
  helpCenter,
  appUpdates,
  settings,
}

extension AdminMainNavX on AdminMainNav {
  static const groupOrder = <String>[
    'dashboard',
    'operations',
    'users',
    'finance',
    'marketing',
    'communications',
    'areas_pricing',
    'support',
    'analytics',
    'system',
  ];

  String groupId() {
    switch (this) {
      case AdminMainNav.overview:
        return 'dashboard';
      case AdminMainNav.liveMap:
      case AdminMainNav.trips:
      case AdminMainNav.failedBookings:
      case AdminMainNav.rideFeedback:
      case AdminMainNav.rideRewardApprovals:
      case AdminMainNav.fraudMonitor:
        return 'operations';
      case AdminMainNav.customers:
      case AdminMainNav.drivers:
        return 'users';
      case AdminMainNav.finance:
      case AdminMainNav.driverWallets:
      case AdminMainNav.platformRevenue:
      case AdminMainNav.financialRequests:
        return 'finance';
      case AdminMainNav.rewards:
      case AdminMainNav.referralRewards:
      case AdminMainNav.announcements:
      case AdminMainNav.commercialAds:
      case AdminMainNav.competitions:
      case AdminMainNav.campaigns:
      case AdminMainNav.businessPartners:
      case AdminMainNav.monthlyLeaderboard:
        return 'marketing';
      case AdminMainNav.notifications:
        return 'communications';
      case AdminMainNav.serviceAreas:
      case AdminMainNav.places:
      case AdminMainNav.pricing:
      case AdminMainNav.fareEscalation:
        return 'areas_pricing';
      case AdminMainNav.support:
      case AdminMainNav.helpCenter:
        return 'support';
      case AdminMainNav.reports:
      case AdminMainNav.costs:
        return 'analytics';
      case AdminMainNav.appUpdates:
      case AdminMainNav.settings:
        return 'system';
    }
  }

  String groupTitle(bool isAr) {
    switch (groupId()) {
      case 'dashboard':
        return isAr ? 'لوحة التحكم' : 'Dashboard';
      case 'operations':
        return isAr ? 'التشغيل' : 'Operations';
      case 'users':
        return isAr ? 'المستخدمون' : 'Users';
      case 'finance':
        return isAr ? 'الإدارة المالية' : 'Financial management';
      case 'marketing':
        return isAr ? 'التسويق والنمو' : 'Marketing and growth';
      case 'communications':
        return isAr ? 'التواصل' : 'Communications';
      case 'areas_pricing':
        return isAr ? 'مناطق الخدمة والتسعير' : 'Service areas and pricing';
      case 'support':
        return isAr ? 'دعم الزبائن' : 'Customer support';
      case 'analytics':
        return isAr ? 'التحليلات والتقارير' : 'Analytics and reports';
      default:
        return isAr ? 'إدارة النظام' : 'System administration';
    }
  }

  String title(bool isAr) {
    switch (this) {
      case AdminMainNav.overview:
        return isAr ? 'نظرة عامة' : 'Overview';
      case AdminMainNav.customers:
        return isAr ? 'الزبائن' : 'Customers';
      case AdminMainNav.drivers:
        return isAr ? 'السائقون والموافقات' : 'Drivers & approvals';
      case AdminMainNav.liveMap:
        return isAr ? 'الخريطة المباشرة' : 'Live map';
      case AdminMainNav.trips:
        return isAr ? 'المشاوير' : 'Trips';
      case AdminMainNav.failedBookings:
        return isAr ? 'الحجوزات الفاشلة' : 'Failed bookings';
      case AdminMainNav.rideFeedback:
        return isAr ? 'آراء الزبائن وأسباب الإلغاء' : 'Customer feedback';
      case AdminMainNav.rideRewardApprovals:
        return 'اعتماد الرحلات والمكافآت';
      case AdminMainNav.fraudMonitor:
        return 'مراقبة الرحلات الوهمية والتلاعب';
      case AdminMainNav.rewards:
        return isAr ? 'المكافآت والإعلانات' : 'Rewards and announcements';
      case AdminMainNav.referralRewards:
        return isAr
            ? 'إدارة الإحالات والمكافآت'
            : 'Referral & Rewards Management';
      case AdminMainNav.finance:
        return isAr ? 'المالية' : 'Finance';
      case AdminMainNav.driverWallets:
        return isAr ? 'محافظ السائقين' : 'Driver wallets';
      case AdminMainNav.platformRevenue:
        return isAr ? 'عمولة المنصة والإيرادات' : 'Platform commission';
      case AdminMainNav.financialRequests:
        return isAr ? 'الطلبات المالية' : 'Financial requests';
      case AdminMainNav.pricing:
        return isAr ? 'أسعار المشاوير' : 'Trip pricing';
      case AdminMainNav.fareEscalation:
        return isAr
            ? 'الزيادة التلقائية لأجور المشاوير'
            : 'Dynamic Fare Escalation';
      case AdminMainNav.serviceAreas:
        return isAr ? 'مناطق الخدمة' : 'Service areas';
      case AdminMainNav.places:
        return isAr ? 'إدارة الأماكن' : 'Places';
      case AdminMainNav.notifications:
        return isAr ? 'إشعارات الدفع' : 'Push notifications';
      case AdminMainNav.announcements:
        return isAr ? 'إدارة الإعلانات' : 'Announcements';
      case AdminMainNav.commercialAds:
        return isAr ? 'إدارة الإعلانات التجارية' : 'Commercial ads';
      case AdminMainNav.competitions:
        return isAr ? 'المسابقات' : 'Competitions';
      case AdminMainNav.campaigns:
        return isAr ? 'العروض والحملات الترويجية' : 'Promotional campaigns';
      case AdminMainNav.businessPartners:
        return isAr ? 'شركاء الأعمال' : 'Business partners';
      case AdminMainNav.monthlyLeaderboard:
        return isAr ? 'لوحة المتصدرين الشهرية' : 'Monthly leaderboard';
      case AdminMainNav.reports:
        return isAr ? 'التقارير المالية' : 'Financial reports';
      case AdminMainNav.costs:
        return isAr ? 'مراقبة التكاليف' : 'Cost monitoring';
      case AdminMainNav.support:
        return isAr ? 'الشكاوى والدعم' : 'Complaints & support';
      case AdminMainNav.helpCenter:
        return isAr ? 'إدارة الأسئلة الشائعة والدعم' : 'FAQ and support';
      case AdminMainNav.appUpdates:
        return isAr ? 'إدارة تحديثات التطبيق' : 'App updates';
      case AdminMainNav.settings:
        return isAr ? 'الصلاحيات والإعدادات' : 'Permissions & settings';
    }
  }

  IconData get icon {
    switch (this) {
      case AdminMainNav.overview:
        return Icons.dashboard_outlined;
      case AdminMainNav.customers:
        return Icons.people_outline;
      case AdminMainNav.drivers:
        return Icons.badge_outlined;
      case AdminMainNav.liveMap:
        return Icons.map_outlined;
      case AdminMainNav.trips:
        return Icons.route_outlined;
      case AdminMainNav.failedBookings:
        return Icons.error_outline;
      case AdminMainNav.rideFeedback:
        return Icons.reviews_outlined;
      case AdminMainNav.rideRewardApprovals:
        return Icons.fact_check_outlined;
      case AdminMainNav.fraudMonitor:
        return Icons.policy_outlined;
      case AdminMainNav.rewards:
        return Icons.card_giftcard_outlined;
      case AdminMainNav.referralRewards:
        return Icons.group_add_outlined;
      case AdminMainNav.finance:
        return Icons.account_balance_wallet_outlined;
      case AdminMainNav.driverWallets:
        return Icons.account_balance_outlined;
      case AdminMainNav.platformRevenue:
        return Icons.percent_outlined;
      case AdminMainNav.financialRequests:
        return Icons.payments_outlined;
      case AdminMainNav.pricing:
        return Icons.sell_outlined;
      case AdminMainNav.fareEscalation:
        return Icons.trending_up;
      case AdminMainNav.serviceAreas:
        return Icons.pin_drop_outlined;
      case AdminMainNav.places:
        return Icons.place_outlined;
      case AdminMainNav.notifications:
        return Icons.notifications_active_outlined;
      case AdminMainNav.announcements:
        return Icons.campaign_outlined;
      case AdminMainNav.commercialAds:
        return Icons.storefront_outlined;
      case AdminMainNav.competitions:
        return Icons.emoji_events_outlined;
      case AdminMainNav.campaigns:
        return Icons.card_giftcard;
      case AdminMainNav.businessPartners:
        return Icons.store_mall_directory_outlined;
      case AdminMainNav.monthlyLeaderboard:
        return Icons.leaderboard_outlined;
      case AdminMainNav.reports:
        return Icons.insights_outlined;
      case AdminMainNav.costs:
        return Icons.payments_outlined;
      case AdminMainNav.support:
        return Icons.support_agent_outlined;
      case AdminMainNav.helpCenter:
        return Icons.quiz_outlined;
      case AdminMainNav.appUpdates:
        return Icons.system_update_alt;
      case AdminMainNav.settings:
        return Icons.admin_panel_settings_outlined;
    }
  }

  bool visibleFor(AppUser user) {
    bool can(String key) => user.hasAdminPermission(key);
    switch (this) {
      case AdminMainNav.overview:
        return can(AdminPermissions.overview);
      case AdminMainNav.customers:
        return can(AdminPermissions.customers);
      case AdminMainNav.drivers:
        return can(AdminPermissions.pendingDrivers) ||
            can(AdminPermissions.allDrivers);
      case AdminMainNav.liveMap:
        return can(AdminPermissions.liveMap);
      case AdminMainNav.trips:
        return can(AdminPermissions.activeRides) ||
            can(AdminPermissions.rideHistory);
      case AdminMainNav.failedBookings:
      case AdminMainNav.rideFeedback:
      case AdminMainNav.fraudMonitor:
        return can(AdminPermissions.overview) ||
            can(AdminPermissions.supportInbox);
      case AdminMainNav.rideRewardApprovals:
        return can(AdminPermissions.rewards) ||
            can(AdminPermissions.rideHistory) ||
            can(AdminPermissions.customers);
      case AdminMainNav.rewards:
        return can(AdminPermissions.rewards) ||
            can(AdminPermissions.promoCodes) ||
            can(AdminPermissions.notifications) ||
            can(AdminPermissions.appSettings);
      case AdminMainNav.referralRewards:
        return can(AdminPermissions.rewards);
      case AdminMainNav.notifications:
        return can(AdminPermissions.notifications);
      case AdminMainNav.announcements:
      case AdminMainNav.commercialAds:
        return can(AdminPermissions.notifications) ||
            can(AdminPermissions.rewards) ||
            can(AdminPermissions.appSettings);
      case AdminMainNav.competitions:
        return can(AdminPermissions.notifications) ||
            can(AdminPermissions.rewards) ||
            can(AdminPermissions.appSettings);
      case AdminMainNav.campaigns:
        return can(AdminPermissions.pricing) ||
            can(AdminPermissions.appSettings) ||
            can(AdminPermissions.overview);
      case AdminMainNav.businessPartners:
        return can(AdminPermissions.businessPartners);
      case AdminMainNav.monthlyLeaderboard:
        return can(AdminPermissions.monthlyLeaderboard);
      case AdminMainNav.finance:
        return can(AdminPermissions.wallet) || can(AdminPermissions.earnings);
      case AdminMainNav.driverWallets:
        return can(AdminPermissions.wallet) || can(AdminPermissions.earnings);
      case AdminMainNav.platformRevenue:
        return can(AdminPermissions.earnings) || can(AdminPermissions.pricing);
      case AdminMainNav.financialRequests:
        return can(AdminPermissions.wallet) || can(AdminPermissions.earnings);
      case AdminMainNav.pricing:
      case AdminMainNav.fareEscalation:
        return can(AdminPermissions.pricing);
      case AdminMainNav.serviceAreas:
      case AdminMainNav.places:
        return can(AdminPermissions.serviceAreas);
      case AdminMainNav.reports:
        return can(AdminPermissions.reports);
      case AdminMainNav.costs:
        return can(AdminPermissions.overview) || can(AdminPermissions.appSettings);
      case AdminMainNav.support:
        return can(AdminPermissions.supportInbox) ||
            can(AdminPermissions.complaints);
      case AdminMainNav.helpCenter:
        return can(AdminPermissions.supportInbox) ||
            can(AdminPermissions.notifications) ||
            can(AdminPermissions.appSettings);
      case AdminMainNav.appUpdates:
        return can(AdminPermissions.appSettings);
      case AdminMainNav.settings:
        return can(AdminPermissions.appSettings) ||
            can(AdminPermissions.manageAssistants) ||
            can(AdminPermissions.auditLog);
    }
  }

  static List<AdminMainNav> forUser(AppUser user) {
    final items =
        AdminMainNav.values.where((nav) => nav.visibleFor(user)).toList();
    items.sort((a, b) {
      final groupCompare = groupOrder
          .indexOf(a.groupId())
          .compareTo(groupOrder.indexOf(b.groupId()));
      if (groupCompare != 0) return groupCompare;
      return a.index.compareTo(b.index);
    });
    return items;
  }
}

typedef AdminNavigate = void Function(
  AdminMainNav destination, {
  int tabIndex,
});
