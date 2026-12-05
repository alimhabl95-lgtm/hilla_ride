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
  customerRewards,
  driverRewards,
  announcements,
  banner,
  wallets,
  compensation,
  withdrawals,
  pricing,
  serviceAreas,
  notifications,
  reports,
  support,
  settings,
}

extension AdminMainNavX on AdminMainNav {
  String groupId() {
    switch (this) {
      case AdminMainNav.overview:
      case AdminMainNav.liveMap:
      case AdminMainNav.trips:
        return 'ops';
      case AdminMainNav.customers:
      case AdminMainNav.drivers:
        return 'people';
      case AdminMainNav.customerRewards:
      case AdminMainNav.driverRewards:
      case AdminMainNav.announcements:
      case AdminMainNav.banner:
        return 'rewards';
      case AdminMainNav.wallets:
      case AdminMainNav.compensation:
      case AdminMainNav.withdrawals:
      case AdminMainNav.pricing:
      case AdminMainNav.reports:
        return 'money';
      case AdminMainNav.serviceAreas:
      case AdminMainNav.notifications:
      case AdminMainNav.support:
      case AdminMainNav.settings:
        return 'system';
    }
  }

  String groupTitle(bool isAr) {
    switch (groupId()) {
      case 'ops':
        return isAr ? 'التشغيل' : 'Operations';
      case 'people':
        return isAr ? 'الأشخاص' : 'People';
      case 'rewards':
        return isAr ? 'المكافآت' : 'Rewards';
      case 'money':
        return isAr ? 'المالية' : 'Finance';
      default:
        return isAr ? 'النظام' : 'System';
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
      case AdminMainNav.customerRewards:
        return isAr ? 'مكافآت الزبائن' : 'Customer rewards';
      case AdminMainNav.driverRewards:
        return isAr ? 'مكافآت السائقين' : 'Driver rewards';
      case AdminMainNav.announcements:
        return isAr ? 'الإعلانات' : 'Announcements';
      case AdminMainNav.banner:
        return isAr ? 'شريط الشاشة الرئيسية' : 'Home banner';
      case AdminMainNav.wallets:
        return isAr ? 'المحافظ والأرصدة' : 'Wallets & balances';
      case AdminMainNav.compensation:
        return isAr ? 'تعويض المشوار المجاني' : 'Free-ride compensation';
      case AdminMainNav.withdrawals:
        return isAr ? 'طلبات السحب' : 'Withdrawals';
      case AdminMainNav.pricing:
        return isAr ? 'الأسعار والعمولة' : 'Prices & commission';
      case AdminMainNav.serviceAreas:
        return isAr ? 'مناطق الخدمة' : 'Service areas';
      case AdminMainNav.notifications:
        return isAr ? 'إشعارات الدفع' : 'Push notifications';
      case AdminMainNav.reports:
        return isAr ? 'التقارير المالية' : 'Financial reports';
      case AdminMainNav.support:
        return isAr ? 'الشكاوى والدعم' : 'Complaints & support';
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
      case AdminMainNav.customerRewards:
        return Icons.card_giftcard_outlined;
      case AdminMainNav.driverRewards:
        return Icons.emoji_events_outlined;
      case AdminMainNav.announcements:
        return Icons.campaign_outlined;
      case AdminMainNav.banner:
        return Icons.view_carousel_outlined;
      case AdminMainNav.wallets:
        return Icons.account_balance_wallet_outlined;
      case AdminMainNav.compensation:
        return Icons.volunteer_activism_outlined;
      case AdminMainNav.withdrawals:
        return Icons.payments_outlined;
      case AdminMainNav.pricing:
        return Icons.sell_outlined;
      case AdminMainNav.serviceAreas:
        return Icons.pin_drop_outlined;
      case AdminMainNav.notifications:
        return Icons.notifications_active_outlined;
      case AdminMainNav.reports:
        return Icons.insights_outlined;
      case AdminMainNav.support:
        return Icons.support_agent_outlined;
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
      case AdminMainNav.customerRewards:
        return can(AdminPermissions.rewards) || can(AdminPermissions.promoCodes);
      case AdminMainNav.driverRewards:
        return can(AdminPermissions.rewards) ||
            can(AdminPermissions.wallet) ||
            can(AdminPermissions.earnings);
      case AdminMainNav.announcements:
      case AdminMainNav.notifications:
        return can(AdminPermissions.notifications);
      case AdminMainNav.banner:
        return can(AdminPermissions.notifications) ||
            can(AdminPermissions.appSettings);
      case AdminMainNav.wallets:
      case AdminMainNav.withdrawals:
        return can(AdminPermissions.wallet) || can(AdminPermissions.earnings);
      case AdminMainNav.compensation:
        return can(AdminPermissions.wallet) ||
            can(AdminPermissions.earnings) ||
            can(AdminPermissions.rewards);
      case AdminMainNav.pricing:
        return can(AdminPermissions.pricing);
      case AdminMainNav.serviceAreas:
        return can(AdminPermissions.serviceAreas);
      case AdminMainNav.reports:
        return can(AdminPermissions.reports);
      case AdminMainNav.support:
        return can(AdminPermissions.supportInbox) ||
            can(AdminPermissions.complaints);
      case AdminMainNav.settings:
        return can(AdminPermissions.appSettings) ||
            can(AdminPermissions.manageAssistants) ||
            can(AdminPermissions.auditLog);
    }
  }

  static List<AdminMainNav> forUser(AppUser user) =>
      AdminMainNav.values.where((n) => n.visibleFor(user)).toList();
}

typedef AdminNavigate = void Function(
  AdminMainNav destination, {
  int tabIndex,
});
