import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/complaint_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:provider/provider.dart';

class AdminHomeDashboard extends StatefulWidget {
  const AdminHomeDashboard({
    super.key,
    required this.adminUser,
    required this.onNavigate,
  });

  final AppUser adminUser;
  final AdminNavigate onNavigate;

  @override
  State<AdminHomeDashboard> createState() => _AdminHomeDashboardState();
}

class _AdminHomeDashboardState extends State<AdminHomeDashboard> {
  var _activeRides = 0;
  var _pendingDrivers = 0;
  var _pendingRecharges = 0;
  var _pendingWithdrawals = 0;
  var _openComplaints = 0;

  int get _walletQueue => _pendingRecharges + _pendingWithdrawals;
  final _subs = <StreamSubscription>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  void _listen() {
    final admin = context.read<AppState>().adminService;
    final wallet = context.read<AppState>().walletService;
    final u = widget.adminUser;

    if (u.hasAdminPermission(AdminPermissions.activeRides)) {
      _subs.add(admin.watchActiveRides().listen((r) {
        if (mounted) setState(() => _activeRides = r.length);
      }));
    }
    if (u.hasAdminPermission(AdminPermissions.pendingDrivers)) {
      _subs.add(admin.watchAllDrivers().listen((drivers) {
        final n = drivers
            .where((d) => d.approvalStatus == DriverApprovalStatus.pending)
            .length;
        if (mounted) setState(() => _pendingDrivers = n);
      }));
    }
    if (u.hasAdminPermission(AdminPermissions.wallet)) {
      _subs.add(wallet.watchPendingRechargeRequests().listen((list) {
        if (mounted) setState(() => _pendingRecharges = list.length);
      }));
      _subs.add(wallet.watchWithdrawalRequests(status: 'pending').listen((list) {
        if (mounted) setState(() => _pendingWithdrawals = list.length);
      }));
    }
    if (u.hasAdminPermission(AdminPermissions.complaints)) {
      _subs.add(context.read<AppState>().complaintService.watchAll().listen((list) {
        final n = list
            .where((c) => c.status != ComplaintStatus.resolved)
            .length;
        if (mounted) setState(() => _openComplaints = n);
      }));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  bool _can(String p) => widget.adminUser.hasAdminPermission(p);

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          isAr ? 'مرحباً — ماذا تريد أن تفعل الآن؟' : 'Welcome — what do you need to do?',
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          isAr
              ? 'نشر العروض، متابعة المشاوير، والموافقة على السائقين من مكان واحد.'
              : 'Publish offers, track rides, and approve drivers from one place.',
          style: theme.textTheme.bodyMedium?.copyWith(color: const Color(0xFF6B7280)),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_can(AdminPermissions.activeRides))
              _MetricCard(
                label: isAr ? 'مشاوير الآن' : 'Active rides',
                value: '$_activeRides',
                color: const Color(0xFF0D9488),
                onTap: () => widget.onNavigate(AdminMainNav.trips),
              ),
            if (_can(AdminPermissions.pendingDrivers))
              _MetricCard(
                label: isAr ? 'سائقون بانتظار الموافقة' : 'Pending drivers',
                value: '$_pendingDrivers',
                color: const Color(0xFFEA580C),
                onTap: () => widget.onNavigate(AdminMainNav.drivers),
              ),
            if (_can(AdminPermissions.wallet))
              _MetricCard(
                label: isAr ? 'طلبات المحفظة' : 'Wallet requests',
                value: '$_walletQueue',
                color: const Color(0xFF2563EB),
                onTap: () => widget.onNavigate(AdminMainNav.wallets),
              ),
            if (_can(AdminPermissions.complaints))
              _MetricCard(
                label: isAr ? 'شكاوى مفتوحة' : 'Open complaints',
                value: '$_openComplaints',
                color: const Color(0xFFDC2626),
                onTap: () => widget.onNavigate(AdminMainNav.support),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text(
          isAr ? 'إجراءات سريعة' : 'Quick actions',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final cols = w > 900 ? 4 : (w > 500 ? 2 : 1);
            final tileW = cols == 1 ? w : (w - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (_can(AdminPermissions.notifications))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'إعلان للزبائن' : 'Customer home ad',
                      subtitle: isAr ? 'يظهر فوراً على التطبيق' : 'Live on app instantly',
                      icon: Icons.person_outline,
                      onTap: () => widget.onNavigate(AdminMainNav.announcements),
                    ),
                  ),
                if (_can(AdminPermissions.notifications))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'عرض للسائقين' : 'Driver home offer',
                      subtitle: isAr ? 'عروض خاصة للسائق' : 'Special driver offers',
                      icon: Icons.local_taxi_outlined,
                      onTap: () => widget.onNavigate(AdminMainNav.driverRewards),
                    ),
                  ),
                if (_can(AdminPermissions.rewards))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'عرض بعدد المشاوير' : 'Ride-count offer',
                      subtitle: isAr ? 'مثلاً 10 مشاوير = مكافأة' : 'e.g. 10 rides = reward',
                      icon: Icons.emoji_events_outlined,
                      onTap: () => widget.onNavigate(AdminMainNav.customerRewards),
                    ),
                  ),
                if (_can(AdminPermissions.liveMap))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'خريطة المشاوير' : 'Live map',
                      subtitle: isAr ? 'أين السائقون والرحلات' : 'Drivers & trips on map',
                      icon: Icons.map_outlined,
                      onTap: () => widget.onNavigate(AdminMainNav.liveMap),
                    ),
                  ),
                if (_can(AdminPermissions.customers))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'قائمة الزبائن' : 'Customers',
                      subtitle: isAr ? 'حسب منطقة الحجز' : 'By booking area',
                      icon: Icons.people_outline,
                      onTap: () => widget.onNavigate(AdminMainNav.customers),
                    ),
                  ),
                if (_can(AdminPermissions.pendingDrivers))
                  SizedBox(
                    width: tileW,
                    child: _ActionCard(
                      title: isAr ? 'موافقة سائق' : 'Approve drivers',
                      subtitle: isAr ? 'مراجعة الطلبات الجديدة' : 'Review new sign-ups',
                      icon: Icons.how_to_reg_outlined,
                      onTap: () => widget.onNavigate(AdminMainNav.drivers),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7ED),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFDBA74)),
          ),
          child: Row(
            children: [
              const Icon(Icons.lightbulb_outline, color: Color(0xFFC2410C)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isAr
                      ? 'العروض على الشاشة الرئيسية (زبون/سائق) لا تحتاج تحديث التطبيق — فقط «نشر» من قسم العروض.'
                      : 'Home-screen offers (customer/driver) need no app update — just publish from Offers.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: const Color(0xFF9A3412),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AdminChrome.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(label, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AdminChrome.cardBorder),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AdminChrome.sidebarAccent.withValues(alpha: 0.12),
                child: Icon(icon, color: AdminChrome.sidebarAccent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Color(0xFF9CA3AF)),
            ],
          ),
        ),
      ),
    );
  }
}