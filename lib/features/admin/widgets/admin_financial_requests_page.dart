import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/features/shared/widgets/wallet_receipt_sheet.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class AdminFinancialRequestsPage extends StatelessWidget {
  const AdminFinancialRequestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final wallet = context.read<AppState>().walletService;
    return StreamBuilder<WalletConfig>(
      stream: wallet.watchConfig(),
      builder: (context, configSnap) {
        final config = configSnap.data ?? const WalletConfig();
        return StreamBuilder<List<WalletRechargeRequest>>(
          stream: wallet.watchRecentRechargeRequests(limit: 500),
          builder: (context, rechargeSnap) {
            return StreamBuilder<List<WalletWithdrawalRequest>>(
              stream: wallet.watchRecentWithdrawalRequests(limit: 500),
              builder: (context, withdrawalSnap) {
                return _FinancialBody(
                  config: config,
                  recharges: rechargeSnap.data ?? const [],
                  withdrawals: withdrawalSnap.data ?? const [],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _FinancialBody extends StatefulWidget {
  const _FinancialBody({
    required this.config,
    required this.recharges,
    required this.withdrawals,
  });

  final WalletConfig config;
  final List<WalletRechargeRequest> recharges;
  final List<WalletWithdrawalRequest> withdrawals;

  @override
  State<_FinancialBody> createState() => _FinancialBodyState();
}

class _FinancialBodyState extends State<_FinancialBody> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;
  var _busyId = '';

  static const _filterFields = [
    AdminFilterField.province,
    AdminFilterField.district,
    AdminFilterField.subDistrict,
    AdminFilterField.serviceArea,
    AdminFilterField.paymentMethod,
    AdminFilterField.requestStatus,
    AdminFilterField.dateRange,
    AdminFilterField.driverName,
    AdminFilterField.driverPhone,
    AdminFilterField.search,
  ];

  String _provinceId(String stored, String districtId) {
    if (stored.isNotEmpty) return stored;
    return ServiceAreaCatalog.instance.provinceIdForDistrict(districtId) ?? '';
  }

  Future<String?> _askReason(bool isAr) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'سبب الرفض' : 'Rejection reason'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: isAr ? 'اكتب السبب للسائق' : 'Tell the driver why',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: Text(isAr ? 'رفض' : 'Reject'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return reason;
  }

  Future<void> _run(String id, Future<void> Function() action) async {
    setState(() => _busyId = id);
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context)!.localeName.startsWith('ar');
    final pendingDeposits =
        widget.recharges.where((r) => r.status == WalletRechargeStatus.pending).length;
    final pendingWithdrawals = widget.withdrawals
        .where((r) => r.status == WalletWithdrawalStatus.pending)
        .length;
    final completed = widget.recharges
            .where((r) => r.status == WalletRechargeStatus.approved)
            .length +
        widget.withdrawals
            .where((r) => r.status == WalletWithdrawalStatus.completed)
            .length;

    final cards = <_RequestCard>[
      for (final request in widget.recharges)
        if (_filters.matchesFinance(
          provinceId: _provinceId(request.provinceId, request.districtId),
          districtId: request.districtId,
          subDistrictId: request.subDistrictId,
          method: request.method.value,
          status: request.status.value,
          driverName: request.driverName,
          phone: request.driverPhone,
          createdAt: request.createdAt,
          reference: request.referenceNumber,
        ))
          _RequestCard.deposit(request),
      for (final request in widget.withdrawals)
        if (_filters.matchesFinance(
          provinceId: _provinceId(request.provinceId, request.districtId),
          districtId: request.districtId,
          subDistrictId: request.subDistrictId,
          method: request.method,
          status: request.status.value,
          driverName: request.driverName,
          phone: request.driverPhone,
          createdAt: request.createdAt,
          reference: request.referenceId,
        ))
          _RequestCard.withdrawal(request),
    ]..sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));

    final visible = cards;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          isAr ? 'الطلبات المالية' : 'Financial requests',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          isAr
              ? 'الشحن يُضاف بعد التحقق. السحب يُحجز فوراً ويُخصم بعد تأكيد التحويل.'
              : 'Deposits are credited after verification. Withdrawals are reserved immediately and deducted only after the transfer is confirmed.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: const Color(0xFF6B7280),
              ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _Counter(
              label: isAr ? 'المكتملة' : 'Completed',
              value: completed,
              color: const Color(0xFF0E8C7B),
            ),
            _Counter(
              label: isAr ? 'طلبات السحب' : 'Withdrawals',
              value: pendingWithdrawals,
              color: const Color(0xFFD97706),
            ),
            _Counter(
              label: isAr ? 'طلبات الشحن' : 'Deposits',
              value: pendingDeposits,
              color: const Color(0xFFD97706),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _MethodCard(
          title: 'SuperQi – سوبر كي',
          settings: widget.config.superQi,
          config: widget.config,
          isSuperQi: true,
          isAr: isAr,
        ),
        const SizedBox(height: 12),
        _MethodCard(
          title: 'ZainCash – زين كاش',
          settings: widget.config.zainCash,
          config: widget.config,
          isSuperQi: false,
          isAr: isAr,
        ),
        const SizedBox(height: 16),
        AdminFilterBar(
          value: _filters,
          margin: EdgeInsets.zero,
          hintText: isAr ? 'المرجع' : 'Reference',
          fields: _filterFields,
          onChanged: (value) => setState(() => _filters = value),
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(isAr ? 'لا توجد طلبات في هذا التصفية' : 'No requests in this filter'),
          ),
        for (final card in visible)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _Badge(text: card.badge(isAr)),
                      const Spacer(),
                      Text(
                        card.driverName,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    card.subtitle(isAr),
                    textAlign: TextAlign.end,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${card.amountIqd} د.ع',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
                  ),
                  if (card.detail.isNotEmpty)
                    Text(card.detail, textAlign: TextAlign.end),
                  if (card.receiptUrl.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse(card.receiptUrl)),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(isAr ? 'تفاصيل الطلب وإثبات التحويل' : 'Request and receipt'),
                      ),
                    ),
                  if (card.receiptStoragePath.isNotEmpty)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () =>
                            showWalletReceipt(context, card.receiptStoragePath),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(isAr ? 'إيصال التحويل' : 'Transfer receipt'),
                      ),
                    ),
                  if (card.canReview)
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busyId == card.id
                                ? null
                                : () async {
                                    final reason = await _askReason(isAr);
                                    if (reason == null || reason.isEmpty || !mounted) return;
                                    await _run(card.id, () => card.reject(context, reason));
                                  },
                            child: Text(
                              isAr ? 'رفض' : 'Reject',
                              style: const TextStyle(color: Color(0xFFB91C1C)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0E8C7B),
                            ),
                            onPressed: _busyId == card.id
                                ? null
                                : () => _run(card.id, () => card.approve(context)),
                            child: Text(isAr ? 'موافقة' : 'Approve'),
                          ),
                        ),
                      ],
                    ),
                  if (card.canComplete)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0E8C7B),
                        ),
                        onPressed: _busyId == card.id
                            ? null
                            : () => _run(card.id, () => card.complete(context)),
                        child: Text(isAr ? 'تأكيد التحويل' : 'Confirm transfer'),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.label, required this.value, required this.color});

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF6B7280))),
          Text(
            '$value',
            style: TextStyle(color: color, fontSize: 28, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text, style: const TextStyle(color: Color(0xFFC2410C), fontSize: 12)),
    );
  }
}

