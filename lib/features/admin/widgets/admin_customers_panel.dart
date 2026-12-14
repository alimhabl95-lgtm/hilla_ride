import 'package:flutter/material.dart';
import 'package:hilla_ride/core/constants/brand_assets.dart';
import 'package:hilla_ride/core/models/admin_filter_models.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/admin_service.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/customer_search.dart';
import 'package:hilla_ride/features/admin/screens/admin_customer_detail_screen.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
import 'package:hilla_ride/features/admin/widgets/admin_filter_bar.dart';
import 'package:hilla_ride/features/admin/widgets/admin_ui_kit.dart';
import 'package:hilla_ride/features/auth/widgets/password_text_field.dart';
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
    final catalog = ServiceAreaCatalog.instance;
    if (!_filters.matchesGeo(
      provinceId: catalog.provinceIdForDistrict(customer.lastBookedDistrictId),
      districtId: customer.lastBookedDistrictId,
      subDistrictId: customer.lastBookedSubDistrictId,
    )) {
      return false;
    }
    if (_filters.customerStatus == 'active' && customer.isBlocked) {
      return false;
    }
    if (_filters.customerStatus == 'blocked' && !customer.isBlocked) {
      return false;
    }
    if (!CustomerSearch.matchesCustomer(customer, _filters.query)) {
      return false;
    }
    return _filters.matchesDate(customer.createdAt);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = l10n.localeName.startsWith('ar');
    final adminService = context.read<AppState>().adminService;
    final dateFmt = DateFormat.yMMMd(isAr ? 'ar' : 'en');

    return AdminDataPane(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminToolbar(
          title: isAr ? 'إدارة الزبائن' : 'Customer management',
          subtitle: isAr
              ? 'بحث وتصفية وتعديل الحسابات'
              : 'Search, filter, and manage accounts',
        ),
        AdminFilterBar(
          value: _filters,
          onChanged: (v) => setState(() => _filters = v),
          hintText: isAr
              ? 'بحث بالاسم أو الهاتف (07 / 964 / +964)'
              : 'Search by name or phone (07 / 964 / +964)',
          fields: const [
            AdminFilterField.province,
            AdminFilterField.district,
            AdminFilterField.subDistrict,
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
                return AdminBusyBody(
                  label: isAr ? 'جاري التحميل…' : 'Loading…',
                );
              }
              if (snapshot.hasError) {
                return AdminErrorBody(message: '${snapshot.error}');
              }
              final all = snapshot.data ?? const [];
              final customers = all.where(_matchesCustomer).toList();
              customers.sort((a, b) => _displayName(a, isAr)
                  .toLowerCase()
                  .compareTo(_displayName(b, isAr).toLowerCase()));

              if (customers.isEmpty) {
                return AdminEmptyBody(
                  title: all.isEmpty
                      ? l10n.noCustomers
                      : (isAr
                          ? 'لا يطابق البحث أي زبون'
                          : 'No customers match your filters'),
                  subtitle: isAr
                      ? 'جرّب إزالة التاريخ أو البحث.'
                      : 'Clear date or search and try again.',
                );
              }

              final catalog = ServiceAreaCatalog.instance;
              final withArea = customers
                  .where((c) => c.lastBookedDistrictId.trim().isNotEmpty)
                  .length;
              final withoutArea = customers.length - withArea;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      isAr
                          ? '${customers.length} زبون (من ${all.length}) — ${withArea} بمنطقة حجز معروفة، ${withoutArea} بلا منطقة أو خارج الفلتر'
                          : '${customers.length} customers (of ${all.length}) — $withArea with booking area, $withoutArea unknown/other',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (!_filters.hasGeo && customers.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final entry
                              in _districtCounts(customers).entries.take(12))
                            FilterChip(
                              label: Text(
                                '${catalog.localizedDistrictName(entry.key, isAr: isAr)} (${entry.value})',
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: _filters.districtId == entry.key,
                              onSelected: (_) {
                                setState(() {
                                  _filters = _filters.copyWith(
                                    districtId: entry.key,
                                    provinceId: catalog
                                        .provinceIdForDistrict(entry.key),
                                    clearSubDistrict: true,
                                  );
                                });
                              },
                            ),
                        ],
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
                          bookingAreaLabel: _bookingAreaLabel(customer, isAr),
                          isAr: isAr,
                          dateFmt: dateFmt,
                          l10n: l10n,
                          adminService: adminService,
                          onDelete: () => _confirmDeleteCustomer(
                            context,
                            adminService: adminService,
                            customer: customer,
                          ),
                          onResetPassword: () => _showResetPasswordDialog(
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
    ),
    );
  }

  Future<void> _showResetPasswordDialog(
    BuildContext context, {
    required AdminService adminService,
    required AppUser customer,
  }) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final passwordCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    var busy = false;
    String? error;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text(
                isAr ? 'إعادة تعيين كلمة المرور' : 'Reset password',
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? 'تحقق من هوية الزبون قبل المتابعة.'
                            : 'Verify the customer’s identity before continuing.',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          customer.name.isEmpty ? '—' : customer.name,
                          customer.phone.isEmpty ? '—' : customer.phone,
                          customer.uid,
                        ].join('\n'),
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      PasswordTextField(
                        controller: passwordCtrl,
                        label: isAr ? 'كلمة المرور الجديدة' : 'New password',
                      ),
                      const SizedBox(height: 8),
                      PasswordTextField(
                        controller: confirmCtrl,
                        label: isAr
                            ? 'تأكيد كلمة المرور'
                            : 'Confirm password',
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: reasonCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'سبب إعادة التعيين (بعد التحقق)'
                              : 'Reason (after identity verification)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isAr
                            ? 'على الأقل 8 أحرف، حرف واحد ورقم واحد. لن تُحفظ كلمة المرور كنص واضح.'
                            : 'At least 8 characters, one letter and one number. The password is never stored in plaintext.',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: const Color(0xFF667085),
                            ),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(ctx),
                  child: Text(isAr ? 'إلغاء' : 'Cancel'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final pass = passwordCtrl.text;
                          final confirm = confirmCtrl.text;
                          final reason = reasonCtrl.text.trim();
                          if (pass.length < 8 ||
                              !RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(pass) ||
                              !RegExp(r'\d').hasMatch(pass)) {
                            setLocal(() {
                              error = isAr
                                  ? 'كلمة المرور يجب أن تكون 8 أحرف على الأقل وتحتوي حرفاً ورقماً'
                                  : 'Password must be 8+ characters with a letter and a number';
                            });
                            return;
                          }
                          if (pass != confirm) {
                            setLocal(() {
                              error = isAr
                                  ? 'تأكيد كلمة المرور غير مطابق'
                                  : 'Password confirmation does not match';
                            });
                            return;
                          }
                          if (reason.length < 3) {
                            setLocal(() {
                              error = isAr
                                  ? 'أدخل سبب التحقق / إعادة التعيين'
                                  : 'Enter a verification / reset reason';
                            });
                            return;
                          }
                          setLocal(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            await adminService.resetCustomerPassword(
                              customerId: customer.uid,
                              newPassword: pass,
                              confirmPassword: confirm,
                              reason: reason,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isAr
                                        ? 'تم إعادة تعيين كلمة المرور'
                                        : 'Password reset successfully',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            setLocal(() {
                              busy = false;
                              error = '$e';
                            });
                          }
                        },
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          isAr ? 'إعادة تعيين كلمة المرور' : 'Reset password',
                        ),
                ),
              ],
            );
          },
        );
      },
    );

    passwordCtrl.dispose();
    confirmCtrl.dispose();
    reasonCtrl.dispose();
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

  Map<String, int> _districtCounts(List<AppUser> customers) {
    final counts = <String, int>{};
    for (final c in customers) {
      final id = c.lastBookedDistrictId.trim();
      if (id.isEmpty) continue;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(entries);
  }

  String _bookingAreaLabel(AppUser customer, bool isAr) {
    final catalog = ServiceAreaCatalog.instance;
    final districtId = customer.lastBookedDistrictId.trim();
    if (districtId.isEmpty) {
      return isAr ? 'منطقة الحجز: غير معروفة' : 'Booking area: unknown';
    }
    final district = catalog.localizedDistrictName(districtId, isAr: isAr);
    final subId = customer.lastBookedSubDistrictId.trim();
    if (subId.isEmpty) {
      return isAr ? 'منطقة الحجز: $district' : 'Booking area: $district';
    }
    final sub = catalog.localizedSubName(subId, isAr: isAr);
    return isAr
        ? 'منطقة الحجز: $district — $sub'
        : 'Booking area: $district — $sub';
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({
    required this.customer,
    required this.title,
    required this.bookingAreaLabel,
    required this.isAr,
    required this.dateFmt,
    required this.l10n,
    required this.adminService,
    required this.onDelete,
    required this.onResetPassword,
  });

  final AppUser customer;
  final String title;
  final String bookingAreaLabel;
  final bool isAr;
  final DateFormat dateFmt;
  final AppLocalizations l10n;
  final AdminService adminService;
  final VoidCallback onDelete;
  final VoidCallback onResetPassword;

  @override
  Widget build(BuildContext context) {
    final sub = <String>[
      bookingAreaLabel,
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
                backgroundColor:
                    AppBrandAssets.brandTeal.withValues(alpha: 0.15),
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
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AdminCustomerDetailScreen(customer: customer),
                        ),
                      ),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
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
                  } else if (v == 'reset_password') {
                    onResetPassword();
                  } else if (v == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'reset_password',
                    child: Text(
                      isAr
                          ? 'إعادة تعيين كلمة المرور'
                          : 'Reset password',
                    ),
                  ),
                  if (!customer.isBlocked)
                    PopupMenuItem(
                      value: 'block',
                      child: Text(l10n.blockUser),
                    ),
                  if (customer.isBlocked)
                    PopupMenuItem(
                      value: 'unblock',
                      child: Text(l10n.unblockUser),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(l10n.deleteCustomer),
                  ),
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
