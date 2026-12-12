import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/widgets/ui/app_ui.dart';
import 'package:hilla_ride/features/shared/widgets/wallet_receipt_sheet.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class DriverWalletScreen extends StatefulWidget {
  const DriverWalletScreen({super.key, required this.driver});

  final DriverProfile driver;

  @override
  State<DriverWalletScreen> createState() => _DriverWalletScreenState();
}

class _DriverWalletScreenState extends State<DriverWalletScreen> {
  static const _fare = FareService();

  String _statusSubtitle({
    required bool blocked,
    required bool low,
    required bool isAr,
  }) {
    if (blocked) {
      return isAr
          ? 'الحالة: محظور — اشحن المحفظة لاستقبال الرحلات'
          : 'Status: Blocked — recharge to receive trips';
    }
    if (low) {
      return isAr ? 'الحالة: رصيد منخفض' : 'Status: Low balance';
    }
    return isAr ? 'الحالة: نشط' : 'Status: Active';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final wallet = context.watch<AppState>().walletService;
    final driverService = context.watch<AppState>().driverService;

    return Scaffold(
      backgroundColor: AppBrandAssets.brandSurface,
      appBar: AppBar(
        title: Text(isAr ? 'المحفظة' : 'Wallet'),
      ),
      body: StreamBuilder<DriverProfile?>(
        stream: driverService.watchDriver(widget.driver.uid),
        builder: (context, driverSnap) {
          final driver = driverSnap.data ?? widget.driver;
          return StreamBuilder<WalletConfig>(
            stream: wallet.watchConfig(),
            builder: (context, configSnap) {
              final config = configSnap.data ?? const WalletConfig();
              final low =
                  driver.walletBalanceIqd <= config.lowBalanceWarningIqd;
              final blocked = driver.walletStatus == 'blocked' ||
                  driver.walletBalanceIqd < config.minBalanceIqd;

              return StreamBuilder<List<WalletWithdrawalRequest>>(
                stream: wallet.watchMyWithdrawalRequests(driver.uid),
                builder: (context, withdrawalSnap) {
                  final withdrawals =
                      withdrawalSnap.data ?? const <WalletWithdrawalRequest>[];

                  return StreamBuilder<List<WalletLedgerEntry>>(
                    stream: wallet.watchLedger(driver.uid),
                    builder: (context, ledgerSnap) {
                      final entries = ledgerSnap.data ?? const [];

                      return ListView(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        children: [
                          AppWalletCard(
                            title: isAr ? 'قابل للسحب' : 'Withdrawable',
                            balanceLabel: _fare.formatIqd(
                              driver.walletBalanceIqd -
                                          driver.walletWelcomeLockedIqd -
                                          driver.walletWithdrawalReservedIqd <
                                      0
                                  ? 0
                                  : driver.walletBalanceIqd -
                                      driver.walletWelcomeLockedIqd -
                                      driver.walletWithdrawalReservedIqd,
                              locale: l10n.localeName,
                            ),
                            subtitle: isAr
                                ? 'رصيد ترويجي غير قابل للسحب: ${_fare.formatIqd(driver.walletWelcomeLockedIqd, locale: l10n.localeName)} — يُستخدم للعمولة فقط'
                                : 'Promotional balance (not withdrawable): ${_fare.formatIqd(driver.walletWelcomeLockedIqd, locale: l10n.localeName)} — commission only',
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppWalletCard(
                            title: isAr ? 'إجمالي المحفظة' : 'Total wallet',
                            balanceLabel: _fare.formatIqd(
                              driver.walletBalanceIqd,
                              locale: l10n.localeName,
                            ),
                            subtitle: _statusSubtitle(
                              blocked: blocked,
                              low: low,
                              isAr: isAr,
                            ),
                            actionLabel:
                                isAr ? 'شحن المحفظة' : 'Recharge wallet',
                            onAction: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => DriverWalletRechargeScreen(
                                    driver: driver,
                                    config: config,
                                  ),
                                ),
                              );
                            },
                          ),
                          if (low || blocked) ...[
                            const SizedBox(height: AppSpacing.md),
                            AppBanner(
                              message: isAr
                                  ? 'رصيد المحفظة منخفض. اشحن عبر سوبر كي لمتابعة استقبال الرحلات.'
                                  : 'Wallet balance is low. Recharge via SuperQi to keep receiving trips.',
                              icon: Icons.warning_amber_rounded,
                              tone: blocked
                                  ? AppBannerTone.danger
                                  : AppBannerTone.warning,
                            ),
                          ],
                          if (config.withdrawalsEnabled) ...[
                            const SizedBox(height: AppSpacing.lg),
                            AppPrimaryButton(
                              label: isAr ? 'طلب سحب' : 'Request withdrawal',
                              icon: Icons.account_balance,
                              onPressed: blocked
                                  ? null
                                  : () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              DriverWalletWithdrawScreen(
                                            driver: driver,
                                            config: config,
                                          ),
                                        ),
                                      );
                                    },
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xl),
                          _WalletSectionTitle(
                            isAr ? 'طلبات السحب' : 'Withdrawal requests',
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _DriverWithdrawalsSection(
                            driverId: driver.uid,
                            isAr: isAr,
                            items: withdrawals,
                          ),
                          const SizedBox(height: AppSpacing.xl),
                          _WalletSectionTitle(isAr ? 'السجل' : 'History'),
                          const SizedBox(height: AppSpacing.sm),
                          if (entries.isEmpty)
                            AppCard(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: AppEmptyState(
                                title: isAr
                                    ? 'لا توجد عمليات بعد'
                                    : 'No ledger entries yet',
                                message: isAr
                                    ? 'ستظهر عمليات الشحن والعمولة هنا'
                                    : 'Recharges and commissions will appear here',
                                icon: Icons.receipt_long_outlined,
                              ),
                            )
                          else
                            ...entries.map(
                              (e) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.sm,
                                ),
                                child: _WalletLedgerTile(
                                  entry: e,
                                  isAr: isAr,
                                  locale: l10n.localeName,
                                ),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            isAr
                                ? 'هذه محفظة داخلية لعمولة الشركة فقط وليست محفظة سوبر كي.'
                                : 'This is an internal Hello Tuk-Tuk wallet for company commission only — not a SuperQi wallet.',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: AppBrandAssets.brandMuted,
                                    ),
                          ),
                        ],
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _WalletSectionTitle extends StatelessWidget {
  const _WalletSectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: AppBrandAssets.brandNavy,
          ),
    );
  }
}

class _WalletLedgerTile extends StatelessWidget {
  const _WalletLedgerTile({
    required this.entry,
    required this.isAr,
    required this.locale,
  });

  final WalletLedgerEntry entry;
  final bool isAr;
  final String locale;

  static const _fare = FareService();

  @override
  Widget build(BuildContext context) {
    final credit = entry.amountIqd >= 0;
    final compensation = entry.referralCompensation;
    final icon = switch (entry.type) {
      WalletLedgerType.commission => Icons.percent,
      WalletLedgerType.recharge => Icons.add_card,
      WalletLedgerType.withdrawal => Icons.account_balance,
      _ => credit ? Icons.arrow_downward : Icons.arrow_upward,
    };

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (credit
                      ? AppBrandAssets.brandSuccess
                      : AppBrandAssets.brandDanger)
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadii.sm),
            ),
            child: Icon(
              icon,
              color: credit
                  ? AppBrandAssets.brandSuccess
                  : AppBrandAssets.brandDanger,
              size: 20,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _ledgerTitle(entry, isAr),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppBrandAssets.brandNavy,
                      ),
                ),
                if (compensation != null)
                  Text(
                    _compensationDetails(context, compensation).join('\n'),
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else if (entry.displayDescription.isNotEmpty ||
                    entry.referenceId.isNotEmpty ||
                    entry.paymentMethod.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (entry.displayDescription.isNotEmpty)
                        entry.displayDescription,
                      if (entry.paymentMethod.isNotEmpty)
                        _paymentMethodLabel(entry.paymentMethod, isAr),
                      if (entry.referenceId.isNotEmpty)
                        '${isAr ? 'مرجع' : 'Ref'}: ${entry.referenceId}',
                      if (entry.completedByName.isNotEmpty)
                        '${isAr ? 'بواسطة' : 'By'}: ${entry.completedByName}',
                    ].join('\n'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppBrandAssets.brandMuted,
                        ),
                  ),
                ],
                if (entry.receiptStoragePath.isNotEmpty)
                  TextButton.icon(
                    onPressed: () =>
                        showWalletReceipt(context, entry.receiptStoragePath),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text(
                      isAr ? 'عرض وتنزيل الإيصال' : 'View and download receipt',
                    ),
                  ),
              ],
            ),
          ),
          Text(
            _formatLedgerAmount(entry.amountIqd, locale),
            style: TextStyle(
              color: credit
                  ? AppBrandAssets.brandSuccess
                  : AppBrandAssets.brandDanger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  List<String> _compensationDetails(
    BuildContext context,
    ReferralCompensationDetails data,
  ) {
    String money(int amount) => _fare.formatIqd(amount, locale: locale);
    final date = entry.createdAt?.toLocal();
    final material = MaterialLocalizations.of(context);
    final status = switch (entry.status) {
      WalletLedgerStatus.posted => isAr ? 'مكتمل' : 'Posted',
      WalletLedgerStatus.pending => isAr ? 'معلق' : 'Pending',
      WalletLedgerStatus.reversed => isAr ? 'معكوس' : 'Reversed',
    };
    return [
      '${isAr ? 'رقم المشوار' : 'Ride ID'}: ${entry.rideId}',
      if (data.originalFareIqd case final amount?)
        '${isAr ? 'الأجرة الأصلية' : 'Original fare'}: ${money(amount)}',
      if (data.customerPaymentIqd case final amount?)
        '${isAr ? 'دفع الزبون' : 'Customer payment'}: ${money(amount)}',
      if (data.discountIqd case final amount?)
        '${isAr ? 'الخصم' : 'Discount'}: ${money(amount)}',
      '${isAr ? 'تعويض الشركة' : 'Company compensation'}: ${money(data.compensationIqd ?? entry.amountIqd)}',
      if (data.commissionIqd case final amount?)
        '${isAr ? 'عمولة الشركة' : 'Platform commission'}: ${money(amount)}',
      if (data.netDriverEarningsIqd case final amount?)
        '${isAr ? 'صافي أرباح السائق' : 'Net driver earnings'}: ${money(amount)}',
      if (date != null)
        '${material.formatMediumDate(date)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
      '${isAr ? 'الحالة' : 'Status'}: $status',
    ];
  }

  String _formatLedgerAmount(int amountIqd, String locale) {
    if (amountIqd < 0) {
      return '-${_fare.formatIqd(-amountIqd, locale: locale)}';
    }
    if (amountIqd > 0) {
      return '+${_fare.formatIqd(amountIqd, locale: locale)}';
    }
    return _fare.formatIqd(0, locale: locale);
  }
}

String _paymentMethodLabel(String method, bool isAr) {
  return switch (method) {
    'zainCash' => isAr ? 'زين كاش' : 'ZainCash',
    'superQi' => isAr ? 'سوبر كي' : 'SuperQi',
    _ => method,
  };
}

String _ledgerTitle(WalletLedgerEntry entry, bool isAr) {
  if (entry.referralCompensation != null) {
    return isAr ? 'تعويض خصم من الشركة' : 'Company-funded discount compensation';
  }
  final ref = entry.referenceId;
  if (ref.startsWith('LOYALTY-COMP')) {
    return isAr ? 'تعويض مشوار مجاني' : 'Free Ride Compensation';
  }
  if (ref.startsWith('REG-BONUS')) {
    return isAr ? 'رصيد ترويجي للتشغيل' : 'Promotional operating credit';
  }
  if (entry.type == WalletLedgerType.competitionReward ||
      entry.note == 'Competition Reward' ||
      entry.description == 'Competition Reward') {
    return isAr ? 'مكافأة مسابقة' : 'Competition Reward';
  }
  return _ledgerTypeLabel(entry.type, isAr);
}

String _ledgerTypeLabel(WalletLedgerType type, bool isAr) {
  return switch (type) {
    WalletLedgerType.recharge => isAr ? 'شحن' : 'Recharge',
    WalletLedgerType.commission => isAr ? 'عمولة' : 'Commission',
    WalletLedgerType.adjustment => isAr ? 'تعديل' : 'Adjustment',
    WalletLedgerType.refund => isAr ? 'استرداد' : 'Refund',
    WalletLedgerType.bonus => isAr ? 'مكافأة' : 'Bonus',
    WalletLedgerType.penalty => isAr ? 'غرامة' : 'Penalty',
    WalletLedgerType.reward => isAr ? 'حافز / مكافأة' : 'Reward',
    WalletLedgerType.withdrawal => isAr ? 'سحب' : 'Withdrawal',
    WalletLedgerType.competitionReward => isAr ? 'مكافأة مسابقة' : 'Competition Reward',
  };
}

String _withdrawalStatusLabel(WalletWithdrawalStatus status, bool isAr) {
  return switch (status) {
    WalletWithdrawalStatus.pending => isAr ? 'قيد الانتظار' : 'Pending',
    WalletWithdrawalStatus.approved => isAr ? 'موافق عليه' : 'Approved',
    WalletWithdrawalStatus.processing => isAr ? 'قيد التحويل' : 'Processing',
    WalletWithdrawalStatus.completed => isAr ? 'مكتمل' : 'Completed',
    WalletWithdrawalStatus.rejected => isAr ? 'مرفوض' : 'Rejected',
    WalletWithdrawalStatus.cancelled => isAr ? 'ملغى' : 'Cancelled',
  };
}

class _DriverWithdrawalsSection extends StatelessWidget {
  const _DriverWithdrawalsSection({
    required this.driverId,
    required this.isAr,
    required this.items,
  });

  final String driverId;
  final bool isAr;
  final List<WalletWithdrawalRequest> items;

  @override
  Widget build(BuildContext context) {
    final wallet = context.watch<AppState>().walletService;
    const fare = FareService();

    if (items.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: AppEmptyState(
          title: isAr ? 'لا طلبات سحب' : 'No withdrawals yet',
          message: isAr
              ? 'اطلب سحبًا إلى بطاقة ماستركارد من الزر أعلاه'
              : 'Request a Mastercard withdrawal using the button above',
          icon: Icons.account_balance_outlined,
        ),
      );
    }

    return Column(
      children: [
        for (final req in items) ...[
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        fare.formatIqd(req.amountIqd),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(_withdrawalStatusLabel(req.status, isAr)),
                  ],
                ),
                Text('**** ${req.cardLast4} • ${req.cardholderName}'),
                if (req.method.isNotEmpty)
                  Text(_paymentMethodLabel(req.method, isAr)),
                if (req.referenceId.isNotEmpty)
                  Text('${isAr ? 'مرجع' : 'Ref'}: ${req.referenceId}'),
                if (req.completedByName.isNotEmpty)
                  Text('${isAr ? 'بواسطة' : 'By'}: ${req.completedByName}'),
                if (req.receiptStoragePath.isNotEmpty)
                  TextButton.icon(
                    onPressed: () =>
                        showWalletReceipt(context, req.receiptStoragePath),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text(
                      isAr ? 'عرض وتنزيل الإيصال' : 'View and download receipt',
                    ),
                  ),
                if (req.rejectionReason.isNotEmpty)
                  Text(
                    req.rejectionReason,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (req.status == WalletWithdrawalStatus.pending) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () async {
                      try {
                        await wallet.cancelWithdrawalRequest(req.id);
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('$e')),
                        );
                      }
                    },
                    child: Text(isAr ? 'إلغاء الطلب' : 'Cancel request'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

int _withdrawable(DriverProfile driver) {
  final value = driver.walletBalanceIqd -
      driver.walletWelcomeLockedIqd -
      driver.walletWithdrawalReservedIqd;
  return value < 0 ? 0 : value;
}

class DriverWalletWithdrawScreen extends StatefulWidget {
  const DriverWalletWithdrawScreen({
    super.key,
    required this.driver,
    required this.config,
  });

  final DriverProfile driver;
  final WalletConfig config;

  @override
  State<DriverWalletWithdrawScreen> createState() =>
      _DriverWalletWithdrawScreenState();
}

class _DriverWalletWithdrawScreenState extends State<DriverWalletWithdrawScreen> {
  final _amountCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();
  var _busy = false;
  String _method = 'superQi';
  static const _fare = FareService();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _nameCtrl.dispose();
    _accountCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    final name = _nameCtrl.text.trim();
    final account = _accountCtrl.text.trim();
    final available = _withdrawable(widget.driver);
    final method = widget.config.method(_method);
    if (amount > available) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'المبلغ أكبر من الرصيد القابل للسحب'
                : 'Amount is above the withdrawable balance',
          ),
        ),
      );
      return;
    }
    if (!method.withdrawalEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'طريقة السحب غير مفعلة' : 'This withdrawal method is off',
          ),
        ),
      );
      return;
    }
    final minAmount = widget.config.minWithdrawalIqd > method.minAmountIqd
        ? widget.config.minWithdrawalIqd
        : method.minAmountIqd;
    if (amount < minAmount) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'الحد الأدنى $minAmount د.ع'
                : 'Minimum is $minAmount IQD',
          ),
        ),
      );
      return;
    }
    if (name.length < 2 || account.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'أدخل اسم صاحب الحساب ورقم الحساب'
                : 'Enter the account name and number',
          ),
        ),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final result =
          await context.read<AppState>().walletService.submitWithdrawalRequest(
                amountIqd: amount,
                method: _method,
                destinationName: name,
                destinationAccount: account,
              );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم إرسال طلب السحب ${result.referenceId}'
                : 'Withdrawal submitted ${result.referenceId}',
          ),
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'طلب سحب' : 'Withdraw'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text(
            isAr
                ? 'القابل للسحب: ${_fare.formatIqd(_withdrawable(widget.driver))}'
                : 'Withdrawable: ${_fare.formatIqd(_withdrawable(widget.driver))}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<String>(
            // ignore: deprecated_member_use
            value: widget.config.enabledWithdrawals.any((e) => e.$1 == _method)
                ? _method
                : null,
            decoration: InputDecoration(
              labelText: isAr ? 'طريقة السحب' : 'Withdrawal method',
            ),
            items: [
              for (final entry in widget.config.enabledWithdrawals)
                DropdownMenuItem(
                  value: entry.$1,
                  child: Text(entry.$1 == 'zainCash' ? 'ZainCash' : 'SuperQi'),
                ),
            ],
            onChanged: widget.config.enabledWithdrawals.isEmpty
                ? null
                : (value) => setState(() => _method = value ?? _method),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _amountCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
              helperText: isAr
                  ? 'الحد الأدنى ${widget.config.minWithdrawalIqd}'
                  : 'Minimum ${widget.config.minWithdrawalIqd}',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: isAr ? 'اسم صاحب الحساب' : 'Account holder name',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _accountCtrl,
            decoration: InputDecoration(
              labelText: isAr ? 'رقم الحساب' : 'Account number',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppPrimaryButton(
            label: isAr ? 'إرسال الطلب' : 'Submit request',
            icon: Icons.send,
            onPressed: _busy ? null : _submit,
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.md),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

class DriverWalletRechargeScreen extends StatefulWidget {
  const DriverWalletRechargeScreen({
    super.key,
    required this.driver,
    required this.config,
  });

  final DriverProfile driver;
  final WalletConfig config;

  @override
  State<DriverWalletRechargeScreen> createState() =>
      _DriverWalletRechargeScreenState();
}

class _DriverWalletRechargeScreenState extends State<DriverWalletRechargeScreen> {
  final _amountCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  Uint8List? _screenshotBytes;
  var _submitting = false;
  WalletRechargeMethod _method = WalletRechargeMethod.superQi;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickScreenshot() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() => _screenshotBytes = bytes);
  }

  Future<void> _sendReceiptWhatsApp() async {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final digits = widget.config.managerWhatsappDigits;
    if (digits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'لم يُضبط رقم واتساب الإدارة بعد'
                : 'Manager WhatsApp number is not set yet',
          ),
        ),
      );
      return;
    }
    final amount = _amountCtrl.text.trim();
    final ref = _refCtrl.text.trim();
    final driver = widget.driver;
    final message = isAr
        ? 'شحن محفظة Hello Tuk-Tuk\n'
            'السائق: ${driver.name}\n'
            'الهاتف: ${driver.phone}\n'
            'المبلغ: ${amount.isEmpty ? '—' : amount} د.ع\n'
            'الطريقة: ${_method.value}\n'
            'المرجع: ${ref.isEmpty ? '—' : ref}\n'
            'أرفق صورة إيصال الدفع في هذه المحادثة.'
        : 'Hello Tuk-Tuk wallet recharge\n'
            'Driver: ${driver.name}\n'
            'Phone: ${driver.phone}\n'
            'Amount: ${amount.isEmpty ? '—' : amount} IQD\n'
            'Method: ${_method.value}\n'
            'Ref: ${ref.isEmpty ? '—' : ref}\n'
            'Please attach the payment receipt screenshot here.';
    final uri = Uri.parse(
      'https://wa.me/$digits?text=${Uri.encodeComponent(message)}',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'تعذر فتح واتساب' : 'Could not open WhatsApp',
          ),
        ),
      );
    }
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final amount = int.tryParse(_amountCtrl.text.trim()) ?? 0;
    final method = widget.config.method(_method.value);
    if (!method.depositEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'طريقة الشحن غير مفعلة' : 'This deposit method is off',
          ),
        ),
      );
      return;
    }
    if (amount < method.minAmountIqd ||
        (method.maxAmountIqd > 0 && amount > method.maxAmountIqd)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'المبلغ خارج الحد المسموح'
                : 'Amount is outside the allowed range',
          ),
        ),
      );
      return;
    }
    if (_refCtrl.text.trim().length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'أدخل رقم مرجع التحويل' : 'Enter the payment reference',
          ),
        ),
      );
      return;
    }
    if (_screenshotBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr ? 'أرفق صورة إيصال الدفع' : 'Attach a payment screenshot',
          ),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final wallet = context.read<AppState>().walletService;
      final url = await wallet.uploadRechargeScreenshot(
        driverId: widget.driver.uid,
        bytes: _screenshotBytes!,
      );
      await wallet.submitRechargeRequest(
        amountIqd: amount,
        method: _method,
        screenshotUrl: url,
        referenceNumber: _refCtrl.text,
        notes: _notesCtrl.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAr
                ? 'تم إرسال الطلب — بانتظار التحقق'
                : 'Request submitted — pending verification',
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final config = widget.config;

    return Scaffold(
      backgroundColor: AppBrandAssets.brandSurface,
      appBar: AppBar(title: Text(isAr ? 'شحن المحفظة' : 'Wallet deposit')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.method(_method.value).accountName.isEmpty
                      ? config.companySuperQiName
                      : config.method(_method.value).accountName,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppBrandAssets.brandNavy,
                      ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SelectableText(
                  config.method(_method.value).accountNumber.isEmpty
                      ? (isAr
                          ? 'لم يُضبط رقم الحساب بعد — تواصل مع الإدارة'
                          : 'Account number not set yet — contact admin')
                      : config.method(_method.value).accountNumber,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppBrandAssets.brandTealDark,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  config.instructionsForLocale(l10n.localeName),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppBrandAssets.brandMuted,
                      ),
                ),
                if (config.managerWhatsappDigits.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    isAr ? 'واتساب استلام الإيصال' : 'Send receipt on WhatsApp',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppBrandAssets.brandNavy,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  SelectableText(
                    config.managerWhatsappNumber,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppBrandAssets.brandTealDark,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppPrimaryButton(
                    label: isAr
                        ? 'فتح واتساب وإرسال الإيصال'
                        : 'Open WhatsApp & send receipt',
                    icon: Icons.chat,
                    onPressed: _sendReceiptWhatsApp,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    isAr
                        ? 'أرفق صورة الإيصال داخل واتساب بعد فتح المحادثة.'
                        : 'Attach the receipt photo inside WhatsApp after the chat opens.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppBrandAssets.brandMuted,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<WalletRechargeMethod>(
                  // ignore: deprecated_member_use
                  value: config.enabledDeposits.any(
                    (e) =>
                        (e.$1 == 'zainCash'
                            ? WalletRechargeMethod.zainCash
                            : WalletRechargeMethod.superQi) ==
                        _method,
                  )
                      ? _method
                      : null,
                  decoration: InputDecoration(
                    labelText: isAr ? 'طريقة الدفع' : 'Payment method',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                  ),
                  items: [
                    for (final entry in config.enabledDeposits)
                      DropdownMenuItem(
                        value: entry.$1 == 'zainCash'
                            ? WalletRechargeMethod.zainCash
                            : WalletRechargeMethod.superQi,
                        child: Text(entry.$1 == 'zainCash' ? 'ZainCash' : 'SuperQi'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _method = v ?? _method),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isAr ? 'المبلغ (د.ع)' : 'Amount (IQD)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _refCtrl,
                  decoration: InputDecoration(
                    labelText: isAr
                        ? 'رقم مرجع التحويل'
                        : 'Payment reference',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText:
                        isAr ? 'ملاحظات (اختياري)' : 'Notes (optional)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppSecondaryButton(
                  label: _screenshotBytes == null
                      ? (isAr
                          ? 'إرفاق صورة الإيصال'
                          : 'Attach receipt screenshot')
                      : (isAr ? 'تم اختيار الصورة' : 'Screenshot selected'),
                  icon: Icons.image_outlined,
                  onPressed: _submitting ? null : _pickScreenshot,
                ),
                if (_screenshotBytes != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    child: Image.memory(
                      _screenshotBytes!,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppPrimaryButton(
            label: isAr
                ? 'أتممت الدفع — إرسال للمراجعة'
                : 'I completed payment — submit',
            icon: Icons.send_rounded,
            isLoading: _submitting,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}