class _MethodCard extends StatefulWidget {
  const _MethodCard({
    required this.title,
    required this.settings,
    required this.config,
    required this.isSuperQi,
    required this.isAr,
  });

  final String title;
  final PaymentMethodSettings settings;
  final WalletConfig config;
  final bool isSuperQi;
  final bool isAr;

  @override
  State<_MethodCard> createState() => _MethodCardState();
}

class _MethodCardState extends State<_MethodCard> {
  late final TextEditingController _number;
  late final TextEditingController _name;
  late final TextEditingController _instructions;
  late final TextEditingController _min;
  late final TextEditingController _max;
  late bool _deposit;
  late bool _withdrawal;
  var _saving = false;
  var _loadedKey = '';

  @override
  void initState() {
    super.initState();
    _number = TextEditingController();
    _name = TextEditingController();
    _instructions = TextEditingController();
    _min = TextEditingController();
    _max = TextEditingController();
    _apply(widget.settings);
  }

  void _apply(PaymentMethodSettings settings) {
    _number.text = settings.accountNumber;
    _name.text = settings.accountName;
    _instructions.text = widget.isAr ? settings.instructionsAr : settings.instructionsEn;
    _min.text = '${settings.minAmountIqd}';
    _max.text = settings.maxAmountIqd > 0 ? '${settings.maxAmountIqd}' : '';
    _deposit = settings.depositEnabled;
    _withdrawal = settings.withdrawalEnabled;
    _loadedKey = '${settings.accountNumber}|${settings.depositEnabled}|${settings.withdrawalEnabled}';
  }

