import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

class AdminDriverWalletScreen extends StatefulWidget {
  const AdminDriverWalletScreen({
    super.key,
    required this.driverId,
    this.driverName = '',
    this.driverPhone = '',
  });

  final String driverId;
  final String driverName;
  final String driverPhone;

  @override
  State<AdminDriverWalletScreen> createState() =>
      _AdminDriverWalletScreenState();
}

class _AdminDriverWalletScreenState extends State<AdminDriverWalletScreen> {
  static const _fare = FareService();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _ledgerTypeLabel(WalletLedgerEntry e, bool isAr) {
    if (e.referralCompensation != null) {
      return isAr ? 'تعويض خصم من الشركة' : 'Company-funded discount compensation';
    }
    if (e.isAdminManualTopUp) {
      return isAr ? 'شحن إداري' : 'Admin credit';
    }
    if (e.isDriverPayment) {
      return isAr ? 'دفع سائق' : 'Driver payment';
    }
    return switch (e.type) {
      WalletLedgerType.recharge => isAr ? 'شحن' : 'Recharge',
      WalletLedgerType.commission => isAr ? 'عمولة' : 'Commission',
      WalletLedgerType.adjustment => isAr ? 'تعديل' : 'Adjustment',
      WalletLedgerType.refund => isAr ? 'استرداد' : 'Refund',
      WalletLedgerType.bonus => isAr ? 'مكافأة' : 'Bonus',
      WalletLedgerType.penalty => isAr ? 'غرامة' : 'Penalty',
      WalletLedgerType.reward => isAr ? 'حافز / مكافأة' : 'Reward',
      WalletLedgerType.withdrawal => isAr ? 'سحب' : 'Withdrawal',
      WalletLedgerType.competitionReward =>
        isAr ? 'مكافأة مسابقة' : 'Competition Reward',
    };
  }

