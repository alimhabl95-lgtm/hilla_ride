import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/admin_service.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

class AdminCustomersPanel extends StatefulWidget {
  const AdminCustomersPanel({super.key});

  @override
  State<AdminCustomersPanel> createState() => _AdminCustomersPanelState();
}

class _AdminCustomersPanelState extends State<AdminCustomersPanel> {
  AdminFilterCriteria _filters = AdminFilterCriteria.empty;

  String _displayName(AppUser c, bool isAr) {
    final name = c.name.trim();
    if (name.isNotEmpty) return name;
    if (c.phone.trim().isNotEmpty) return c.phone.trim();
    return isAr ? 'زبون' : 'Customer';
  }

  bool _matchesCustomer(AppUser customer) {
    if (_filters.customerStatus == 'active' && customer.isBlocked) {
      return false;
    }
    if (_filters.customerStatus == 'blocked' && !customer.isBlocked) {
      return false;
    }
    final q = _filters.query.trim().toLowerCase();
    if (q.isNotEmpty) {
      final haystack =
          '${customer.name} ${customer.phone} ${customer.uid} ${customer.email ?? ''}'
              .toLowerCase();
      if (!haystack.contains(q)) return false;
    }
    return _filters.matchesDate(customer.createdAt);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final adminService = context.read<AppState>().adminService;
    final dateFmt = DateFormat.yMMMd(isAr ? 'ar' : 'en');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminFilterBar(
          value: _filters,
          onChanged: (v) => setState(() => _filters = v),
          fields: const [
            AdminFilterField.customerStatus,
            AdminFilterField.dateRange,
            AdminFilterField.search,
          ],
        ),
        Expanded(
          child: StreamBuilder<List<AppUser>>(
            stream: adminService.watchCustomers(limit: 2000),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('${snapshot.error}'),
                  ),
                );
              }
              final all = snapshot.data ?? const [];
              final customers = all.where(_matchesCustomer).toList();
              customers.sort((a, b) =>
                  _displayName(a, isAr).toLowerCase().compareTo(_displayName(b, isAr).toLowerCase()));

              if (customers.isEmpty) {
                return Center(
                  child: Text(
                    all.isEmpty
                        ? l10n.noCustomers
                        : (isAr
                            ? 'لا يطابق البحث أي زبون. جرّب إزالة التاريخ أو البحث.'
                            : 'No customers match your filters. Clear date or search.'),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      isAr
                          ? '${customers.length} زبون (من ${all.length})'
                          : '${customers.length} customers (of ${all.length})',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: customers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final customer = customers[index];
                        return _CustomerRow(
                          customer: customer,
                          title: _displayName(customer, isAr),
                          isAr: isAr,
                          dateFmt: dateFmt,
                          l10n: l10n,
                          adminService: adminService,
                          onDelete: () => _confirmDeleteCustomer(
                            context,
                            adminService: adminService,
                            customer: customer,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteCustomer(
    BuildContext context, {
    required AdminService adminService,
    required AppUser customer,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.removeCustomerConfirmTitle),
        content: Text(l10n.removeCustomerConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteCustomer),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await adminService.removeCustomer(customer.uid);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.removeCustomerFailed)),
      );
    }
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({
    required this.customer,
    required this.title,
    required this.isAr,
    required this.dateFmt,
    required this.l10n,
    required this.adminService,
    required this.onDelete,
  });

  final AppUser customer;
  final String title;
  final bool isAr;
  final DateFormat dateFmt;
  final AppLocalizations l10n;
  final AdminService adminService;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final sub = <String>[
      if (customer.phone.trim().isNotEmpty) customer.phone.trim(),
      '${isAr ? 'مشاوير مكتملة' : 'Completed rides'}: ${customer.completedRidesCount}',
      '${l10n.cancelledRidesCount}: ${customer.cancelledRidesCount}',
      if (customer.hasActivePromo)
        '${isAr ? 'خصم' : 'Promo'}: ${customer.promoCode}',
      if (customer.loyaltyFreeRidesRemaining > 0)
        '${isAr ? 'مشاوير مجانية' : 'Free rides'}: ${customer.loyaltyFreeRidesRemaining}',
      if (customer.createdAt != null) dateFmt.format(customer.createdAt!),
      if (customer.isBlocked) l10n.blockedLabel,
    ].join(' · ');

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AdminChrome.cardBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: AppBrandAssets.brandTeal.withValues(alpha: 0.15),
                child: Text(
                  title.isNotEmpty ? title.substring(0, 1).toUpperCase() : '?',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppBrandAssets.brandTealDark,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(
                      sub,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppBrandAssets.brandMuted,
                            height: 1.35,
                          ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'block') {
                    await adminService.setCustomerBlocked(
                      userId: customer.uid,
                      blocked: true,
                    );
                  } else if (v == 'unblock') {
                    await adminService.setCustomerBlocked(
                      userId: customer.uid,
                      blocked: false,
                    );
                  } else if (v == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (_) => [
                  if (!customer.isBlocked)
                    PopupMenuItem(value: 'block', child: Text(l10n.blockUser)),
                  if (customer.isBlocked)
                    PopupMenuItem(value: 'unblock', child: Text(l10n.unblockUser)),
                  PopupMenuItem(value: 'delete', child: Text(l10n.deleteCustomer)),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(isAr ? 'إجراءات' : 'Actions'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}