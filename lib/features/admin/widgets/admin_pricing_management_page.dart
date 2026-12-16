import 'package:flutter/material.dart';
import 'package:hilla_ride/core/models/cross_area_pricing.dart';
import 'package:hilla_ride/core/models/pricing_config.dart';
import 'package:hilla_ride/core/models/service_area_models.dart';
import 'package:hilla_ride/core/providers/app_state.dart';
import 'package:hilla_ride/core/services/service_area_catalog.dart';
import 'package:hilla_ride/core/utils/input_parsers.dart';
import 'package:hilla_ride/features/admin/widgets/admin_chrome.dart';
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
              labelColor: AdminChrome.teal,
              unselectedLabelColor: AdminChrome.muted,
              indicatorColor: AdminChrome.teal,
              indicatorWeight: 2,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w400, fontSize: 14),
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

class _RouteCard {
  const _RouteCard({
    required this.originId,
    required this.destinationId,
    required this.source,
    this.display,
  });

  final String originId;
  final String destinationId;
  final CrossAreaPriceSource source;
  final PricingConfig? display;

  bool get configured => source == CrossAreaPriceSource.directional;
}

class _CrossAreaPricingTabState extends State<_CrossAreaPricingTab> {
  final _max = TextEditingController(text: '20');
  final _previewKm = TextEditingController(text: '12');
  final List<_BracketFields> _brackets = [_BracketFields.empty()];
  final _editorKey = GlobalKey();
  String? _originId;
  String? _destinationId;
  var _loading = false;
  var _cardsLoading = true;
  var _saving = false;
  String? _message;
  var _messageIsError = false;
  List<_RouteCard> _cards = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCards();
    });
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

  Future<void> _loadCards() async {
    if (mounted) setState(() => _cardsLoading = true);
    try {
      final pricing = context.read<AppState>().pricingService;
      final catalog = ServiceAreaCatalog.instance;
      final globalDefault = await pricing.readCrossAreaDocument(
        preferServer: false,
      );
      final cards = await Future.wait(
        standardDirectionalRoutePairs.map((pair) async {
          final origin = pair.$1;
          final destination = pair.$2;
          final directional = await pricing.readCrossAreaDocument(
            pickupSubDistrictId: origin,
            destinationSubDistrictId: destination,
            preferServer: false,
          );
          final originOverride = await pricing.readCrossAreaDocument(
            pickupSubDistrictId: origin,
            preferServer: false,
          );
          PricingConfig? local;
          try {
            local = await pricing.getConfig(
              districtId:
                  catalog.subDistrictConfig(origin)?.districtId ?? 'hashimiya',
              subDistrictId: origin,
              preferServer: false,
            );
          } catch (_) {}
          final source = crossAreaPriceSource(
            directional: directional,
            originOverride: originOverride,
            globalDefault: globalDefault,
          );
          return _RouteCard(
            originId: origin,
            destinationId: destination,
            source: source,
            display: selectCrossAreaPricing(
                  directional: directional,
                  areaOverride: originOverride,
                  globalDefault: globalDefault,
                ) ??
                local,
          );
        }),
      );
      if (!mounted) return;
      setState(() => _cards = cards);
    } catch (_) {
      if (!mounted) return;
      setState(() => _cards = const []);
    } finally {
      if (mounted) setState(() => _cardsLoading = false);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final config = await context
          .read<AppState>()
          .pricingService
          .readCrossAreaDocument(
            pickupSubDistrictId: _originId,
            destinationSubDistrictId: _destinationId,
          );
      if (!mounted) return;
      _apply(config);
    } catch (_) {
      if (!mounted) return;
      _apply(null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _editRoute(String originId, String destinationId) {
    _RouteCard? card;
    for (final item in _cards) {
      if (item.originId == originId && item.destinationId == destinationId) {
        card = item;
        break;
      }
    }
    setState(() {
      _originId = originId;
      _destinationId = destinationId;
      _message = null;
      _loading = false;
      _apply(
        directionalEditorConfig(
          source: card?.source ?? CrossAreaPriceSource.localPickup,
          display: card?.display,
        ),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _editorKey.currentContext;
      if (context != null) {
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _apply(PricingConfig? config) {
    final previous = List<_BracketFields>.from(_brackets);
    _brackets.clear();
    if (config == null || config.brackets.isEmpty) {
      _max.text = '20';
      _brackets.add(_BracketFields.empty());
    } else {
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final bracket in previous) {
        bracket.dispose();
      }
    });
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
            pickupSubDistrictId: _originId,
            destinationSubDistrictId: _destinationId,
          );
      if (!mounted) return;
      setState(() {
        _messageIsError = false;
        _message = isAr
            ? 'تم حفظ تسعير المشاوير الجديدة بين المناطق.'
            : 'Cross-area pricing for new bookings was saved.';
        _cards = [
          for (final card in _cards)
            if (card.originId == _originId &&
                card.destinationId == _destinationId)
              _RouteCard(
                originId: card.originId,
                destinationId: card.destinationId,
                source: CrossAreaPriceSource.directional,
                display: draft,
              )
            else
              card,
        ];
      });
      await _loadCards();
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
        final catalog = ServiceAreaCatalog.instance;
        final areas = catalog.activeSubsForDistrict(null);
        final tableId = (_originId != null && _destinationId != null)
            ? crossAreaPairDocId(_originId!, _destinationId!)
            : (_originId != null
                ? 'cross_area_pricing_$_originId'
                : 'cross_area_pricing');
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
          children: [
            Text(
              isAr
                  ? 'أسعار المشاوير ← تبويب تسعير بين المناطق'
                  : 'Trip pricing → Cross-area tab',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Color(0xFF101828),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'ثمانية جداول اتجاهية مستقلة. السعر المحفوظ لهذا الاتجاه يختلف عن السعر الاحتياطي من جدول الانطلاق أو التسعير المحلي.'
                  : 'Eight independent directional tables. A saved direction is distinct from fallback origin or local pickup prices.',
              style: const TextStyle(fontSize: 14, height: 1.7, color: Color(0xFF344054)),
            ),
            const SizedBox(height: 14),
            if (_cardsLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final card in _cards)
                    _DirectionalRouteCard(
                      card: card,
                      isAr: isAr,
                      selected: _originId == card.originId &&
                          _destinationId == card.destinationId,
                      originName: catalog.localizedSubName(
                        card.originId,
                        isAr: isAr,
                      ),
                      destinationName: catalog.localizedSubName(
                        card.destinationId,
                        isAr: isAr,
                      ),
                      onEdit: _saving
                          ? null
                          : () => _editRoute(card.originId, card.destinationId),
                    ),
                ],
              ),
            const SizedBox(height: 18),
            AdminSurfaceCard(
              key: _editorKey,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            Text(
              isAr
                  ? 'ينطبق على المشاوير الجديدة فقط عندما تكون نقطة الانطلاق والوجهة في منطقتين نشطتين مختلفتين. المشاوير الحالية تحتفظ بالأجرة المتفق عليها. إذا لم يُحفظ جدول، يبقى تسعير منطقة الانطلاق كما هو.'
                  : 'Applies only to new bookings whose pickup and destination are in different active areas. Existing bookings keep the agreed fare. Until a table is saved, the pickup-area price stays unchanged.',
              style: const TextStyle(fontSize: 14, height: 1.7, color: Color(0xFF344054)),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('origin-$_originId'),
              initialValue: _originId,
              decoration: AdminChrome.field(
                isAr ? 'منطقة الانطلاق' : 'Origin area',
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
                      setState(() {
                        _originId = value;
                        if (_destinationId != null &&
                            _destinationId == value) {
                          _destinationId = null;
                        }
                      });
                      _load();
                    },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              key: ValueKey('dest-$_destinationId-$_originId'),
              initialValue: _destinationId,
              decoration: AdminChrome.field(
                isAr
                    ? 'منطقة الوصول (اتجاه مستقل)'
                    : 'Destination area (independent direction)',
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    isAr
                        ? 'كل الوجهات من منطقة الانطلاق'
                        : 'All destinations from this origin',
                  ),
                ),
                ...areas
                    .where((area) => area.id != _originId)
                    .map(
                      (ServiceSubDistrict area) => DropdownMenuItem<String?>(
                        value: area.id,
                        child: Text(isAr ? area.nameAr : area.nameEn),
                      ),
                    ),
              ],
              onChanged: _saving || _originId == null
                  ? null
                  : (value) {
                      setState(() => _destinationId = value);
                      _load();
                    },
            ),
            const SizedBox(height: 8),
            Text(
              isAr
                  ? 'هذا الجدول يُحفظ باسم $tableId ولا يغيّر الاتجاه المعاكس.'
                  : 'This table is saved as $tableId and does not change the reverse direction.',
              style: const TextStyle(fontSize: 14, height: 1.7, color: Color(0xFF344054)),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _max,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: AdminChrome.field(
                isAr ? 'الحد الأقصى لمسافة المشوار (كم)' : 'Maximum trip distance (km)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(
              isAr ? 'شرائح المسافة' : 'Distance brackets',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF344054),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                onPressed: _saving || _loading ? null : _addBracket,
                icon: const Icon(Icons.add),
                label: Text(isAr ? 'إضافة شريحة' : 'Add bracket'),
              ),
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
                          decoration: AdminChrome.field(
                            isAr ? 'من كم' : 'From km',
                          ).copyWith(isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: field.maxController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: AdminChrome.field(
                            isAr ? 'إلى كم' : 'To km',
                          ).copyWith(isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: field.priceController,
                          keyboardType: TextInputType.number,
                          decoration: AdminChrome.field(
                            isAr ? 'الأجرة' : 'Fare',
                          ).copyWith(isDense: true),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      IconButton(
                        tooltip: isAr ? 'حذف الشريحة' : 'Remove bracket',
                        onPressed: _saving || _brackets.length <= 1
                            ? null
                            : () => _removeBracket(index),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                );
              }),
            if (!_loading) ...[
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _saving ? null : _addBracket,
                  icon: const Icon(Icons.add),
                  label: Text(isAr ? 'إضافة شريحة' : 'Add bracket'),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _previewKm,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: AdminChrome.field(
                isAr ? 'معاينة المسافة (كم)' : 'Preview distance (km)',
              ).copyWith(isDense: true),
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
                style: const TextStyle(
                  color: AdminChrome.preview,
                  fontWeight: FontWeight.w700,
                ),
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
            FilledButton(
              onPressed: _saving ||
                      _loading ||
                      _originId == null ||
                      _destinationId == null
                  ? null
                  : _save,
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(isAr ? 'حفظ التسعير بين المناطق' : 'Save cross-area pricing'),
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

class _DirectionalRouteCard extends StatelessWidget {
  const _DirectionalRouteCard({
    required this.card,
    required this.isAr,
    required this.selected,
    required this.originName,
    required this.destinationName,
    required this.onEdit,
  });

  final _RouteCard card;
  final bool isAr;
  final bool selected;
  final String originName;
  final String destinationName;
  final VoidCallback? onEdit;

  String get _sourceLabel {
    switch (card.source) {
      case CrossAreaPriceSource.directional:
        return isAr ? 'سعر محفوظ لهذا الاتجاه' : 'Configured for this direction';
      case CrossAreaPriceSource.originOverride:
        return isAr
            ? 'سعر احتياطي من جدول منطقة الانطلاق'
            : 'Fallback: origin-area table';
      case CrossAreaPriceSource.globalDefault:
        return isAr
            ? 'سعر احتياطي من الجدول العام بين المناطق'
            : 'Fallback: global cross-area table';
      case CrossAreaPriceSource.localPickup:
        return isAr
            ? 'سعر احتياطي من التسعير المحلي لمنطقة الانطلاق'
            : 'Fallback: local pickup price';
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = card.configured;
    final brackets = card.display?.brackets ?? const <PricingBracket>[];
    return SizedBox(
      width: 360,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? AdminChrome.teal
                    : configured
                        ? const Color(0xFF86EFAC)
                        : const Color(0xFFF7D070),
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$originName → $destinationName',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Color(0xFF101828),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: configured
                          ? const Color(0xFFECFDF3)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _sourceLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: configured
                            ? AdminChrome.success
                            : const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (brackets.isEmpty)
                  Text(
                    isAr ? 'لا توجد شرائح معروضة.' : 'No brackets to show.',
                    style: const TextStyle(
                      color: AdminChrome.muted,
                      fontSize: 13,
                    ),
                  )
                else
                  ...brackets.map(
                    (bracket) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        isAr
                            ? '${bracket.minKm}–${bracket.maxKm} كم: ${bracket.priceIqd} د.ع'
                            : '${bracket.minKm}–${bracket.maxKm} km: ${bracket.priceIqd} IQD',
                        style: TextStyle(
                          fontSize: 13,
                          color: configured
                              ? const Color(0xFF101828)
                              : AdminChrome.muted,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton(
                    onPressed: onEdit,
                    child: Text(isAr ? 'تعديل' : 'Edit'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
