import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/core/models/promotion_models.dart';
import 'package:hilla_ride/core/services/promotion_service.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_promo_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_promotion_editor.dart';
import 'package:hilla_ride/features/admin/widgets/admin_rewards_panel.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';

String _iqd(int amount, bool isAr) {
  final n = NumberFormat.decimalPattern('en').format(amount);
  return isAr ? '$n د.ع' : '$n IQD';
}

String _errorText(Object e) {
  final match = RegExp(r'\] (.*)$').firstMatch('$e');
  return match?.group(1) ?? '$e';
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Rewards & Promotions: one place for customer and driver promotions,
/// payouts, spending and fraud protection.
class AdminPromotionsHubPanel extends StatefulWidget {
  const AdminPromotionsHubPanel({
    super.key,
    required this.adminUser,
    this.focusAudience,
  });

  final AppUser adminUser;
  final PromotionAudience? focusAudience;

  static bool canOpen(AppUser user) => _customerAccess(user) || _driverAccess(user);

  static bool _customerAccess(AppUser u) =>
      u.hasAdminPermission(AdminPermissions.rewards) || u.hasAdminPermission(AdminPermissions.promoCodes);

  static bool _driverAccess(AppUser u) =>
      u.hasAdminPermission(AdminPermissions.rewards) ||
      u.hasAdminPermission(AdminPermissions.wallet) ||
      u.hasAdminPermission(AdminPermissions.earnings);

  @override
  State<AdminPromotionsHubPanel> createState() => _AdminPromotionsHubPanelState();
}

class _AdminPromotionsHubPanelState extends State<AdminPromotionsHubPanel> {
  final _service = PromotionService();

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context)!.localeName.startsWith('ar');
    final u = widget.adminUser;
    final customer = AdminPromotionsHubPanel._customerAccess(u);
    final driver = AdminPromotionsHubPanel._driverAccess(u);
    final tabs = <(String, Widget)>[
      if (customer)
        (isAr ? 'زبائن — بالمشاوير' : 'Customers — rides',
            _PromotionListTab(service: _service, isAr: isAr, audience: PromotionAudience.customer)),
      if (driver)
        (isAr ? 'سائقون — بالمشاوير' : 'Drivers — rides',
            _PromotionListTab(service: _service, isAr: isAr, audience: PromotionAudience.driver)),
      (isAr ? 'نظرة عامة' : 'Overview', _OverviewTab(service: _service, isAr: isAr)),
      if (customer)
        (isAr ? 'الدفعات النقدية' : 'Cash payouts', _PayoutsTab(service: _service, isAr: isAr)),
      (isAr ? 'الحماية من الاحتيال' : 'Fraud protection', _FraudTab(service: _service, isAr: isAr)),
      if (u.hasAdminPermission(AdminPermissions.promoCodes))
        (isAr ? 'أكواد الخصم والولاء' : 'Promo codes & loyalty', const AdminPromoPanel()),
      if (u.hasAdminPermission(AdminPermissions.rewards))
        (isAr ? 'حملات السائقين المتقدمة' : 'Advanced driver campaigns', const AdminRewardsPanel()),
    ];

    var start = 0;
    final focus = widget.focusAudience;
    if (focus != null) {
      for (var i = 0; i < tabs.length; i++) {
        final child = tabs[i].$2;
        if (child is _PromotionListTab && child.audience == focus) {
          start = i;
          break;
        }
      }
    }

    return DefaultTabController(
      key: ValueKey('promo-hub-$start-${tabs.length}'),
      length: tabs.length,
      initialIndex: start,
      child: ColoredBox(
        color: AdminChrome.contentBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                isAr ? 'المكافآت والعروض' : 'Rewards & Promotions',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [for (final t in tabs) Tab(text: t.$1)],
            ),
            const Divider(height: 1),
            Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
          ],
        ),
      ),
    );
  }
}