  @override
  void didUpdateWidget(covariant _MethodCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = '${widget.settings.accountNumber}|${widget.settings.depositEnabled}|${widget.settings.withdrawalEnabled}';
    if (next != _loadedKey && !_saving) _apply(widget.settings);
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _instructions.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  PaymentMethodSettings _edited() {
    return widget.settings.copyWith(
      depositEnabled: _deposit,
      withdrawalEnabled: _withdrawal,
      accountNumber: _number.text.trim(),
      accountName: _name.text.trim(),
      instructionsAr: widget.isAr ? _instructions.text.trim() : widget.settings.instructionsAr,
      instructionsEn: widget.isAr ? widget.settings.instructionsEn : _instructions.text.trim(),
      minAmountIqd: int.tryParse(_min.text.trim()) ?? 1000,
      maxAmountIqd: int.tryParse(_max.text.trim()) ?? 0,
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final edited = _edited();
      final next = widget.isSuperQi
          ? widget.config.copyWith(superQi: edited)
          : widget.config.copyWith(zainCash: edited);
      await context.read<AppState>().walletService.saveConfig(next);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.isAr ? 'تم حفظ طريقة الدفع' : 'Payment method saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'تفعيل شحن الرصيد' : 'Enable deposits'),
              value: _deposit,
              onChanged: (value) => setState(() => _deposit = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'تفعيل سحب الرصيد' : 'Enable withdrawals'),
              value: _withdrawal,
              onChanged: (value) => setState(() => _withdrawal = value),
            ),
            TextField(
              controller: _number,
              decoration: InputDecoration(
                labelText: isAr ? 'رقم حساب التحويل' : 'Transfer account number',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: isAr ? 'اسم صاحب الحساب' : 'Account holder name',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _instructions,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: isAr ? 'تعليمات الدفع' : 'Payment instructions',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _min,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الحد الأدنى' : 'Minimum',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الحد الأعلى' : 'Maximum',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(isAr ? 'حفظ' : 'Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestCard {
  _RequestCard({
    required this.id,
    required this.driverName,
    required this.amountIqd,
    required this.statusKey,
    required this.createdAt,
    required this.detail,
    required this.receiptUrl,
    this.receiptStoragePath = '',
    required this.canReview,
    required this.canComplete,
    required this.badge,
    required this.subtitle,
    required this.approve,
    required this.reject,
    required this.complete,
  });

  final String id;
  final String driverName;
  final int amountIqd;
  final String statusKey;
  final DateTime? createdAt;
  final String detail;
  final String receiptUrl;
  final String receiptStoragePath;
  final bool canReview;
  final bool canComplete;
  final String Function(bool isAr) badge;
  final String Function(bool isAr) subtitle;
  final Future<void> Function(BuildContext context) approve;
  final Future<void> Function(BuildContext context, String reason) reject;
  final Future<void> Function(BuildContext context) complete;

  factory _RequestCard.deposit(WalletRechargeRequest request) {
    final pending = request.status == WalletRechargeStatus.pending;
    return _RequestCard(
      id: request.id,
      driverName: request.driverName.isEmpty ? request.driverId : request.driverName,
      amountIqd: request.amountIqd,
      statusKey: request.status == WalletRechargeStatus.approved
          ? 'completed'
          : request.status.value,
      createdAt: request.createdAt,
      detail: request.referenceNumber,
      receiptUrl: request.screenshotUrl,
      canReview: pending,
      canComplete: false,
      badge: (isAr) => pending
          ? (isAr ? 'بانتظار المراجعة' : 'Pending review')
          : request.status.value,
      subtitle: (isAr) => isAr
          ? 'طلب شحن • ${request.method == WalletRechargeMethod.zainCash ? 'زين كاش' : 'سوبر كي'}'
          : 'Deposit • ${request.method == WalletRechargeMethod.zainCash ? 'ZainCash' : 'SuperQi'}',
      approve: (context) => context.read<AppState>().walletService.reviewRechargeRequest(
            requestId: request.id,
            approve: true,
          ),
      reject: (context, reason) => context.read<AppState>().walletService.reviewRechargeRequest(
            requestId: request.id,
            approve: false,
            rejectionReason: reason,
          ),
      complete: (_) async {},
    );
  }

  factory _RequestCard.withdrawal(WalletWithdrawalRequest request) {
    final pending = request.status == WalletWithdrawalStatus.pending;
    final approved = request.status == WalletWithdrawalStatus.approved ||
        request.status == WalletWithdrawalStatus.processing;
    final method = request.method == 'zainCash' ? 'زين كاش' : 'سوبر كي';
    return _RequestCard(
      id: request.id,
      driverName: request.driverName.isEmpty ? request.driverId : request.driverName,
      amountIqd: request.amountIqd,
      statusKey: request.status == WalletWithdrawalStatus.completed
          ? 'completed'
          : request.status == WalletWithdrawalStatus.cancelled
              ? 'rejected'
              : request.status.value,
      createdAt: request.createdAt,
      detail: [
        request.destinationName,
        request.destinationAccount,
        request.referenceId,
      ].where((part) => part.trim().isNotEmpty).join(' • '),
      receiptUrl: '',
      canReview: pending,
      canComplete: approved,
      badge: (isAr) => pending
          ? (isAr ? 'بانتظار المراجعة' : 'Pending review')
          : request.status.value,
      subtitle: (isAr) => isAr ? 'طلب سحب • $method' : 'Withdrawal • ${request.method}',
      approve: (context) => context.read<AppState>().walletService.reviewWithdrawalRequest(
            requestId: request.id,
            action: 'approve',
          ),
      reject: (context, reason) => context.read<AppState>().walletService.reviewWithdrawalRequest(
            requestId: request.id,
            action: 'reject',
            rejectionReason: reason,
          ),
      receiptStoragePath: request.receiptStoragePath,
      complete: (context) async {
        await completeWithdrawalWithReceipt(
          context,
          requestId: request.id,
          driverId: request.driverId,
        );
      },
    );
  }
}
