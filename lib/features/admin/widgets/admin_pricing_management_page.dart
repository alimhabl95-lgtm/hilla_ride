import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/input_parsers.dart';
import 'package:hilla_ride/features/admin/widgets/admin_fare_escalation_panel.dart';
import 'package:hilla_ride/features/admin/widgets/admin_pricing_panel.dart';
import 'package:provider/provider.dart';

/// Local prices, cross-area prices, the remote trip cap, fare escalation,
/// a fare preview, validation, and change history. Existing panels stay
/// intact inside the tabs.
class AdminPricingManagementPage extends StatelessWidget {
  const AdminPricingManagementPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    return DefaultTabController(
      length: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.white,
            child: TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: isAr ? 'تسعير محلي' : 'Local'),
                Tab(text: isAr ? 'تسعير بين المناطق' : 'Cross-area'),
                Tab(text: isAr ? 'الزيادة التلقائية' : 'Fare escalation'),
                Tab(text: isAr ? 'سجل التغييرات' : 'History'),
              ],
            ),
          ),
          const Expanded(
            child: TabBarView(
              children: [
                AdminPricingPanel(),
                _CrossAreaPricingTab(),
                AdminFareEscalationPanel(),
                _PricingHistoryTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BracketFields {
  _BracketFields({
    required double minKm,
    required double maxKm,
    required int priceIqd,
  })  : minController = TextEditingController(text: minKm.toStringAsFixed(2)),
        maxController = TextEditingController(text: maxKm.toStringAsFixed(2)),
        priceController = TextEditingController(text: '$priceIqd');

  _BracketFields.empty()
      : minController = TextEditingController(),
        maxController = TextEditingController(),
        priceController = TextEditingController();

  final TextEditingController minController;
  final TextEditingController maxController;
  final TextEditingController priceController;

  void dispose() {
    minController.dispose();
    maxController.dispose();
    priceController.dispose();
  }
}

class _CrossAreaPricingTab extends StatefulWidget {
  const _CrossAreaPricingTab();

  @override
  State<_CrossAreaPricingTab> createState() => _CrossAreaPricingTabState();
}

class _CrossAreaPricingTabState extends State<_CrossAreaPricingTab> {
  final _max = TextEditingController(text: '20');
  final _previewKm = TextEditingController(text: '12');
  final List<_BracketFields> _brackets = [_BracketFields.empty()];
  String? _areaId;
  var _loading = true;
  var _saving = false;
  String? _message;
  var _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _max.dispose();
    _previewKm.dispose();
    for (final bracket in _brackets) {
      bracket.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final config = await context
          .read<AppState>()
          .pricingService
          .readCrossAreaDocument(pickupSubDistrictId: _areaId);
      if (!mounted) return;
      _apply(config);
    } catch (_) {
      if (!mounted) return;
      _apply(null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(PricingConfig? config) {
    for (final bracket in _brackets) {
      bracket.dispose();
    }
    _brackets.clear();
    if (config == null || config.brackets.isEmpty) {
      _max.text = '20';
      _brackets.add(_BracketFields.empty());
      return;
    }
    _max.text = config.maxDistanceKm.toStringAsFixed(2);
    _brackets.addAll(
      config.brackets.map(
        (bracket) => _BracketFields(
          minKm: bracket.minKm,
          maxKm: bracket.maxKm,
          priceIqd: bracket.priceIqd,
        ),
      ),
    );
  }

  PricingConfig? _draft() {
    final maxDistanceKm = parseDecimalInput(_max.text);
    if (maxDistanceKm == null || maxDistanceKm <= 0 || _brackets.isEmpty) {
      return null;
    }
    final brackets = <PricingBracket>[];
    for (final field in _brackets) {
      final minKm = parseDecimalInput(field.minController.text);
      final maxKm = parseDecimalInput(field.maxController.text);
      final priceIqd = parseIntInput(field.priceController.text);
      if (minKm == null || maxKm == null || priceIqd == null || priceIqd < 0) {
        return null;
      }
      brackets.add(PricingBracket(minKm: minKm, maxKm: maxKm, priceIqd: priceIqd));
    }
    return PricingConfig(maxDistanceKm: maxDistanceKm, brackets: brackets);
  }

  void _addBracket() {
    setState(() {
      final lastMax = _brackets.isEmpty
          ? 0.0
          : (parseDecimalInput(_brackets.last.maxController.text) ?? 0);
      _brackets.add(
        _BracketFields(
          minKm: lastMax > 0 ? lastMax + 0.01 : 0,
          maxKm: lastMax > 0 ? lastMax + 1 : 1,
          priceIqd: 0,
        ),
      );
    });
  }

  void _removeBracket(int index) {
    if (_brackets.length <= 1) return;
    setState(() {
      _brackets[index].dispose();
      _brackets.removeAt(index);
    });
  }

  Future<void> _save() async {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final draft = _draft();
    if (draft == null) {
      setState(() {
        _messageIsError = true;
        _message = isAr ? 'أدخل أرقاماً صحيحة لكل شريحة.' : 'Enter valid numbers for every bracket.';
      });
      return;
    }
    final issues = validatePricingBrackets(
      brackets: draft.brackets,
      maxDistanceKm: draft.maxDistanceKm,
    );
    if (issues.isNotEmpty) {
      setState(() {
        _messageIsError = true;
        _message = _issueText(isAr, issues);
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await context.read<AppState>().pricingService.saveCrossAreaConfig(
            config: draft,
            pickupSubDistrictId: _areaId,
          );
      if (!mounted) return;
      setState(() {
        _messageIsError = false;
        _message = isAr
            ? 'تم حفظ تسعير المشاوير الجديدة بين المناطق.'
            : 'Cross-area pricing for new bookings was saved.';
      });
    } on TripDistanceNotCovered catch (error) {
      if (!mounted) return;
      setState(() {
        _messageIsError = true;
        _message = _issueText(
          isAr,
          error.gaps.map((gap) => gap.tableId).where((id) => id.isNotEmpty).toList(),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messageIsError = true;
        _message = isAr
            ? 'تعذّر الحفظ. قواعد Firebase لم تُنشر بعد، ولم يُغيّر التسعير المحلي.'
            : 'Save failed. Firebase rules are not deployed, and local prices were not changed.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _issueText(bool isAr, List<String> issues) {
    final labels = issues.map((issue) {
      switch (issue) {
        case 'missing':
          return isAr ? 'شريحة ناقصة' : 'missing bracket';
        case 'invalid':
          return isAr ? 'قيم غير صالحة' : 'invalid values';
        case 'overlap':
          return isAr ? 'شرائح متداخلة' : 'overlapping brackets';
        case 'gap':
          return isAr ? 'مسافة غير مغطاة بين الشرائح' : 'a gap between brackets';
        case 'uncovered':
          return isAr
              ? 'الحد الأقصى أعلى من آخر شريحة'
              : 'the maximum is above the last bracket';
        default:
          return issue;
      }
    }).join(isAr ? '، ' : ', ');
    return isAr
        ? 'لا يمكن الحفظ: $labels. لن يُستخدم سعر الشريحة الأخيرة خارج التغطية.'
        : 'Cannot save: $labels. The last bracket fare is not applied outside its coverage.';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    final draft = _draft();
    final previewKm = parseDecimalInput(_previewKm.text);
    final issues = draft == null
        ? const <String>[]
        : validatePricingBrackets(
            brackets: draft.brackets,
            maxDistanceKm: draft.maxDistanceKm,
          );
    final preview = draft == null || previewKm == null || issues.isNotEmpty
        ? null
        : quoteForDistance(previewKm, draft);
    return ListenableBuilder(
      listenable: ServiceAreaCatalog.instance,
      builder: (context, _) {
        final areas = ServiceAreaCatalog.instance.activeSubsForDistrict(null);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              isAr
                  ? 'ينطبق على المشاوير الجديدة فقط عندما تكون نقطة الانطلاق والوجهة في منطقتين نشطتين مختلفتين. المشاوير الحالية تحتفظ بالأجرة المتفق عليها. إذا لم يُحفظ جدول، يبقى تسعير منطقة الانطلاق كما هو.'
                  : 'Applies only to new bookings whose pickup and destination are in different active areas. Existing bookings keep the agreed fare. Until a table is saved, the pickup-area price stays unchanged.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey(_areaId),
              initialValue: _areaId,
              decoration: InputDecoration(
                labelText: isAr
                    ? 'الجدول: الافتراضي أو منطقة الانطلاق'
                    : 'Table: default or pickup area',
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(isAr ? 'الافتراضي لكل المناطق' : 'Global default'),
                ),
                ...areas.map(
                  (ServiceSubDistrict area) => DropdownMenuItem<String?>(
                    value: area.id,
                    child: Text(isAr ? area.nameAr : area.nameEn),
                  ),
                ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      setState(() => _areaId = value);
                      _load();
                    },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _max,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: isAr ? 'الحد الأقصى لمسافة المشوار (كم)' : 'Maximum trip distance (km)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  isAr ? 'شرائح المسافة' : 'Distance brackets',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _addBracket,
                  icon: const Icon(Icons.add),
                  label: Text(isAr ? 'شريحة' : 'Bracket'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ..._brackets.asMap().entries.map((entry) {
                final index = entry.key;
                final field = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: field.minController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: isAr ? 'من كم' : 'From km',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: field.maxController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: isAr ? 'إلى كم' : 'To km',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: field.priceController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: isAr ? 'الأجرة' : 'Fare',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (_brackets.length > 1)
                        IconButton(
                          onPressed: _saving ? null : () => _removeBracket(index),
                          icon: const Icon(Icons.delete_outline),
                        ),
                    ],
                  ),
                );
              }),
            const SizedBox(height: 8),
            TextField(
              controller: _previewKm,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: isAr ? 'معاينة المسافة (كم)' : 'Preview distance (km)',
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            if (issues.isNotEmpty)
              Text(
                _issueText(isAr, issues),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (preview != null)
              Text(
                preview.canBook
                    ? (isAr
                        ? 'المعاينة: ${preview.fareIqd} د.ع'
                        : 'Preview: ${preview.fareIqd} IQD')
                    : (isAr
                        ? 'المعاينة: خارج التسعير. لن يُستخدم سعر الشريحة الأخيرة.'
                        : 'Preview: outside the table. The last bracket fare is not applied.'),
              ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(
                _message!,
                style: TextStyle(
                  color: _messageIsError
                      ? Theme.of(context).colorScheme.error
                      : const Color(0xFF0E8C7B),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving || _loading ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(isAr ? 'حفظ التسعير بين المناطق' : 'Save cross-area pricing'),
            ),
          ],
        );
      },
    );
  }
}

class _PricingHistoryTab extends StatelessWidget {
  const _PricingHistoryTab();

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode.startsWith('ar');
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: context.read<AppState>().pricingService.watchPricingHistory(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                isAr
                    ? 'تعذّر تحميل السجل. قواعد السجل لم تُنشر بعد.'
                    : 'History could not be loaded. Its rules are not deployed.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final rows = snapshot.data ?? const [];
        if (rows.isEmpty) {
          return Center(
            child: Text(isAr ? 'لا توجد تغييرات محفوظة.' : 'No saved pricing changes.'),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final row = rows[index];
            final category = row['category'] == 'cross_area'
                ? (isAr ? 'بين المناطق' : 'Cross-area')
                : (isAr ? 'محلي' : 'Local');
            return ListTile(
              dense: true,
              title: Text('$category · ${row['tableId'] ?? ''}'),
              subtitle: Text(
                isAr
                    ? 'الحد ${row['maxDistanceKm']} كم'
                    : 'Maximum ${row['maxDistanceKm']} km',
              ),
            );
          },
        );
      },
    );
  }
}
