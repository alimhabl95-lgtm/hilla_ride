import 'package:cloud_functions/cloud_functions.dart';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilla_ride/core/models/app_models.dart';
import 'package:hilla_ride/core/models/manager_permissions.dart';
import 'package:hilla_ride/features/admin/admin_main_nav.dart';
import 'package:hilla_ride/features/admin/referral/admin_referral_programme.dart';
import 'package:hilla_ride/features/admin/referral/admin_referral_programme_screen.dart';
import 'package:hilla_ride/features/admin/referral/admin_referral_settlement.dart';
import 'package:hilla_ride/l10n/app_localizations.dart';

const _fixtureConfig = <String, Object?>{
  'enabled': false,
  'requiredCompletedRides': 3,
  'referrerReward': {
    'type': 'percent',
    'value': 15,
    'discountedRides': 2,
    'maxDiscountIqd': null,
    'validDays': 14,
  },
  'referredReward': {
    'type': 'fixed',
    'value': 500,
    'discountedRides': 1,
    'maxDiscountIqd': 500,
    'validDays': 30,
  },
  'eligibleDistrictIds': ['hilla'],
  'eligibleSubDistrictIds': ['other-area-id'],
  'maxRewardedReferrals': 5,
  'dailyBudgetIqd': 10000,
  'weeklyBudgetIqd': null,
  'monthlyBudgetIqd': 0,
};

class _FakeApi extends AdminReferralProgrammeApi {
  int reads = 0;
  Object? readError;
  bool returnPreview = true;
  Map<String, Object?> stored = _fixtureConfig;
  final calls = <({Map<String, Object?> config, bool previewOnly})>[];

  @override
  Future<ReferralProgrammeResponse> getProgramme() async {
    reads++;
    if (readError case final error?) throw error;
    return ReferralProgrammeResponse.fromWire({'config': stored});
  }

  @override
  Future<ReferralProgrammeResponse> saveProgramme(
    ReferralProgrammeConfig config, {
    required bool previewOnly,
  }) async {
    calls.add((config: config.toWire(), previewOnly: previewOnly));
    if (!previewOnly) stored = config.toWire();
    return ReferralProgrammeResponse.fromWire({
      'config': config.toWire(),
      if (previewOnly && returnPreview) 'preview': {'changed': true},
    });
  }
}