  Future<void> _confirmAndTopUp(bool isAr, int currentBalance) async {
    final amount = int.tryParse(_amountCtrl.text.trim().replaceAll(',', '')) ?? 0;
    final note = _noteCtrl.text.trim();
    if (amount <= 0 || note.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'أدخل مبلغاً موجباً وسبب الشحن'
                : 'Enter a positive amount and a reason',
          ),
        ),
      );
      return;
    }
    final newBalance = currentBalance + amount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'تأكيد الشحن الإداري' : 'Confirm admin top-up'),
        content: Text(
          isAr
              ? 'إضافة ${ _fare.formatIqd(amount, locale: 'ar') } لمحفظة السائق؟\n'
                  'الرصيد السابق: ${_fare.formatIqd(currentBalance, locale: 'ar')}\n'
                  'الرصيد الجديد: ${_fare.formatIqd(newBalance, locale: 'ar')}\n'
                  'السبب: $note\n\n'
                  'هذا شحن إداري وليس دفعة من السائق.'
              : 'Add ${_fare.formatIqd(amount, locale: 'en')} to this driver wallet?\n'
                  'Previous balance: ${_fare.formatIqd(currentBalance, locale: 'en')}\n'
                  'New balance: ${_fare.formatIqd(newBalance, locale: 'en')}\n'
                  'Reason: $note\n\n'
                  'This is an administrative credit, not a driver payment.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'تأكيد' : 'Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final idempotencyKey = const Uuid().v4();
    try {
      final result = await context.read<AppState>().walletService.adjustWallet(
            driverId: widget.driverId,
            amountIqd: amount,
            note: note,
            idempotencyKey: idempotencyKey,
          );
      if (!mounted) return;
      _amountCtrl.clear();
      _noteCtrl.clear();
      final before = (result['balanceBeforeIqd'] as num?)?.toInt();
      final after = (result['balanceAfterIqd'] as num?)?.toInt();
      final duplicate = result['duplicate'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            duplicate
                ? (isAr
                    ? 'تم تجاهل عملية مكررة'
                    : 'Duplicate top-up ignored')
                : (isAr
                    ? 'تم الشحن الإداري'
                        '${before != null && after != null ? ' ($before → $after)' : ''}'
                    : 'Admin credit applied'
                        '${before != null && after != null ? ' ($before → $after)' : ''}'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final title = widget.driverName.isNotEmpty
        ? widget.driverName
        : (isAr ? 'محفظة السائق' : 'Driver wallet');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: StreamBuilder<DriverProfile?>(
        stream:
            context.read<AppState>().driverService.watchDriver(widget.driverId),
        builder: (context, driverSnap) {
          final driver = driverSnap.data;
          final balance = driver?.walletBalanceIqd ?? 0;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.driverName.isNotEmpty
                            ? widget.driverName
                            : widget.driverId,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (widget.driverPhone.isNotEmpty)
                        Text(widget.driverPhone),
                      Text(
                        widget.driverId,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isAr ? 'الرصيد الحالي' : 'Current balance',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        _fare.formatIqd(balance, locale: l10n.localeName),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                              color: const Color(0xFF0F766E),
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        () {
                          final bal = driver?.walletBalanceIqd ?? 0;
                          final status = driver?.walletStatus ?? '';
                          if (status == 'blocked' || bal <= 0) {
                            return isAr
                                ? 'الحالة: موقوف عن الطلبات (رصيد غير كافٍ)'
                                : 'Status: Ride requests suspended (insufficient balance)';
                          }
                          if (status == 'low') {
                            return isAr
                                ? 'الحالة: رصيد منخفض'
                                : 'Status: Low balance';
                          }
                          return isAr
                              ? 'الحالة: رصيد طبيعي'
                              : 'Status: Normal balance';
                        }(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isAr ? 'شحن إداري يدوي' : 'Manual administrative top-up',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                isAr
                    ? 'إضافة رصيد بدون دفع من السائق. يتطلب تأكيداً ويُسجَّل في سجل التدقيق.'
                    : 'Credit any amount without a driver payment. Requires confirmation and writes a full audit entry.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                decoration: InputDecoration(
                  labelText: isAr ? 'السبب (مطلوب)' : 'Reason (required)',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy ? null : () => _confirmAndTopUp(isAr, balance),
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isAr ? 'شحن بعد التأكيد' : 'Top up with confirmation'),
              ),
              const SizedBox(height: 24),
              Text(
                isAr ? 'سجل المحفظة الكامل' : 'Complete wallet ledger',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              StreamBuilder<List<WalletLedgerEntry>>(
                stream: context
                    .read<AppState>()
                    .walletService
                    .watchLedger(widget.driverId, limit: 200),
                builder: (context, snap) {
                  final entries = snap.data ?? const [];
                  if (snap.connectionState == ConnectionState.waiting &&
                      !snap.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (entries.isEmpty) {
                    return Text(
                      isAr ? 'لا توجد عمليات بعد' : 'No ledger entries yet',
                    );
                  }
                  return Column(
                    children: [
                      for (final e in entries) ...[
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            e.amountIqd >= 0
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                            color: e.amountIqd >= 0 ? Colors.green : Colors.red,
                          ),
                          title: Text(_ledgerTypeLabel(e, isAr)),
                          subtitle: Text(
                            [
                              if (e.displayDescription.isNotEmpty)
                                e.displayDescription,
                              if (e.completedByName.isNotEmpty)
                                '${isAr ? 'بواسطة' : 'By'}: ${e.completedByName}',
                              if (e.createdBy.isNotEmpty &&
                                  e.completedByName.isEmpty)
                                '${isAr ? 'المسؤول' : 'Admin'}: ${e.createdBy}',
                              if (e.referenceId.isNotEmpty)
                                '${isAr ? 'مرجع' : 'Ref'}: ${e.referenceId}',
                              if (e.createdAt != null)
                                e.createdAt!
                                    .toLocal()
                                    .toString()
                                    .substring(0, 16),
                              if (e.balanceBeforeIqd != null)
                                '${isAr ? 'قبل' : 'Before'}: ${_fare.formatIqd(e.balanceBeforeIqd!, locale: l10n.localeName)}',
                              '${isAr ? 'بعد' : 'After'}: ${_fare.formatIqd(e.balanceAfterIqd, locale: l10n.localeName)}',
                            ].join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: Text(
                            '${e.amountIqd >= 0 ? '+' : ''}${_fare.formatIqd(e.amountIqd, locale: l10n.localeName)}',
                            style: TextStyle(
                              color:
                                  e.amountIqd >= 0 ? Colors.green : Colors.red,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