// --- Overview ---

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.service, required this.isAr});

  final PromotionService service;
  final bool isAr;

  @override
  Widget build(BuildContext context) {
    final month = DateFormat('yyyy-MM').format(DateTime.now().toUtc().add(const Duration(hours: 3)));
    return StreamBuilder<PromotionExpenseStats>(
      stream: service.watchExpenses(month),
      builder: (context, monthSnap) {
        return StreamBuilder<PromotionExpenseStats>(
          stream: service.watchExpenses('totals'),
          builder: (context, totalSnap) {
            final m = monthSnap.data ?? const PromotionExpenseStats({});
            final t = totalSnap.data ?? const PromotionExpenseStats({});
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                AdminSurfaceCard(
                  child: LayoutBuilder(builder: (context, box) {
                    final wide = box.maxWidth > 700;
                    Widget cell(String label, String value, [String? note]) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label, style: Theme.of(context).textTheme.bodySmall),
                                const SizedBox(height: 4),
                                Text(
                                  value,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                if (note != null)
                                  Text(note, style: Theme.of(context).textTheme.labelSmall),
                              ],
                            ),
                          ),
                        );
                    final active = StreamBuilder<int>(
                      stream: service.watchActivePromotionCount(),
                      builder: (context, s) =>
                          cell(isAr ? 'عروض نشطة' : 'Active', '${s.data ?? 0}'),
                    );
                    final payouts = StreamBuilder<List<PromotionGrant>>(
                      stream: service.watchPayouts(),
                      builder: (context, s) {
                        final pending =
                            (s.data ?? const []).where((g) => g.status == 'pending').toList();
                        final sum = pending.fold<int>(0, (a, g) => a + g.amountIqd);
                        return cell(
                          isAr ? 'دفعات بانتظار التسليم' : 'Payouts waiting',
                          '${pending.length}',
                          _iqd(sum, isAr),
                        );
                      },
                    );
                    if (wide) {
                      return Row(children: [
                        cell(isAr ? 'مصروف هذا الشهر' : 'Spend this month', _iqd(m.helloxTotal, isAr)),
                        cell(isAr ? 'المصروف الإجمالي' : 'Total spend', _iqd(t.helloxTotal, isAr)),
                        active,
                        payouts,
                      ]);
                    }
                    return Column(children: [
                      Row(children: [
                        cell(isAr ? 'مصروف هذا الشهر' : 'Spend this month', _iqd(m.helloxTotal, isAr)),
                        cell(isAr ? 'المصروف الإجمالي' : 'Total spend', _iqd(t.helloxTotal, isAr)),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [active, payouts]),
                    ]);
                  }),
                ),
                const SizedBox(height: 16),
                AdminSurfaceCard(
                  title: isAr ? 'تفاصيل المصروف' : 'Spending breakdown',
                  child: Table(
                    columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2), 2: FlexColumnWidth(2)},
                    children: [
                      _row(context, isAr ? 'النوع' : 'Type', isAr ? 'هذا الشهر' : 'This month',
                          isAr ? 'الإجمالي' : 'Total', header: true),
                      for (final f in PromotionExpenseStats.helloxFields)
                        _row(context, expenseFieldLabel(f, isAr), _iqd(m.value(f), isAr), _iqd(t.value(f), isAr)),
                      _row(context, isAr ? 'المجموع (HELLOX)' : 'Total (HELLOX)', _iqd(m.helloxTotal, isAr),
                          _iqd(t.helloxTotal, isAr), header: true),
                      _row(context, expenseFieldLabel('customerDiscountDriverIqd', isAr),
                          _iqd(m.driverFundedDiscounts, isAr), _iqd(t.driverFundedDiscounts, isAr)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isAr
                      ? 'يبدأ التتبع من تاريخ تفعيل هذا القسم. المكافآت النقدية تُحتسب عند منحها؛ المشاوير المجانية عند استخدامها.'
                      : 'Tracking starts when this section went live. Cash rewards count when granted; free rides count when used.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            );
          },
        );
      },
    );
  }

  TableRow _row(BuildContext context, String a, String b, String c, {bool header = false}) {
    final style = header
        ? Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)
        : Theme.of(context).textTheme.bodyMedium;
    Widget cell(String s) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(s, style: style));
    return TableRow(children: [cell(a), cell(b), cell(c)]);
  }
}

// --- Promotion lists ---

class _PromotionListTab extends StatelessWidget {
  const _PromotionListTab({required this.service, required this.isAr, required this.audience});

  final PromotionService service;
  final bool isAr;
  final PromotionAudience audience;

  bool get isDriver => audience == PromotionAudience.driver;

