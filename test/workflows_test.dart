import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/quotation.dart';
import 'package:joss_steel_mobile/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RecordRow bakery(int project) {
  final draft = newDraft(project);
  rows(draft['panels']).first.addAll({'height': '2', 'width': '3'});
  draft.addAll({
    'labor': '300',
    'expenses': '10',
    'markup': '10',
    'extras': [
      {'code': 'LOCK', 'qty': '1'},
    ],
  });
  return draft;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Bakery costing matches the desktop acceptance scenario down to the centavo', () {
    final cost = const Costing().calculate(bakery(1), referenceCatalog(true));
    final lines = rows(cost['lines']);
    expect(lines.map((line) => line['qty']), [
      99000,
      24000,
      2000,
      9800,
      2000,
      1000,
      1000,
      4000,
      2000,
      1000,
    ]);
    expect(lines.map((line) => line['total']), [
      316800,
      76800,
      50000,
      78400,
      50000,
      65000,
      45000,
      60000,
      90000,
      7500,
    ]);
    expect(cost['materials'], 839500);
    expect(cost['markup'], 83950);
    expect(cost['quoted'], 954450);
  });

  test('Bad dimensions and missing prices are rejected; out-of-range spring requires a choice', () {
    final draft = bakery(1);
    final panel = rows(draft['panels']).single;
    panel['height'] = '0';
    expect(
      () => const Costing().calculate(draft, referenceCatalog(true)),
      throwsA(isA<RuleError>()),
    );
    panel.addAll({'height': '2', 'width': '3.6'});
    expect(
      () => const Costing().calculate(draft, referenceCatalog(true)),
      throwsA(isA<RuleError>()),
    );
    panel.addAll({'spring': 'H', 'springCount': 1});
    expect(
      rows(const Costing().calculate(draft, referenceCatalog(true))['lines'])
          .singleWhere((line) => line['code'] == 'SPRING-H')['qty'],
      1000,
    );
    expect(
      () => const Costing().calculate(draft, referenceCatalog(false)),
      throwsA(isA<RuleError>()),
    );
    panel['adjust'] = {for (final part in partNames.keys) part: 'omit'};
    draft['extras'] = <RecordRow>[];
    expect(
      () => const Costing().calculate(draft, referenceCatalog(true)),
      throwsA(isA<RuleError>()),
    );
  });

  test('Three panels use the tallest guide and a shared connection between each pair', () {
    final draft = newDraft(1)
      ..['panels'] = [
        newPanel()..addAll({'height': '2', 'width': '2'}),
        newPanel()..addAll({'height': '2.9', 'width': '2'}),
        newPanel()..addAll({'height': '2', 'width': '2'}),
      ];
    final lines = rows(
      const Costing().calculate(draft, referenceCatalog(true))['lines'],
    );
    expect(
      lines
          .where((line) => line['code'] == 'GUIDE-10FT')
          .map((line) => line['panel']),
      [1, 3],
    );
    expect(
      lines.where((line) => line['code'] == 'CENTER-GUIDE-10FT').length,
      2,
    );
    expect(lines.where((line) => line['code'] == 'FOOTBOLT').length, 2);
  });

  group('SQLite workflow', () {
    late Directory dir;
    late SteelStore store;
    late RecordRow quote;

    Future<SteelStore> fresh({bool sample = true}) => SteelStore.open(
      directory: dir.path,
      factory: databaseFactoryFfi,
      sample: sample,
    );

    setUp(() async {
      sqfliteFfiInit();
      dir = await Directory.systemTemp.createTemp('joss-steel-mobile-');
      store = await fresh();
      quote = (await store.quotations()).single;
    });
    tearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });

    test('Sample and work records are isolated and sample revisions survive reopening', () async {
      final primary = await fresh(sample: false);
      expect(await primary.projects(), isEmpty);
      expect(
        (await primary.materials()).every((m) => m['price'] == null),
        isTrue,
      );
      await primary.db.close();
      await store.db.close();
      store = await fresh();
      final persisted = (await store.quotations()).single;
      expect(persisted['original'], 954450);
      expect(persisted['current'], 934450);
      expect(
        (await store.history(persisted['id'] as int)).map((r) => r['amount']),
        [934450, 924450],
      );
    });

    test('Contact and duplicate validation; draft versions convert to the correct project', () async {
      expect(() => store.addCustomer('', '', ''), throwsA(isA<RuleError>()));
      expect(
        () => store.addCustomer('Fictional', 'invalid', ''),
        throwsA(isA<RuleError>()),
      );
      expect(
        () => store.addCustomer('Fictional', '', 'not a phone'),
        throwsA(isA<RuleError>()),
      );
      final customer = await store.addCustomer(
        'Fictional',
        'qa@example.test',
        '',
      );
      final project = await store.addProject(
        customer,
        'West storefront',
        '',
        '',
      );
      final before = (await store.customers()).firstWhere(
        (row) => row['id'] == customer,
      );
      await store.updateCustomer(
        before,
        'Fictional Updated',
        'qa@example.test',
        '09171234567',
      );
      await expectLater(
        store.updateCustomer(before, 'Old edit', '', ''),
        throwsA(isA<RuleError>()),
      );
      final currentCustomer = (await store.customers()).firstWhere(
        (row) => row['id'] == customer,
      );
      await expectLater(
        store.deleteCustomer(currentCustomer),
        throwsA(isA<RuleError>()),
      );
      final unused = await store.addCustomer('Unused test customer', '', '');
      await store.deleteCustomer(
        (await store.customers()).firstWhere((row) => row['id'] == unused),
      );
      expect(
        (await store.customers()).any((row) => row['id'] == unused),
        isFalse,
      );
      await store.addMaterial('extras', 'QA lock', 'pc', '35.25');
      await expectLater(
        store.addMaterial('EXTRAS', 'qa lock', 'pc', ''),
        throwsA(isA<RuleError>()),
      );
      final input = bakery(project);
      final draftId = await store.saveDraft(input);
      final record = (await store.drafts()).firstWhere(
        (d) => d['id'] == draftId,
      );
      input['labor'] = '350';
      await store.saveDraft(input, loaded: record);
      await expectLater(
        store.saveDraft(input, loaded: record),
        throwsA(isA<RuleError>()),
      );
      expect((await store.draftHistory(draftId)).map((r) => r['number']), [
        2,
        1,
      ]);
      final latest = (await store.drafts()).firstWhere(
        (d) => d['id'] == draftId,
      );
      final cost = const Costing().calculate(input, await store.materials());
      await expectLater(
        store.saveQuotation(
          input,
          cost,
          editing: quote,
          reason: 'Wrong project',
        ),
        throwsA(isA<RuleError>()),
      );
      final id = await store.saveQuotation(input, cost, fromDraft: latest);
      await store.db.close();
      store = await fresh();
      final saved = (await store.quotations()).firstWhere(
        (row) => row['id'] == id,
      );
      expect(saved['project_id'], project);
      expect(saved['original'], 959450);
      expect((await store.drafts()).where((d) => d['id'] == draftId), isEmpty);
    });

    test(
      'Catalog edits invalidate stale previews and preserve saved line prices',
      () async {
        final draft = bakery(quote['project_id'] as int);
        final cost = const Costing().calculate(draft, await store.materials());
        final estimate = quote['original_estimate_id'] as int;
        await store.setPrice('LOCK', '125');
        await expectLater(
          store.saveQuotation(draft, cost),
          throwsA(isA<RuleError>()),
        );
        final lock = rows(
          decode((await store.estimate(estimate))['cost'])['lines'],
        ).last;
        expect(lock['price'], 7500);
        expect(
          const Costing().calculate(draft, await store.materials())['quoted'],
          959950,
        );
      },
    );

    test('Approval and discount require current data, and revision resets approval', () async {
      expect(
        () => store.previewDiscount(quote, '100000', 'Excessive'),
        throwsA(isA<RuleError>()),
      );
      await store.feedback(quote, 'Approved', 'Customer accepted');
      await expectLater(
        store.discount(quote, '100', 'Stale discount'),
        throwsA(isA<RuleError>()),
      );
      final approved = (await store.quotations()).single;
      await store.discount(approved, '100', 'Final change');
      await expectLater(
        store.feedback(approved, 'Approved', ''),
        throwsA(isA<RuleError>()),
      );
      await store.db.close();
      store = await fresh();
      final saved = (await store.quotations()).single;
      expect(saved['status'], 'Awaiting feedback');
      expect(saved['current'], 924450);
      expect(
        (await store.history(saved['id'] as int)).first['reason'],
        'Final change',
      );
    });

    test(
      'An injected revision write failure rolls back the amount and approval',
      () async {
        await store.feedback(quote, 'Approved', 'Confirmed');
        final approved = (await store.quotations()).single;
        await store.db.execute(
          "CREATE TRIGGER fail_revision BEFORE INSERT ON revisions BEGIN SELECT RAISE(ABORT, 'test write failure'); END",
        );
        await expectLater(
          store.discount(approved, '25.10', 'Injected failure'),
          throwsA(isA<DatabaseException>()),
        );
        await store.db.close();
        store = await fresh();
        final persisted = (await store.quotations()).single;
        expect(persisted['current'], 934450);
        expect(persisted['status'], 'Approved');
        expect((await store.history(persisted['id'] as int)).length, 2);
      },
    );

    test(
      'Original and current PDFs are generated with distinct customer totals',
      () async {
        final original = await store.estimate(
          quote['original_estimate_id'] as int,
        );
        final pdf0 = await createPdf(
          quote,
          decode(original['cost']),
          0,
          quote['original'] as int,
          input(quote, 'original_date'),
          sample: true,
        );
        final latest = await createPdf(
          quote,
          decode(quote['cost']),
          2,
          quote['current'] as int,
          input(quote, 'updated'),
          sample: true,
        );
        expect(String.fromCharCodes(pdf0.take(5)), '%PDF-');
        expect(String.fromCharCodes(latest.take(5)), '%PDF-');
        expect(pdf0, isNot(equals(latest)));
      },
    );
  });
}
