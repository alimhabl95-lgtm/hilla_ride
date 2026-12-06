import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/wallet_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/fare_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/features/admin/screens/admin_driver_wallet_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/features/shared/widgets/wallet_receipt_sheet.dart';
import 'package:provider/provider.dart';

class AdminWalletWithdrawalsTab extends StatefulWidget {
  const AdminWalletWithdrawalsTab({
    super.key,
    required this.fare,
    required this.isAr,
  });

  final FareService fare;
  final bool isAr;

  @override
  State<AdminWalletWithdrawalsTab> createState() =>
      _AdminWalletWithdrawalsTabState();
}

class _AdminWalletWithdrawalsTabState extends State<AdminWalletWithdrawalsTab> {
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

  String _statusLabel(WalletWithdrawalStatus status) {
    final isAr = widget.isAr;
    return switch (status) {
      WalletWithdrawalStatus.pending => isAr ? 'قيد الانتظار' : 'Pending',
      WalletWithdrawalStatus.approved => isAr ? 'موافق عليه' : 'Approved',
      WalletWithdrawalStatus.processing => isAr ? 'قيد التحويل' : 'Processing',
      WalletWithdrawalStatus.completed => isAr ? 'مكتمل' : 'Completed',
      WalletWithdrawalStatus.rejected => isAr ? 'مرفوض' : 'Rejected',
      WalletWithdrawalStatus.cancelled => isAr ? 'ملغى' : 'Cancelled',
    };
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    required String requestId,
  }) async {
    setState(() => _busyId = requestId);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.isAr ? 'تم التحديث' : 'Updated'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  Future<String?> _askText({
    required String title,
    required String label,
    bool required = false,
  }) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(widget.isAr ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (required && text.isEmpty) return;
              Navigator.pop(ctx, text);
            },
            child: Text(widget.isAr ? 'تأكيد' : 'Confirm'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<void> _revealCard(WalletWithdrawalRequest req) async {
    try {
      final card = await context
          .read<AppState>()
          .walletService
          .getWithdrawalCardForAdmin(req.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(widget.isAr ? 'بطاقة ماستركارد' : 'Mastercard'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${widget.isAr ? 'الاسم' : 'Name'}: ${card.cardholderName}'),
              const SizedBox(height: 8),
              SelectableText(
                card.cardNumber,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: card.cardNumber));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(widget.isAr ? 'نسخ' : 'Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(widget.isAr ? 'إغلاق' : 'Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = widget.isAr;
    final wallet = context.watch<AppState>().walletService;

    return Column(
      children: [
        AdminFilterBar(
          value: _filters,
          hintText: isAr ? 'المرجع' : 'Reference',
          fields: _filterFields,
          onChanged: (value) => setState(() => _filters = value),
        ),
        Expanded(
          child: StreamBuilder<List<WalletWithdrawalRequest>>(
            stream: wallet.watchRecentWithdrawalRequests(limit: 500),
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final catalog = ServiceAreaCatalog.instance;
              final items = snap.data!.where((r) {
                final province = r.provinceId.isNotEmpty
                    ? r.provinceId
                    : (catalog.provinceIdForDistrict(r.districtId) ?? '');
                return _filters.matchesFinance(
                  provinceId: province,
                  districtId: r.districtId,
                  subDistrictId: r.subDistrictId,
                  method: r.method,
                  status: r.status.value,
                  driverName: r.driverName,
                  phone: r.driverPhone,
                  createdAt: r.createdAt,
                  reference: r.referenceId,
                );
              }).toList();
              if (items.isEmpty) {
                return Center(
                  child: Text(
                    isAr ? 'لا توجد طلبات سحب' : 'No withdrawal requests',
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final req = items[index];
                  final busy = _busyId == req.id;
                  final city = req.districtId.isEmpty
                      ? (isAr ? 'بدون مدينة' : 'No city')
                      : ServiceAreaCatalog.instance.localizedDistrictName(
                          req.districtId,
                          isAr: isAr,
                        );
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  req.driverName.isEmpty
                                      ? req.driverId
                                      : req.driverName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Chip(label: Text(_statusLabel(req.status))),
                            ],
                          ),
                          Text(req.driverPhone),
                          Text(city),
                          Text(
                            '${widget.fare.formatIqd(req.amountIqd)} • **** ${req.cardLast4}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${isAr ? 'الاسم على البطاقة' : 'Cardholder'}: ${req.cardholderName}',
                          ),
                          if (req.referenceId.isNotEmpty)
                            Text(
                              '${isAr ? 'المرجع' : 'Ref'}: ${req.referenceId}',
                            ),
                          if (req.rejectionReason.isNotEmpty)
                            Text(
                              '${isAr ? 'سبب الرفض' : 'Rejection'}: ${req.rejectionReason}',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (req.adminNote.isNotEmpty)
                            Text(
                              '${isAr ? 'ملاحظة' : 'Note'}: ${req.adminNote}',
                            ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: busy ? null : () => _revealCard(req),
                                icon: const Icon(Icons.credit_card),
                                label: Text(isAr ? 'إظهار البطاقة' : 'Reveal card'),
                              ),
                              TextButton(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => AdminDriverWalletScreen(
                                        driverId: req.driverId,
                                        driverName: req.driverName,
                                        driverPhone: req.driverPhone,
                                      ),
                                    ),
                                  );
                                },
                                child: Text(isAr ? 'محفظة السائق' : 'Driver wallet'),
                              ),
                              if (req.status == WalletWithdrawalStatus.pending)
                                FilledButton(
                                  onPressed: busy
                                      ? null
                                      : () => _runAction(
                                            () => wallet.reviewWithdrawalRequest(
                                              requestId: req.id,
                                              action: 'approve',
                                            ),
                                            requestId: req.id,
                                          ),
                                  child: Text(isAr ? 'موافقة' : 'Approve'),
                                ),
                              if (req.status ==
                                      WalletWithdrawalStatus.pending ||
                                  req.status ==
                                      WalletWithdrawalStatus.approved ||
                                  req.status ==
                                      WalletWithdrawalStatus.processing)
                                OutlinedButton(
                                  onPressed: busy
                                      ? null
                                      : () async {
                                          final reason = await _askText(
                                            title: isAr ? 'رفض السحب' : 'Reject',
                                            label: isAr
                                                ? 'سبب الرفض'
                                                : 'Rejection reason',
                                            required: true,
                                          );
                                          if (reason == null) return;
                                          await _runAction(
                                            () => wallet.reviewWithdrawalRequest(
                                              requestId: req.id,
                                              action: 'reject',
                                              rejectionReason: reason,
                                            ),
                                            requestId: req.id,
                                          );
                                        },
                                  child: Text(isAr ? 'رفض' : 'Reject'),
                                ),
                              if (req.status == WalletWithdrawalStatus.approved)
                                FilledButton.tonal(
                                  onPressed: busy
                                      ? null
                                      : () => _runAction(
                                            () => wallet.processWithdrawalRequest(
                                              requestId: req.id,
                                            ),
                                            requestId: req.id,
                                          ),
                                  child: Text(isAr ? 'بدء التحويل' : 'Process'),
                                ),
                              if (req.receiptStoragePath.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () => showWalletReceipt(
                                    context,
                                    req.receiptStoragePath,
                                  ),
                                  icon: const Icon(Icons.receipt_long_outlined),
                                  label: Text(isAr ? 'الإيصال' : 'Receipt'),
                                ),
                              if (req.status ==
                                      WalletWithdrawalStatus.processing ||
                                  req.status == WalletWithdrawalStatus.approved)
                                FilledButton(
                                  onPressed: busy
                                      ? null
                                      : () async {
                                          final messenger =
                                              ScaffoldMessenger.of(context);
                                          setState(() => _busyId = req.id);
                                          try {
                                            final done =
                                                await completeWithdrawalWithReceipt(
                                              context,
                                              requestId: req.id,
                                              driverId: req.driverId,
                                            );
                                            if (!mounted || !done) return;
                                            messenger.showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  isAr
                                                      ? 'تم التحديث'
                                                      : 'Updated',
                                                ),
                                              ),
                                            );
                                          } catch (e) {
                                            if (!mounted) return;
                                            messenger.showSnackBar(
                                              SnackBar(content: Text('$e')),
                                            );
                                          } finally {
                                            if (mounted) {
                                              setState(() => _busyId = '');
                                            }
                                          }
                                        },
                                  child: Text(isAr ? 'إتمام' : 'Complete'),
                                ),
                              if (busy)
                                const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
