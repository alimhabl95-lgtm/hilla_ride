import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'admin_referral_programme.dart';
import 'admin_referral_programme_editor.dart';
import 'admin_referral_settlement.dart';

enum _Action { load, refresh, loadMore, preview, save }

class AdminReferralProgrammeScreen extends StatefulWidget {
  const AdminReferralProgrammeScreen({
    super.key,
    this.api = const AdminReferralProgrammeApi(),
  });

  final AdminReferralProgrammeApi api;

  @override
  State<AdminReferralProgrammeScreen> createState() =>
      _AdminReferralProgrammeScreenState();
}

class _AdminReferralProgrammeScreenState
    extends State<AdminReferralProgrammeScreen> {
  ReferralProgrammeConfig? _saved;
  ReferralSettlement? _settlement;
  String? _nextTransactionId;
  ReferralProgrammePreview? _preview;
  final _previewKey = GlobalKey();
  _Action? _busy;
  _Action? _failedAction;
  Object? _error;
  bool _savedNotice = false;
  bool _dirty = false;
  int _editorRevision = 0;
  int _tab = 0;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';
  String _t(String en, String ar) => _isAr ? ar : en;

  @override
  void initState() {
    super.initState();
    _read();
  }

  bool _begin(_Action action) {
    if (_busy != null) return false;
    setState(() {
      _busy = action;
      _failedAction = null;
      _error = null;
      _savedNotice = false;
      if (action == _Action.save || action == _Action.preview) _preview = null;
    });
    return true;
  }

  void _failure(_Action action, Object error) {
    debugPrint('Referral programme ${action.name} failed: $error');
    final code = error is FirebaseFunctionsException ? error.code : null;
    setState(() {
      _busy = null;
      _failedAction = action;
      _error = error;
      if (action == _Action.refresh || action == _Action.save) {
        _settlement = null;
        _nextTransactionId = null;
      }
      if (code == 'permission-denied' || code == 'unauthenticated') {
        _saved = null;
        _settlement = null;
        _nextTransactionId = null;
        _preview = null;
        _dirty = false;
      }
    });
  }

  Future<void> _read({bool refresh = false}) async {
    final action = refresh ? _Action.refresh : _Action.load;
    if (!_begin(action)) return;
    try {
      final response = await widget.api.getProgramme();
      if (!mounted) return;
      setState(() {
        // Report refreshes don't overwrite an in-progress draft.
        if (!refresh || !_dirty) {
          _editorRevision++;
          _dirty = false;
        }
        _saved = response.config;
        _settlement = response.settlement;
        _nextTransactionId = response.nextTransactionId;
        _busy = null;
      });
    } catch (error) {
      if (mounted) _failure(action, error);
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextTransactionId;
    if (cursor == null || !_begin(_Action.loadMore)) return;
    try {
      final page = await widget.api.getTransactionPage(cursor);
      if (!mounted) return;
      setState(() {
        _settlement = _settlement?.appendTransactions(page.settlement);
        _nextTransactionId = page.nextTransactionId;
        _busy = null;
      });
    } catch (error) {
      if (mounted) _failure(_Action.loadMore, error);
    }
  }

  Future<void> _submit(
    ReferralProgrammeConfig config, {
    required bool previewOnly,
  }) async {
    final action = previewOnly ? _Action.preview : _Action.save;
    if (!_begin(action)) return;
    FocusScope.of(context).unfocus();
    try {
      final response = await widget.api.saveProgramme(
        config,
        previewOnly: previewOnly,
      );
      if (previewOnly && (response.preview?.isEmpty != false)) {
        throw const FormatException('The backend did not return a preview');
      }
      if (!mounted) return;
      setState(() {
        if (previewOnly) {
          _preview = response.preview;
        } else {
          _saved = response.config;
          _settlement = response.settlement;
          _nextTransactionId = response.nextTransactionId;
          _editorRevision++;
          _savedNotice = true;
          _dirty = false;
        }
        _busy = null;
      });
      if (previewOnly) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final previewContext = _previewKey.currentContext;
          if (mounted && _tab == 0 && previewContext != null) {
            Scrollable.ensureVisible(
              previewContext,
              duration: const Duration(milliseconds: 220),
              alignment: 0.1,
            );
          }
        });
      }
    } catch (error) {
      if (mounted) _failure(action, error);
    }
  }

  void _draftChanged() {
    if (_dirty && _preview == null && !_savedNotice) return;
    setState(() {
      _dirty = true;
      _preview = null;
      _savedNotice = false;
    });
  }

  void _selectTab(int tab) {
    if (_tab == tab) return;
    FocusScope.of(context).unfocus();
    setState(() => _tab = tab);
  }

  String _errorText() {
    final heading = switch (_failedAction) {
      _Action.refresh => _t(
        'Could not refresh the settlement report.',
        'تعذّر تحديث تقرير التسوية.',
      ),
      _Action.loadMore => _t(
        'Could not load more transactions.',
        'تعذّر تحميل المزيد من المعاملات.',
      ),
      _Action.preview => _t(
        'Could not preview the draft.',
        'تعذّرت معاينة المسودة.',
      ),
      _Action.save => _t(
        'Save not confirmed. Refresh the report to check the stored status.',
        'لم يتأكد الحفظ. حدّث التقرير للتحقق من الحالة المحفوظة.',
      ),
      _ => _t(
        'Could not read the referral programme.',
        'تعذّرت قراءة برنامج الإحالات.',
      ),
    };
    final error = _error;
    final detail = switch (error) {
      FirebaseFunctionsException(
        code: 'permission-denied' || 'unauthenticated',
      ) =>
        _t('The server denied access.', 'رفض الخادم الوصول.'),
      FirebaseFunctionsException(
        code: 'unavailable' ||
            'deadline-exceeded' ||
            'not-found' ||
            'unimplemented',
      ) =>
        _t(
          'The referral backend is unavailable. Try again later.',
          'خدمة الإحالات غير متاحة. حاول مجدداً لاحقاً.',
        ),
      FirebaseFunctionsException(:final code, :final message)
          when code == 'invalid-argument' || code == 'failed-precondition' =>
        message ?? code,
      FirebaseFunctionsException(:final code) => '($code)',
      FormatException() => _t(
        'The backend response was incomplete or invalid.',
        'استجابة الخادم غير مكتملة أو غير صالحة.',
      ),
      _ => _t('Try again later.', 'حاول مجدداً لاحقاً.'),
    };
    return '$heading $detail';
  }

  Widget _banner(String message, {bool error = false}) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: error ? colors.errorContainer : colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Semantics(
          liveRegion: true,
          child: Text(
            message,
            style: TextStyle(
              color: error
                  ? colors.onErrorContainer
                  : colors.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }

  Widget? _previewPanel() {
    final preview = _preview;
    if (preview == null) return null;
    return Column(
      key: _previewKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReferralReportCard(
          section: ReferralReportSection('preview', [preview.summary]),
          isAr: _isAr,
          title: _t(
            'Backend preview · not saved',
            'معاينة الخادم · لم يتم الحفظ',
          ),
        ),
        if (preview.budgets != null)
          ReferralReportCard(
            section: ReferralReportSection('previewBudgets', preview.budgets),
            isAr: _isAr,
            title: _t('Budget preview', 'معاينة الميزانية'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy != null) const LinearProgressIndicator(),
        if (_error != null) _banner(_errorText(), error: true),
        if (_savedNotice) _banner(_t('Programme saved.', 'تم حفظ البرنامج.')),
        if (saved == null)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _busy == null
                        ? _t(
                            'Programme status unknown',
                            'حالة البرنامج غير معروفة',
                          )
                        : _t(
                            'Loading the referral programme…',
                            'جارٍ تحميل برنامج الإحالات…',
                          ),
                  ),
                  if (_busy == null)
                    TextButton.icon(
                      onPressed: () => _read(),
                      icon: const Icon(Icons.refresh),
                      label: Text(_t('Retry', 'إعادة المحاولة')),
                    ),
                ],
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  label: Text(
                    saved.enabled
                        ? _t(
                            'Last confirmed status: Enabled',
                            'آخر حالة مؤكدة: مفعّل',
                          )
                        : _t(
                            'Last confirmed status: Disabled',
                            'آخر حالة مؤكدة: غير مفعّل',
                          ),
                  ),
                ),
                ChoiceChip(
                  label: Text(_t('Programme settings', 'إعدادات البرنامج')),
                  selected: _tab == 0,
                  onSelected: (_) => _selectTab(0),
                ),
                ChoiceChip(
                  label: Text(_t('Settlement reports', 'تقارير التسوية')),
                  selected: _tab == 1,
                  onSelected: (_) => _selectTab(1),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                ExcludeFocus(
                  excluding: _tab != 0,
                  child: AdminReferralProgrammeEditor(
                    key: ValueKey(_editorRevision),
                    config: saved,
                    isAr: _isAr,
                    busy: _busy != null,
                    onChanged: _draftChanged,
                    onSubmit: _submit,
                    preview: _previewPanel(),
                  ),
                ),
                ExcludeFocus(
                  excluding: _tab != 1,
                  child: AdminReferralSettlementView(
                    settlement: _settlement,
                    isAr: _isAr,
                    onRefresh: _busy == null
                        ? () => _read(refresh: true)
                        : null,
                    onLoadMore: _busy == null && _nextTransactionId != null
                        ? _loadMore
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