  Future<void> _create(BuildContext context) async {
    final types = PromotionType.values.where((t) => t.audience == audience).toList();
    final type = await showDialog<PromotionType>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(isAr ? 'اختر نوع العرض' : 'Choose a promotion type'),
        children: [
          for (final t in types)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t.label(isAr), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t.help(isAr)),
              ),
            ),
        ],
      ),
    );
    if (type == null || !context.mounted) return;
    await showPromotionEditor(context, isAr: isAr, type: type);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Promotion>>(
      stream: service.watchPromotions(audience),
      builder: (context, snap) {
        final items = snap.data ?? const <Promotion>[];
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isDriver
                        ? (isAr ? 'رصيد ترحيبي، مكافآت المشاوير، خصومات العمولة والرصيد الترويجي.' : 'Welcome credit, ride bonuses, commission offers and promotional credit.')
                        : (isAr ? 'مشاوير مجانية، مكافآت نقدية وخصومات.' : 'Free rides, cash rewards and discounts.'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                FilledButton(
                  onPressed: () => _create(context),
                  child: Text(isAr ? 'عرض جديد' : 'New promotion'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isDriver) ...[
              _WelcomeCreditCard(service: service, isAr: isAr),
              const SizedBox(height: 12),
            ] else
              _LoyaltyNotice(isAr: isAr, promotions: items),
            if (snap.hasError)
              Text(_errorText(snap.error!), style: TextStyle(color: Theme.of(context).colorScheme.error))
            else if (snap.connectionState == ConnectionState.waiting && items.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (items.isEmpty)
              AdminSurfaceCard(
                child: Text(isAr ? 'لا توجد عروض بعد. اضغط "عرض جديد" للبدء.' : 'No promotions yet. Press "New promotion" to start.'),
              )
            else
              for (final p in items) ...[
                _PromotionCard(service: service, isAr: isAr, promotion: p),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

class _LoyaltyNotice extends StatelessWidget {
  const _LoyaltyNotice({required this.isAr, required this.promotions});

  final bool isAr;
  final List<Promotion> promotions;

  @override
  Widget build(BuildContext context) {
    final hasFreeRidePromo = promotions.any(
      (p) => p.type == PromotionType.freeRideEveryN && p.status == PromotionStatus.active,
    );
    if (!hasFreeRidePromo) return const SizedBox.shrink();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('config').doc('loyalty').snapshots(),
      builder: (context, snap) {
        if (snap.data?.data()?['enabled'] != true) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AdminSurfaceCard(
            color: const Color(0xFFFFFBEB),
            child: Text(isAr
                ? 'تنبيه: برنامج الولاء الكلاسيكي (تبويب أكواد الخصم والولاء) مفعّل أيضاً، لذلك قد يكسب الزبون مشاوير مجانية من الاثنين.'
                : 'Note: the classic loyalty program (Promo codes & loyalty tab) is also on, so customers can earn free rides from both.'),
          ),
        );
      },
    );
  }
}

class _WelcomeCreditCard extends StatefulWidget {
  const _WelcomeCreditCard({required this.service, required this.isAr});

  final PromotionService service;
  final bool isAr;

  @override
  State<_WelcomeCreditCard> createState() => _WelcomeCreditCardState();
}

class _WelcomeCreditCardState extends State<_WelcomeCreditCard> {
  final _ctl = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final isAr = widget.isAr;
    final v = int.tryParse(_ctl.text.trim().replaceAll(',', ''));
    if (v == null || v < 0) {
      _snack(context, isAr ? 'أدخل مبلغاً صحيحاً (0 لإيقافه)' : 'Enter a valid amount (0 turns it off)');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.saveWelcomeCredit(v);
      if (mounted) _snack(context, isAr ? 'تم حفظ الرصيد الترحيبي' : 'Welcome credit saved');
    } catch (e) {
      if (mounted) _snack(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    return StreamBuilder<int>(
      stream: widget.service.watchWelcomeCredit(),
      builder: (context, snap) {
        if (snap.hasData && !_loaded) {
          _loaded = true;
          _ctl.text = '${snap.data}';
        }
        return AdminSurfaceCard(
          title: isAr ? 'الرصيد الترحيبي للسائقين الجدد' : 'Welcome credit for new drivers',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isAr
                    ? 'يُضاف مرة واحدة إلى محفظة السائق عند الموافقة على حسابه. ضع 0 لإيقافه.'
                    : 'Added once to the driver wallet when the account is approved. Set 0 to turn it off.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _ctl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonal(
                    onPressed: _saving ? null : _save,
                    child: Text(isAr ? 'حفظ' : 'Save'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PromotionCard extends StatelessWidget {
  const _PromotionCard({required this.service, required this.isAr, required this.promotion});

  final PromotionService service;
  final bool isAr;
  final Promotion promotion;

  Color _statusColor(Promotion p) {
    if (p.budgetExhausted) return AdminChrome.danger;
    switch (p.status) {
      case PromotionStatus.active:
        return p.isScheduledLater ? AdminChrome.info : AdminChrome.success;
      case PromotionStatus.paused:
        return AdminChrome.warning;
      default:
        return AdminChrome.sidebarMuted;
    }
  }

  String _statusText(Promotion p) {
    if (p.budgetExhausted) return isAr ? 'نفدت الميزانية' : 'Budget used up';
    if (p.isScheduledLater) return isAr ? 'مجدول' : 'Scheduled';
    return promotionStatusLabel(p.status, isAr);
  }

  Future<void> _run(BuildContext context, Future<Map<String, dynamic>> Function() action, String done) async {
    try {
      final result = await action();
      if (!context.mounted) return;
      final apply = result['applyResult'] ?? (result.containsKey('granted') ? result : null);
      final extra = apply is Map && apply['granted'] != null
          ? (isAr ? ' • طُبّق على ${apply['granted']}' : ' • applied to ${apply['granted']}')
          : '';
      _snack(context, '$done$extra');
    } catch (e) {
      if (context.mounted) _snack(context, _errorText(e));
    }
  }

  Future<bool> _confirm(BuildContext context, String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(isAr ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isAr ? 'تأكيد' : 'Confirm')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _onAction(BuildContext context, String action) async {
    final p = promotion;
    switch (action) {
      case 'edit':
        await showPromotionEditor(context, isAr: isAr, type: p.type, existing: p);
      case 'activate':
        final body = p.type.isRideBased
            ? (isAr ? 'ستُحتسب المشاوير المكتملة من الآن.' : 'Completed rides will count from now.')
            : (isAr ? 'سيُطبَّق العرض على كل المؤهلين الآن.' : 'The promotion will be applied to everyone eligible now.');
        if (await _confirm(context, isAr ? 'تفعيل العرض؟' : 'Activate promotion?', body) && context.mounted) {
          await _run(context, () => service.setStatus(p.id, PromotionStatus.active), isAr ? 'تم التفعيل' : 'Activated');
        }
      case 'pause':
        await _run(context, () => service.setStatus(p.id, PromotionStatus.paused), isAr ? 'تم الإيقاف المؤقت' : 'Paused');
      case 'end':
        if (await _confirm(context, isAr ? 'إنهاء العرض؟' : 'End promotion?',
                isAr ? 'لن تُمنح مكافآت جديدة. المكافآت الممنوحة سابقاً تبقى صالحة.' : 'No new rewards will be given. Rewards already granted stay valid.') &&
            context.mounted) {
          await _run(context, () => service.setStatus(p.id, PromotionStatus.ended), isAr ? 'تم الإنهاء' : 'Ended');
        }
      case 'delete':
        if (await _confirm(context, isAr ? 'حذف العرض؟' : 'Delete promotion?',
                isAr ? 'سيتوقف العرض ويختفي من القائمة. السجلات تبقى محفوظة.' : 'The promotion stops and is hidden. Records are kept.') &&
            context.mounted) {
          await _run(context, () => service.setStatus(p.id, PromotionStatus.deleted), isAr ? 'تم الحذف' : 'Deleted');
        }
      case 'apply':
        await _run(context, () => service.applyNow(p.id), isAr ? 'تم التطبيق' : 'Applied');
      case 'eligible':
        try {
          final r = await service.previewAudience(p.id);
          if (!context.mounted) return;
          final complete = r['complete'] != false;
          _snack(
            context,
            isAr
                ? 'المؤهلون الآن: ${r['eligible']} من ${r['scanned']}${complete ? '' : ' (جزئي)'}'
                : 'Eligible now: ${r['eligible']} of ${r['scanned']}${complete ? '' : ' (partial)'}',
          );
        } catch (e) {
          if (context.mounted) _snack(context, _errorText(e));
        }
      case 'details':
        await showDialog<void>(
          context: context,
          builder: (_) => _PromotionDetailsDialog(service: service, isAr: isAr, promotion: p),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = promotion;
    final color = _statusColor(p);
    final fmt = DateFormat('yyyy-MM-dd');
    final dates = [
      if (p.startAt != null) '${isAr ? 'من' : 'From'} ${fmt.format(p.startAt!)}',
      if (p.endAt != null) '${isAr ? 'إلى' : 'Until'} ${fmt.format(p.endAt!)}',
    ].join(' • ');
    final s = p.stats;
    final budgetFraction = p.budgetIqd != null && p.budgetIqd! > 0
        ? (s.spentIqd / p.budgetIqd!).clamp(0.0, 1.0)
        : null;

    return AdminSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(p.title(isAr),
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(_statusText(p),
                              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${p.type.label(isAr)} — ${p.summary(isAr, (v) => _iqd(v, isAr))}'),
                    if (dates.isNotEmpty)
                      Text(dates, style: Theme.of(context).textTheme.bodySmall),
                    if (p.audience == PromotionAudience.customer ||
                        p.audience == PromotionAudience.driver)
                      Text(
                        p.homeAd.enabled
                            ? (p.audience == PromotionAudience.driver
                                ? (isAr
                                    ? 'يظهر على الشاشة الرئيسية للسائق'
                                    : 'Shown on driver home screen')
                                : (isAr
                                    ? 'يظهر في تنبيهات الإدارة للزبون'
                                    : 'Shown in customer Management updates'))
                            : (isAr
                                ? 'بدون إعلان على الشاشة الرئيسية'
                                : 'No home-screen ad'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: p.homeAd.enabled
                                  ? AdminChrome.success
                                  : AdminChrome.sidebarMuted,
                            ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) => _onAction(context, v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'details', child: Text(isAr ? 'المتابعة والمستفيدون' : 'Progress & beneficiaries')),
                  PopupMenuItem(value: 'edit', child: Text(isAr ? 'تعديل' : 'Edit')),
                  if (p.status != PromotionStatus.active)
                    PopupMenuItem(value: 'activate', child: Text(isAr ? 'تفعيل' : 'Activate')),
                  if (p.status == PromotionStatus.active)
                    PopupMenuItem(value: 'pause', child: Text(isAr ? 'إيقاف مؤقت' : 'Pause')),
                  if (!p.type.isRideBased && p.status == PromotionStatus.active)
                    PopupMenuItem(value: 'apply', child: Text(isAr ? 'تطبيق على المؤهلين الآن' : 'Apply to eligible now')),
                  if (!p.type.isRideBased)
                    PopupMenuItem(value: 'eligible', child: Text(isAr ? 'عدد المؤهلين' : 'Count eligible')),
                  if (p.status != PromotionStatus.ended)
                    PopupMenuItem(value: 'end', child: Text(isAr ? 'إنهاء' : 'End')),
                  PopupMenuItem(value: 'delete', child: Text(isAr ? 'حذف' : 'Delete')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              if (p.type.isRideBased) _stat(context, isAr ? 'مشاركون' : 'Participants', '${s.participants}'),
              _stat(
                context,
                isAr ? 'مستفيدون' : 'Beneficiaries',
                p.maxBeneficiaries == null ? '${s.beneficiaries}' : '${s.beneficiaries} / ${p.maxBeneficiaries}',
              ),
              _stat(context, isAr ? 'مكافآت ممنوحة' : 'Rewards granted', '${s.rewardsCount}'),
              if (p.type == PromotionType.discount || p.type == PromotionType.freeRideEveryN ||
                  p.type == PromotionType.commissionDiscount)
                _stat(context, isAr ? 'مرات الاستخدام' : 'Times used', '${s.redemptions}'),
              _stat(
                context,
                isAr ? 'المصروف' : 'Spent',
                p.budgetIqd == null
                    ? _iqd(s.spentIqd, isAr)
                    : '${_iqd(s.spentIqd, isAr)} / ${_iqd(p.budgetIqd!, isAr)}',
              ),
            ],
          ),
          if (budgetFraction != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: budgetFraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: budgetFraction >= 0.9 ? AdminChrome.danger : AdminChrome.info,
            ),
          ],
          if (p.lastApplyResult != null && !p.type.isRideBased) ...[
            const SizedBox(height: 6),
            Text(
              _applySummary(p.lastApplyResult!),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  String _applySummary(Map<String, dynamic> r) {
    final skipped = r['skipped'] is Map ? Map<String, dynamic>.from(r['skipped'] as Map) : const <String, dynamic>{};
    final labels = {
      'has_active_promo': isAr ? 'لديه كود فعال' : 'already has a code',
      'already': isAr ? 'حصل عليه سابقاً' : 'already received',
      'min_rides': isAr ? 'مشاوير أقل من المطلوب' : 'too few rides',
      'max_rides': isAr ? 'مشاوير أكثر من الحد' : 'too many rides',
      'district': isAr ? 'منطقة أخرى' : 'other district',
      'joined_before': isAr ? 'سجّل قبل التاريخ' : 'joined earlier',
      'rating': isAr ? 'تقييم أقل' : 'lower rating',
      'full': isAr ? 'اكتمل العدد' : 'limit reached',
      'budget': isAr ? 'نفدت الميزانية' : 'budget used up',
    };
    final parts = skipped.entries
        .where((e) => labels.containsKey(e.key))
        .map((e) => '${labels[e.key]}: ${e.value}')
        .join(', ');
    final head = isAr ? 'آخر تطبيق: مُنح ${r['granted'] ?? 0}' : 'Last run: granted ${r['granted'] ?? 0}';
    final tail = r['complete'] == false ? (isAr ? ' • يُستكمل تلقائياً' : ' • continues automatically') : '';
    return parts.isEmpty ? '$head$tail' : '$head • ${isAr ? 'تم تخطي' : 'skipped'} — $parts$tail';
  }

  Widget _stat(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    );
  }
}

class _PromotionDetailsDialog extends StatelessWidget {
  const _PromotionDetailsDialog({required this.service, required this.isAr, required this.promotion});

  final PromotionService service;
  final bool isAr;
  final Promotion promotion;

  String _grantStatus(String s) {
    const ar = {
      'available': 'متاح',
      'redeemed': 'مُستخدم',
      'pending': 'بانتظار التسليم',
      'paid': 'مدفوع',
      'cancelled': 'ملغى',
      'posted': 'أُضيف للمحفظة',
      'processing': 'قيد المعالجة',
      'failed': 'فشل',
      'assigned': 'مُسند',
      'active': 'فعّال',
    };
    const en = {
      'available': 'Available',
      'redeemed': 'Used',
      'pending': 'Waiting for payout',
      'paid': 'Paid',
      'cancelled': 'Cancelled',
      'posted': 'Added to wallet',
      'processing': 'Processing',
      'failed': 'Failed',
      'assigned': 'Assigned',
      'active': 'Active',
    };
    return (isAr ? ar : en)[s] ?? s;
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    final showProgress = promotion.type.isRideBased;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
        child: DefaultTabController(
          length: showProgress ? 2 : 1,
          child: Column(
            children: [
              ListTile(
                title: Text(promotion.title(isAr), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(promotion.summary(isAr, (v) => _iqd(v, isAr))),
                trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ),
              TabBar(tabs: [
                if (showProgress) Tab(text: isAr ? 'من يستحق المكافأة' : 'Who earns next'),
                Tab(text: isAr ? 'المكافآت الممنوحة' : 'Rewards granted'),
              ]),
              Expanded(
                child: TabBarView(children: [
                  if (showProgress)
                    FutureBuilder<Map<String, dynamic>>(
                      future: service.listStandings(promotion.id, limit: 60),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        if (snap.hasError) {
                          return Center(child: Text(_errorText(snap.error!)));
                        }
                        final rows = (snap.data?['rows'] as List<dynamic>? ?? const [])
                            .map((e) => Map<String, dynamic>.from(e as Map))
                            .toList();
                        if (rows.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                isAr
                                    ? 'لا يوجد مشاركون بعد. يظهر الزبون/السائق هنا بعد أول مشوار مؤهل ضمن هذا العرض.'
                                    : 'No participants yet. Someone appears here after their first qualifying ride in this offer.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }
                        return ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final g = rows[i];
                            final name = '${g['userName'] ?? ''}'.trim();
                            final phone = '${g['userPhone'] ?? ''}'.trim();
                            final toward = (g['toward'] as num?)?.toInt() ?? 0;
                            final target = (g['target'] as num?)?.toInt() ?? 1;
                            final remaining = (g['remaining'] as num?)?.toInt() ?? 0;
                            final ready = g['ready'] == true;
                            final ridesTotal = (g['ridesTotal'] as num?)?.toInt() ?? 0;
                            final rewardsCount = (g['rewardsCount'] as num?)?.toInt() ?? 0;
                            return ListTile(
                              title: Text(
                                name.isEmpty ? '${g['userId']}' : name,
                                style: TextStyle(
                                  fontWeight: ready ? FontWeight.w800 : FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    [
                                      if (phone.isNotEmpty) phone,
                                      '${isAr ? 'مشاوير في العرض' : 'Rides in offer'}: $ridesTotal',
                                      '${isAr ? 'مكافآت سابقة' : 'Past rewards'}: $rewardsCount',
                                    ].join(' · '),
                                  ),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (toward / target).clamp(0.0, 1.0),
                                  ),
                                  if (ready)
                                    Text(
                                      isAr ? 'جاهز للمكافأة — تُمنح تلقائياً عند المشوار التالي' : 'Ready for reward — granted on the next qualifying ride',
                                      style: const TextStyle(
                                        color: AdminChrome.success,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    )
                                  else if (remaining > 0)
                                    Text(
                                      isAr ? 'باقي $remaining مشوار' : '$remaining rides to go',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                ],
                              ),
                              trailing: Text('$toward / $target'),
                            );
                          },
                        );
                      },
                    ),
                  StreamBuilder<List<PromotionGrant>>(
                    stream: service.watchGrants(promotion.id),
                    builder: (context, snap) {
                      if (snap.hasError) return Center(child: Text(_errorText(snap.error!)));
                      final items = snap.data ?? const [];
                      if (items.isEmpty) {
                        return Center(child: Text(isAr ? 'لم تُمنح مكافآت بعد' : 'No rewards granted yet'));
                      }
                      return ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final g = items[i];
                          final amount = g.valueIqd > 0 ? g.valueIqd : g.amountIqd;
                          return ListTile(
                            title: Text(g.userName.isEmpty ? g.userId : g.userName),
                            subtitle: Text([
                              if (g.userPhone.isNotEmpty) g.userPhone,
                              _grantStatus(g.status),
                              if (g.createdAt != null) fmt.format(g.createdAt!),
                            ].join('  •  ')),
                            trailing: amount > 0 ? Text(_iqd(amount, isAr)) : null,
                          );
                        },
                      );
                    },
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- Payouts ---

class _PayoutsTab extends StatefulWidget {
  const _PayoutsTab({required this.service, required this.isAr});

  final PromotionService service;
  final bool isAr;

  @override
  State<_PayoutsTab> createState() => _PayoutsTabState();
}

class _PayoutsTabState extends State<_PayoutsTab> {
  String _filter = 'pending';

  Future<void> _update(PromotionGrant g, String status) async {
    final isAr = widget.isAr;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(status == 'paid'
            ? (isAr ? 'تأكيد التسليم' : 'Confirm payout')
            : (isAr ? 'إلغاء المكافأة' : 'Cancel reward')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${g.userName} • ${g.userPhone} • ${_iqd(g.amountIqd, isAr)}'),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: InputDecoration(
                labelText: isAr ? 'ملاحظة (طريقة الدفع، رقم العملية...)' : 'Note (payment method, reference...)',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(isAr ? 'رجوع' : 'Back')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(isAr ? 'تأكيد' : 'Confirm')),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (ok != true) return;
    try {
      await widget.service.updatePayout(g.id, status, note: text);
      if (mounted) _snack(context, isAr ? 'تم التحديث' : 'Updated');
    } catch (e) {
      if (mounted) _snack(context, _errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final fmt = DateFormat('yyyy-MM-dd');
    final filters = {
      'pending': isAr ? 'بانتظار التسليم' : 'Waiting',
      'paid': isAr ? 'مدفوعة' : 'Paid',
      'cancelled': isAr ? 'ملغاة' : 'Cancelled',
      'all': isAr ? 'الكل' : 'All',
    };
    return StreamBuilder<List<PromotionGrant>>(
      stream: widget.service.watchPayouts(),
      builder: (context, snap) {
        final all = snap.data ?? const <PromotionGrant>[];
        final items = _filter == 'all' ? all : all.where((g) => g.status == _filter).toList();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              isAr
                  ? 'مكافآت الزبائن النقدية. سلّم المبلغ للزبون ثم اضغط "تم الدفع".'
                  : 'Customer cash rewards. Hand over the money, then press "Mark paid".',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final e in filters.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _filter == e.key,
                    onSelected: (_) => setState(() => _filter = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (snap.hasError)
              Text(_errorText(snap.error!), style: TextStyle(color: Theme.of(context).colorScheme.error))
            else if (items.isEmpty)
              AdminSurfaceCard(child: Text(isAr ? 'لا توجد دفعات' : 'No payouts'))
            else
              AdminSurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final g in items)
                      ListTile(
                        title: Text('${g.userName.isEmpty ? g.userId : g.userName} — ${_iqd(g.amountIqd, isAr)}'),
                        subtitle: Text([
                          if (g.userPhone.isNotEmpty) g.userPhone,
                          g.title(isAr),
                          if (g.createdAt != null) fmt.format(g.createdAt!),
                          filters[g.status] ?? g.status,
                        ].join('  •  ')),
                        trailing: g.status == 'pending'
                            ? Wrap(
                                spacing: 6,
                                children: [
                                  FilledButton(
                                    onPressed: () => _update(g, 'paid'),
                                    child: Text(isAr ? 'تم الدفع' : 'Mark paid'),
                                  ),
                                  TextButton(
                                    onPressed: () => _update(g, 'cancelled'),
                                    child: Text(isAr ? 'إلغاء' : 'Cancel'),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

// --- Fraud protection ---

class _FraudTab extends StatefulWidget {
  const _FraudTab({required this.service, required this.isAr});

  final PromotionService service;
  final bool isAr;

  @override
  State<_FraudTab> createState() => _FraudTabState();
}

class _FraudTabState extends State<_FraudTab> {
  final _c = <String, TextEditingController>{};
  bool _enabled = true;
  bool _blockSamePhone = true;
  bool _loaded = false;
  bool _saving = false;

  TextEditingController _ctl(String k) => _c.putIfAbsent(k, TextEditingController.new);

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(PromotionRules r) {
    _loaded = true;
    _enabled = r.enabled;
    _blockSamePhone = r.blockSamePhone;
    _ctl('minDistanceKm').text = '${r.minDistanceKm}';
    _ctl('minDurationMinutes').text = '${r.minDurationMinutes}';
    _ctl('customerDay').text = '${r.maxQualifyingRidesPerCustomerPerDay}';
    _ctl('driverDay').text = '${r.maxQualifyingRidesPerDriverPerDay}';
    _ctl('pairDay').text = '${r.maxRidesSamePairPerDay}';
  }

  Future<void> _save() async {
    final isAr = widget.isAr;
    double? d(String k) => double.tryParse(_ctl(k).text.trim());
    int? i(String k) => int.tryParse(_ctl(k).text.trim());
    final values = [d('minDistanceKm'), d('minDurationMinutes'), i('customerDay'), i('driverDay'), i('pairDay')];
    if (values.any((v) => v == null || v < 0)) {
      _snack(context, isAr ? 'تحقق من القيم' : 'Check the values');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.saveRules(PromotionRules(
        enabled: _enabled,
        minDistanceKm: d('minDistanceKm')!,
        minDurationMinutes: d('minDurationMinutes')!,
        maxQualifyingRidesPerCustomerPerDay: i('customerDay')!,
        maxQualifyingRidesPerDriverPerDay: i('driverDay')!,
        maxRidesSamePairPerDay: i('pairDay')!,
        blockSamePhone: _blockSamePhone,
      ));
      if (mounted) _snack(context, isAr ? 'تم حفظ القواعد' : 'Rules saved');
    } catch (e) {
      if (mounted) _snack(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label) => SizedBox(
        width: 260,
        child: TextField(
          controller: _ctl(key),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        StreamBuilder<PromotionRules>(
          stream: widget.service.watchRules(),
          builder: (context, snap) {
            if (snap.hasData && !_loaded) _load(snap.data!);
            return AdminSurfaceCard(
              title: isAr ? 'شروط المشوار المؤهل للمكافآت' : 'When does a ride count for rewards?',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr
                        ? 'المشاوير التي لا تحقق هذه الشروط لا تُحتسب لأي مكافأة (للزبون أو السائق)، لكنها تُدفع وتُحسب عمولتها بشكل عادي.'
                        : 'Rides that fail these checks do not count toward any customer or driver reward. They are still paid and charged commission as normal.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                    title: Text(isAr ? 'تفعيل فحص المسافة والمدة والحدود اليومية' : 'Check distance, duration and daily limits'),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _field('minDistanceKm', isAr ? 'أقل مسافة (كم)' : 'Minimum distance (km)'),
                      _field('minDurationMinutes', isAr ? 'أقل مدة (دقائق)' : 'Minimum duration (minutes)'),
                      _field('customerDay', isAr ? 'أقصى مشاوير مؤهلة للزبون يومياً' : 'Max counted rides per customer per day'),
                      _field('driverDay', isAr ? 'أقصى مشاوير مؤهلة للسائق يومياً' : 'Max counted rides per driver per day'),
                      _field('pairDay', isAr ? 'أقصى مشاوير لنفس الزبون والسائق يومياً' : 'Max rides same customer & driver per day'),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _blockSamePhone,
                    onChanged: (v) => setState(() => _blockSamePhone = v),
                    title: Text(isAr ? 'رفض المشوار إذا كان رقم الزبون والسائق نفسه' : 'Reject when customer and driver share a phone number'),
                  ),
                  Text(
                    isAr
                        ? 'دائماً: كل مشوار يُحتسب مرة واحدة فقط، وكل مكافأة لها معرّف فريد يمنع التكرار، والحسابات التجريبية مستبعدة.'
                        : 'Always on: each ride counts once, every reward has a unique ID that prevents duplicates, and test accounts are excluded.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(isAr ? 'حفظ القواعد' : 'Save rules'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        StreamBuilder<List<FlaggedRide>>(
          stream: widget.service.watchFlaggedRides(),
          builder: (context, snap) {
            final items = snap.data ?? const <FlaggedRide>[];
            return AdminSurfaceCard(
              title: isAr ? 'مشاوير لم تُحتسب للمكافآت' : 'Rides not counted for rewards',
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: snap.hasError
                  ? Text(_errorText(snap.error!))
                  : items.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(isAr ? 'لا توجد مشاوير مشبوهة' : 'No flagged rides'),
                        )
                      : Column(
                          children: [
                            for (final r in items)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${isAr ? 'مشوار' : 'Ride'} ${r.rideNumber.isEmpty ? r.rideId.substring(0, 6) : '#${r.rideNumber}'}'
                                  ' • ${r.reasons.map((e) => fraudReasonLabel(e, isAr)).join('، ')}',
                                ),
                                subtitle: Text([
                                  '${r.distanceKm.toStringAsFixed(2)} km',
                                  _iqd(r.fareAmountIqd, isAr),
                                  if (r.createdAt != null) fmt.format(r.createdAt!),
                                ].join('  •  ')),
                              ),
                          ],
                        ),
            );
          },
        ),
      ],
    );
  }
}