Future<void> _open(
  WidgetTester tester,
  AdminReferralProgrammeApi api, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: AdminReferralProgrammeScreen(api: api)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('wire config round trips exactly and missing state is rejected', () {
    expect(
      ReferralProgrammeConfig.fromWire(_fixtureConfig).toWire(),
      _fixtureConfig,
    );
    final missing = {..._fixtureConfig}..remove('enabled');
    expect(
      () => ReferralProgrammeConfig.fromWire(missing),
      throwsFormatException,
    );
    expect(
      () => ReferralProgrammeConfig.fromWire({
        ..._fixtureConfig,
        'dailyBudgetIqd': 1.5,
      }),
      throwsFormatException,
    );
    expect(
      () => ReferralProgrammeConfig.fromWire({
        ..._fixtureConfig,
        'enabled': 'true',
      }),
      throwsFormatException,
    );
  });

  test('sidebar reuses rewards permission, not broader promotions access', () {
    AppUser user(UserRole role, [List<String> permissions = const []]) =>
        AppUser(
          uid: 'user',
          phone: '',
          role: role,
          name: '',
          age: 0,
          permissions: permissions,
        );
    const nav = AdminMainNav.referralRewards;
    expect(nav.title(false), 'Referral & Rewards Management');
    expect(nav.title(true), 'إدارة الإحالات والمكافآت');
    expect(nav.visibleFor(user(UserRole.manager)), isTrue);
    expect(
      nav.visibleFor(user(UserRole.assistant, [AdminPermissions.rewards])),
      isTrue,
    );
    expect(
      nav.visibleFor(user(UserRole.assistant, [AdminPermissions.promoCodes])),
      isFalse,
    );
    expect(
      nav.visibleFor(user(UserRole.customer, [AdminPermissions.rewards])),
      isFalse,
    );
  });

  test(
    'settlement preserves zero versus missing and exports backend rows safely',
    () {
      final settlement = ReferralSettlement.fromWire(
        {
          'totals': {'outstandingLiabilityIqd': 0, 'spentIqd': 450},
          'periods': {
            'daily': {'spentIqd': 130},
          },
          'serviceAreas': <String, Object>{},
          'truncated': true,
        },
        [
          {'id': '=UNTRUSTED', 'districtId': 'حلة', 'amountIqd': 120},
        ],
      );
      expect(settlement.sections[0].rows?.single['outstandingLiabilityIqd'], 0);
      expect(settlement.sections[1].rows?.single, {
        'period': 'daily',
        'spentIqd': 130,
      });
      expect(settlement.sections[2].rows, isEmpty);
      final csv = referralSettlementCsv(settlement);
      expect(csv, contains("transactions,Reported"));
      expect(csv, contains("'=UNTRUSTED"));
      expect(csv, contains('حلة'));
      expect(csv, contains('serviceAreas,No rows'));
      final book = Excel.decodeBytes(referralSettlementXlsx(settlement));
      expect(
        book.tables.keys,
        containsAll([
          'totals',
          'periods',
          'serviceAreas',
          'transactions',
          'details',
        ]),
      );
      expect(book.tables['totals']!.rows[1][0]?.value, IntCellValue(0));
      expect(
        book.tables['transactions']!.rows[1][0]?.value,
        TextCellValue('=UNTRUSTED'),
      );

      final missing = ReferralSettlement.fromWire(null, null);
      expect(missing.sections.every((section) => section.rows == null), isTrue);
      expect(missing.hasExportableRows, isFalse);
      expect(referralSettlementCsv(missing), contains('totals,Unavailable'));
    },
  );

  test('supports current backend counters, period buckets, and preview', () {
    final response = ReferralProgrammeResponse.fromWire({
      'config': _fixtureConfig,
      'stats': {
        'invitedCount': 3,
        'successfulCount': 1,
        'budgets': [
          {'period': 'day_2026-12-12', 'reservedIqd': 450, 'spentIqd': 50},
        ],
      },
      'preview': {
        'sampleFareIqd': 3000,
        'budgets': [
          {'key': 'weeklyBudgetIqd', 'limitIqd': null, 'availableIqd': null},
        ],
      },
    });
    expect(response.settlement.sections.first.rows!.single['invitedCount'], 3);
    final sections = {
      for (final section in response.settlement.sections)
        section.id: section.rows,
    };
    expect(sections['periods']!.single['reservedIqd'], 450);
    expect(sections['serviceAreas'], isNull);
    expect(sections['liabilities'], isNull);
    expect(response.preview?.summary, {'sampleFareIqd': 3000});
    expect(response.preview?.budgets?.single, {
      'key': 'weeklyBudgetIqd',
      'limitIqd': null,
      'availableIqd': null,
    });
  });

  testWidgets('unavailable backend stays unknown and retries without a write', (
    tester,
  ) async {
    final api = _FakeApi()
        ..readError = FirebaseFunctionsException(
          code: 'not-found',
          message: 'Not found',
        );
    await _open(tester, api);
    expect(find.text('Programme status unknown'), findsOneWidget);
    expect(find.textContaining('backend is unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('referralEnabled')), findsNothing);
    expect(api.calls, isEmpty);

    api.readError = null;
    await _tapVisible(tester, find.text('Retry'));
    final toggle = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('referralEnabled')),
    );
    expect(toggle.value, isFalse);
    expect(api.reads, 2);
    expect(api.calls, isEmpty);
  });

  testWidgets(
    'preview is non-persisting and save is an explicit separate action',
    (tester) async {
      tester.view.physicalSize = const Size(1250, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _FakeApi();
      await _open(tester, api);
      await _tapVisible(tester, find.byKey(const ValueKey('referralEnabled')));
      final daily = find.byKey(const ValueKey('dailyBudgetIqd'));
      await tester.ensureVisible(daily);
      await tester.enterText(daily, '٢٠٠٠٠');
      await _tapVisible(tester, find.text('Preview changes'));

      expect(api.calls.single.previewOnly, isTrue);
      expect(api.calls.single.config, {
        ..._fixtureConfig,
        'enabled': true,
        'dailyBudgetIqd': 20000,
      });
      expect(api.stored['enabled'], isFalse);
      expect(find.text('Backend preview · not saved'), findsOneWidget);
      expect(find.text('Last confirmed status: Disabled'), findsOneWidget);

      await tester.enterText(daily, '25000');
      await tester.pumpAndSettle();
      expect(find.text('Backend preview · not saved'), findsNothing);
      await _tapVisible(tester, find.text('Save programme'));
      expect(api.calls.last.previewOnly, isFalse);
      expect(api.stored['dailyBudgetIqd'], 25000);
      expect(find.text('Programme saved.'), findsOneWidget);
      expect(find.text('Last confirmed status: Enabled'), findsOneWidget);
    },
  );

  testWidgets('Arabic settlement exposes missing data and disables exports', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, _FakeApi(), locale: const Locale('ar'));
    expect(find.text('آخر حالة مؤكدة: غير مفعّل'), findsOneWidget);
    await _tapVisible(tester, find.text('تقارير التسوية'));
    expect(find.text('الإجماليات والالتزامات'), findsOneWidget);
    expect(find.text('لم يوفّره الخادم.'), findsWidgets);
    final csv = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'تصدير CSV'),
    );
    expect(csv.onPressed, isNull);
  });

  testWidgets(
    'a malformed preview does not report success or change saved config',
    (tester) async {
      tester.view.physicalSize = const Size(1250, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _FakeApi()..returnPreview = false;
      await _open(tester, api);
      await _tapVisible(tester, find.text('Preview changes'));
      expect(
        find.textContaining('Could not preview the draft.'),
        findsOneWidget,
      );
      expect(find.text('Backend preview · not saved'), findsNothing);
      expect(api.calls.single.previewOnly, isTrue);
      expect(api.stored, _fixtureConfig);
    },
  );
}
