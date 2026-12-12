import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hilla_ride/core/services/admin_report_service.dart';
import 'package:hilla_ride/core/utils/web_download.dart';

import 'admin_referral_programme.dart';

String _csvCell(Object? value) {
  final text = _text(value).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  // Keep data supplied by a user or the ledger from becoming a formula in Excel.
  return value is String &&
          RegExp(r'^[\s\uFEFF]*[=+@-]|^[\t\r\n]').hasMatch(text)
      ? "'$text"
      : text;
}

String _text(Object? value, {String missing = ''}) => switch (value) {
  null => missing,
  List() || Map() => jsonEncode(value),
  _ => value.toString(),
};

String referralSettlementCsv(ReferralSettlement settlement) {
  final columns = {
    for (final section in settlement.sections) ...section.columns,
  };
  final escape = AdminReportService().escapeCsv;
  final lines = <List<Object?>>[
    ['Section', 'Data status', ...columns],
    for (final section in settlement.sections)
      if (section.rows?.isNotEmpty ?? false)
        for (final row in section.rows!)
          [section.id, 'Reported', for (final column in columns) row[column]]
      else
        [
          section.id,
          section.rows == null ? 'Unavailable' : 'No rows',
          for (final _ in columns) null,
        ],
  ];
  return '\uFEFF${lines.map((row) => row.map(_csvCell).map(escape).join(',')).join('\r\n')}';
}

List<int> referralSettlementXlsx(ReferralSettlement settlement) {
  final book = Excel.createExcel();
  final defaultSheet = book.getDefaultSheet();
  for (final section in settlement.sections) {
    final columns = section.columns;
    final sheet = book[section.id];
    if (section.rows?.isNotEmpty != true || columns.isEmpty) {
      sheet.appendRow([
        TextCellValue(section.rows == null ? 'Unavailable' : 'No rows'),
      ]);
      continue;
    }
    sheet.appendRow(columns.map(TextCellValue.new).toList());
    for (final row in section.rows!) {
      sheet.appendRow([
        for (final column in columns)
          switch (row[column]) {
            null => null,
            int n => IntCellValue(n),
            double n => DoubleCellValue(n),
            bool b => BoolCellValue(b),
            final value => TextCellValue(_text(value)),
          },
      ]);
    }
  }
  if (defaultSheet != null) book.delete(defaultSheet);
  return book.encode() ?? (throw StateError('Could not encode workbook'));
}

class AdminReferralSettlementView extends StatelessWidget {
  const AdminReferralSettlementView({
    super.key,
    required this.settlement,
    required this.isAr,
    required this.onRefresh,
    this.onLoadMore,
  });

  final ReferralSettlement? settlement;
  final bool isAr;
  final VoidCallback? onRefresh;
  final VoidCallback? onLoadMore;

  String _t(String en, String ar) => isAr ? ar : en;

  Future<void> _export(BuildContext context, {required bool excel}) async {
    final data = settlement;
    if (data == null || !data.hasExportableRows) return;
    try {
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final filename = 'referral-settlement-$date.${excel ? 'xlsx' : 'csv'}';
      final path = await downloadBinaryFile(
        filename: filename,
        bytes: excel
            ? referralSettlementXlsx(data)
            : utf8.encode(referralSettlementCsv(data)),
        mimeType: excel
            ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            : 'text/csv;charset=utf-8',
      );
      if (!kIsWeb && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Saved to $path', 'تم الحفظ في $path'))),
        );
      }
    } catch (error) {
      debugPrint('Referral settlement export failed: $error');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(
                'Could not export the settlement report.',
                'تعذّر تصدير تقرير التسوية.',
              ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canExport =
        onRefresh != null && (settlement?.hasExportableRows ?? false);
    return ListView(
      primary: false,
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _t(
            'Reports show the data returned by the settlement service. Missing data does not mean zero; exports contain only the returned rows.',
            'تعرض التقارير البيانات الواردة من خدمة التسوية. غياب البيانات لا يعني صفراً؛ يضم التصدير الصفوف الواردة فقط.',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            TextButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh),
              label: Text(_t('Refresh report', 'تحديث التقرير')),
            ),
            OutlinedButton.icon(
              onPressed: canExport
                  ? () => _export(context, excel: false)
                  : null,
              icon: const Icon(Icons.download_outlined),
              label: Text(_t('Export CSV', 'تصدير CSV')),
            ),
            OutlinedButton.icon(
              onPressed: canExport ? () => _export(context, excel: true) : null,
              icon: const Icon(Icons.table_view_outlined),
              label: Text(_t('Export Excel', 'تصدير Excel')),
            ),
          ],
        ),
        if (settlement == null)
          Text(_t('Settlement report unavailable.', 'تقرير التسوية غير متاح.')),
        for (final section
            in settlement?.sections ?? const <ReferralReportSection>[])
          ReferralReportCard(
            key: ValueKey(section.id),
            section: section,
            isAr: isAr,
            title: switch (section.id) {
              'totals' => _t(
                'Totals and liabilities',
                'الإجماليات والالتزامات',
              ),
              'liabilities' => _t(
                'Outstanding reward liabilities',
                'التزامات المكافآت القائمة',
              ),
              'periods' => _t('By period', 'حسب الفترة'),
              'serviceAreas' => _t('By service area', 'حسب منطقة الخدمة'),
              'transactions' => _t('Transactions', 'المعاملات'),
              _ => _t('Report details', 'تفاصيل التقرير'),
            },
          ),
        if (onLoadMore != null)
          OutlinedButton.icon(
            onPressed: onLoadMore,
            icon: const Icon(Icons.expand_more),
            label: Text(_t('Load more transactions', 'تحميل المزيد من المعاملات')),
          ),
      ],
    );
  }
}

