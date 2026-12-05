import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/features/admin/admin_hub_models.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_promotions_hub_panel.dart';
import 'package:provider/provider.dart';

/// Home hub: what needs attention + shortcuts to every area.
class AdminControlCenterPanel extends StatefulWidget {
  const AdminControlCenterPanel({
    super.key,
    required this.adminUser,
    required this.onNavigate,
  });

  final AppUser adminUser;
  final AdminNavigate onNavigate;

  @override
  State<AdminControlCenterPanel> createState() => _AdminControlCenterPanelState();
}

class _AdminControlCenterPanelState extends State<AdminControlCenterPanel> {
  var _activeRides = 0;
  var _pendingDrivers = 0;
  var _pendingRecharges = 0;
  var _pendingWithdrawals = 0;
  final _subs = <StreamSubscription>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bind());
  }

  void _bind() {
    final admin = context.read<AppState>().adminService;
    final wallet = context.read<AppState>().walletService;

    if (widget.adminUser.hasAdminPermission(AdminPermissions.activeRides)) {
      _subs.add(admin.watchActiveRides().listen((rides) {
        if (mounted) setState(() => _activeRides = rides.length);
      }));
    }
    if (widget.adminUser.hasAdminPermission(AdminPermissions.pendingDrivers)) {
      _subs.add(admin.watchAllDrivers().listen((drivers) {
        final n = drivers
            .where((d) => d.approvalStatus == DriverApprovalStatus.pending)
            .length;
        if (mounted) setState(() => _pendingDrivers = n);
      }));
    }
    if (widget.adminUser.hasAdminPermission(AdminPermissions.wallet)) {
      _subs.add(wallet.watchPendingRechargeRequests().listen((list) {
        if (mounted) setState(() => _pendingRecharges = list.length);
      }));
      _subs.add(
        wallet.watchWithdrawalRequests(status: 'pending').listen((list) {
          if (mounted) setState(() => _pendingWithdrawals = list.length);
        }),
      );
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  bool _can(String permission) => widget.adminUser.hasAdminPermission(permission);

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

  void go(AdminHubId hub, {String? permission, String? pageId}) =>
        widget.onNavigate(hub, permission: permission, pageId: pageId);

    final attention = <_TaskCard>[
      if (_can(AdminPermissions.pendingDrivers) && _pendingDrivers > 0)
        _TaskCard(
          title: isAr ? 'سائقون بانتظار الموافقة' : 'Drivers waiting for approval',
          count: _pendingDrivers,
          onTap: () => go(AdminHubId.people, permission: AdminPermissions.pendingDrivers),
        ),
      if (_can(AdminPermissions.activeRides) && _activeRides > 0)
        _TaskCard(
          title: isAr ? 'رحلات جارية الآن' : 'Rides in progress',
          count: _activeRides,
          onTap: () => go(AdminHubId.operations, permission: AdminPermissions.activeRides),
        ),
      if (_can(AdminPermissions.wallet) && (_pendingRecharges + _pendingWithdrawals) > 0)
        _TaskCard(
          title: isAr ? 'طلبات المحفظة' : 'Wallet requests',
          count: _pendingRecharges + _pendingWithdrawals,
          onTap: () => go(AdminHubId.finance, permission: AdminPermissions.wallet),
        ),
    ];

    final shortcuts = <_Shortcut>[
      if (_can(AdminPermissions.liveMap))
        _Shortcut(isAr ? 'خريطة مباشرة' : 'Live map',
            () => go(AdminHubId.operations, permission: AdminPermissions.liveMap)),
      if (AdminPromotionsHubPanel.canOpen(widget.adminUser))
        _Shortcut(
          isAr ? 'إنشاء عرض سريع' : 'Create quick offer',
          () => go(AdminHubId.finance, pageId: 'quick_offer'),
        ),
      if (AdminPromotionsHubPanel.canOpen(widget.adminUser))
        _Shortcut(
          isAr ? 'من يستحق المكافآت؟' : 'Who earns rewards?',
          () => go(AdminHubId.finance, pageId: 'promotions'),
        ),
      if (_can(AdminPermissions.notifications))
        _Shortcut(
          isAr ? 'إعلان زبائن — الرئيسية' : 'Customer home ad',
          () => go(AdminHubId.finance, pageId: 'home_ads_customers'),
        ),
      if (_can(AdminPermissions.notifications))
        _Shortcut(
          isAr ? 'عرض خاص للسائقين' : 'Driver home offer',
          () => go(AdminHubId.finance, pageId: 'home_ads_drivers'),
        ),
      if (_can(AdminPermissions.notifications))
        _Shortcut(isAr ? 'إشعار دفع (Push)' : 'Push notification',
            () => go(AdminHubId.inbox, permission: AdminPermissions.notifications)),
      if (_can(AdminPermissions.serviceAreas))
        _Shortcut(isAr ? 'مناطق الخدمة' : 'Service areas',
            () => go(AdminHubId.system, permission: AdminPermissions.serviceAreas)),
      if (_can(AdminPermissions.supportInbox))
        _Shortcut(isAr ? 'صندوق الدعم' : 'Support inbox',
            () => go(AdminHubId.inbox, permission: AdminPermissions.supportInbox)),
      if (_can(AdminPermissions.customers))
        _Shortcut(isAr ? 'الزبائن' : 'Customers',
            () => go(AdminHubId.people, permission: AdminPermissions.customers)),
      if (_can(AdminPermissions.reports))
        _Shortcut(isAr ? 'التقارير' : 'Reports',
            () => go(AdminHubId.system, permission: AdminPermissions.reports)),
    ];

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          isAr
              ? 'ابدأ من هنا — المهام العاجلة ثم الاختصارات.'
              : 'Start here — urgent tasks, then shortcuts.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AdminChrome.sidebarMuted,
              ),
        ),
        const SizedBox(height: 16),
        if (attention.isNotEmpty) ...[
          Text(
            isAr ? 'يحتاج انتباهك' : 'Needs your attention',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 10),
          ...attention.map((t) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: t,
              )),
          const SizedBox(height: 20),
        ] else ...[
          AdminSurfaceCard(
            child: Text(
              isAr ? 'لا توجد مهام عاجلة الآن.' : 'No urgent tasks right now.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          const SizedBox(height: 20),
        ],
        Text(
          isAr ? 'انتقل إلى' : 'Go to',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: shortcuts
              .map(
                (s) => SizedBox(
                  width: 280,
                  child: OutlinedButton(
                    onPressed: s.onTap,
                    style: OutlinedButton.styleFrom(
                      alignment: AlignmentDirectional.centerStart,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                    child: Text(s.label),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.title,
    required this.count,
    required this.onTap,
  });

  final String title;
  final int count;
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
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AdminChrome.cardBorder),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AdminChrome.warning.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shortcut {
  _Shortcut(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
}