class ReferralReportCard extends StatefulWidget {
  const ReferralReportCard({
    super.key,
    required this.section,
    required this.isAr,
    required this.title,
  });

  final ReferralReportSection section;
  final bool isAr;
  final String title;

  @override
  State<ReferralReportCard> createState() => _ReferralReportCardState();
}

class _ReferralReportCardState extends State<ReferralReportCard> {
  static const _pageSize = 15;
  int _offset = 0;

  String _t(String en, String ar) => widget.isAr ? ar : en;

  @override
  void didUpdateWidget(ReferralReportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.section.rows != oldWidget.section.rows) _offset = 0;
  }

  String _label(String key) {
    final (en, ar) = switch (key) {
      'period' => ('Period', 'الفترة'),
      'key' => ('Budget', 'الميزانية'),
      'serviceArea' => ('Service area', 'منطقة الخدمة'),
      'districtId' => ('District ID', 'معرّف القضاء'),
      'subDistrictId' => ('Sub-district ID', 'معرّف الناحية'),
      'invitedCount' => ('Invited', 'المدعوون'),
      'pendingCount' => ('Pending referrals', 'الإحالات المعلّقة'),
      'successfulCount' => ('Successful referrals', 'الإحالات الناجحة'),
      'cappedCount' => ('Referrals capped', 'الإحالات المتجاوزة للحد'),
      'reservedIqd' => ('Reserved (IQD)', 'المبلغ المحجوز (د.ع)'),
      'spentIqd' => ('Spent (IQD)', 'المبلغ المصروف (د.ع)'),
      'limitIqd' => ('Budget cap (IQD)', 'حد الميزانية (د.ع)'),
      'availableIqd' => (
        'Budget remaining (IQD)',
        'المتبقي من الميزانية (د.ع)',
      ),
      'sampleFareIqd' => ('Example fare (IQD)', 'أجرة المثال (د.ع)'),
      'referrerDiscountIqd' => (
        'Referrer discount (IQD)',
        'خصم صاحب الإحالة (د.ع)',
      ),
      'referredDiscountIqd' => (
        'Referred customer discount (IQD)',
        'خصم الزبون المُحال (د.ع)',
      ),
      'outstandingLiabilityIqd' || 'liabilityIqd' => (
        'Outstanding liability (IQD)',
        'الالتزامات القائمة (د.ع)',
      ),
      'totalDiscountIqd' || 'discountIqd' => ('Discount (IQD)', 'الخصم (د.ع)'),
      'status' => ('Status', 'الحالة'),
      'id' => ('Transaction ID', 'معرّف المعاملة'),
      'rideId' => ('Ride ID', 'معرّف المشوار'),
      'type' => ('Type', 'النوع'),
      'amountIqd' => ('Amount (IQD)', 'المبلغ (د.ع)'),
      'createdAt' => ('Created at', 'وقت الإنشاء'),
      _ => (key, key),
    };
    return _t(en, ar);
  }

  String _cell(ReferralReportRow row, String key) {
    final value = row[key];
    if (widget.section.id == 'previewBudgets' &&
        row.containsKey(key) &&
        value == null &&
        (key == 'limitIqd' || key == 'availableIqd')) {
      return _t('Unlimited', 'بلا حد');
    }
    return switch ((key, value)) {
      ('key', 'dailyBudgetIqd') => _t('Daily', 'يومية'),
      ('key', 'weeklyBudgetIqd') => _t('Weekly', 'أسبوعية'),
      ('key', 'monthlyBudgetIqd') => _t('Monthly', 'شهرية'),
      ('type', 'reserved') => _t('Reserved', 'تم الحجز'),
      ('type', 'redeemed') => _t('Redeemed', 'تم الاستخدام'),
      ('type', 'released') => _t('Released', 'تم إلغاء الحجز'),
      ('type', 'config_saved') => _t('Configuration saved', 'تم حفظ الإعدادات'),
      _ => _text(value, missing: '—'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final rows = section.rows;
    final columns = section.columns;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (rows == null)
              Text(_t('Not provided by the backend.', 'لم يوفّره الخادم.'))
            else if (rows.isEmpty || columns.isEmpty)
              Text(_t('No rows returned.', 'لم تُرجع أي صفوف.'))
            else if (rows.length == 1 &&
                (section.id == 'totals' ||
                    section.id == 'liabilities' ||
                    section.id == 'details' ||
                    section.id == 'preview'))
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  for (final column in columns)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 450),
                      child: SelectableText(
                        '${_label(column)}: ${_cell(rows.first, column)}',
                      ),
                    ),
                ],
              )
            else ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final key in columns)
                      DataColumn(label: Text(_label(key))),
                  ],
                  rows: [
                    for (final row in rows.skip(_offset).take(_pageSize))
                      DataRow(
                        cells: [
                          for (final key in columns)
                            DataCell(SelectableText(_cell(row, key))),
                        ],
                      ),
                  ],
                ),
              ),
              if (rows.length > _pageSize)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_offset + 1}–${(_offset + _pageSize).clamp(0, rows.length)} / ${rows.length}',
                    ),
                    IconButton(
                      tooltip: _t('Previous rows', 'الصفوف السابقة'),
                      onPressed: _offset == 0
                          ? null
                          : () => setState(() => _offset -= _pageSize),
                      icon: const Icon(Icons.navigate_before),
                    ),
                    IconButton(
                      tooltip: _t('Next rows', 'الصفوف التالية'),
                      onPressed: _offset + _pageSize >= rows.length
                          ? null
                          : () => setState(() => _offset += _pageSize),
                      icon: const Icon(Icons.navigate_next),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
