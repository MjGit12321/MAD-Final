import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/editor.dart';
import 'package:joss_steel_mobile/main.dart';
import 'package:joss_steel_mobile/quotation.dart';
import 'package:joss_steel_mobile/store.dart';
import 'package:joss_steel_mobile/theme.dart';
import 'package:joss_steel_mobile/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RecordRow auditDraft(int project) => newDraft(project)
  ..addAll({
    'openingWidth': '3',
    'openingHeight': '2',
    'panels': [
      newPanel()..addAll({'width': '3', 'height': '2'}),
    ],
  });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late SteelStore store;
  late int project;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('mad-logic-audit-');
    store = await SteelStore.open(
      directory: directory.path,
      factory: databaseFactoryFfi,
    );
    final customer = await store.addCustomer(
      'Audit customer',
      'audit@example.test',
      '09170000001',
    );
    project = await store.addProject(
      customer,
      'Audit project',
      'Original company',
      'Original address',
    );
  });
  tearDown(() async {
    await store.db.close();
    await directory.delete(recursive: true);
  });

  Future<RecordRow> save({RecordRow? fromDraft}) async {
    final draft = auditDraft(project);
    final (cost, _) = await store.previewQuotation(draft);
    final id = await store.saveQuotation(draft, cost, fromDraft: fromDraft);
    return (await store.quotations()).singleWhere((q) => q['id'] == id);
  }

  test('Reject unsupported specifications and fixed-opening mismatch', () {
    final invalid = <RecordRow>[
      for (final thickness in ['04', '0..4', '0.6'])
        auditDraft(project)
          ..['panels'] = [
            newPanel()
              ..addAll({'width': '3', 'height': '2', 'thickness': thickness}),
          ],
      auditDraft(project)..['plate'] = 12,
      auditDraft(project)..['plate'] = '13',
      auditDraft(project)..['openingWidth'] = '4',
      auditDraft(project)..['openingHeight'] = '1.9',
      for (final fields in [
        {'color': 'Red'},
        {'width': '0'},
        {'height': '-2'},
        {'width': 'NaN'},
      ])
        auditDraft(project)
          ..['panels'] = [
            newPanel()..addAll({'width': '3', 'height': '2', ...fields}),
          ],
    ];
    for (final draft in invalid) {
      expect(
        () => const Costing().calculate(draft, referenceCatalog(true)),
        throwsA(isA<RuleError>()),
        reason: jsonEncode(draft),
      );
    }
    final legacy = auditDraft(project)
      ..['openingWidth'] = ''
      ..['openingHeight'] = '';
    expect(
      const Costing().calculate(legacy, referenceCatalog(true)),
      isNotEmpty,
    );
  });

  test('Reject invalid stock quantities, cuts and orphan assignments', () {
    for (final extra in [
      {'code': 'BARREL-PIPE-S20', 'qty': '1.5', 'panel': 1},
      {'code': 'BARREL-PIPE-S20', 'qty': '1.5', 'panel': 1, 'cutLength': '2'},
      {'code': 'BARREL-PIPE-S20', 'qty': '1', 'panel': 1, 'cutLength': '6.01'},
      {'code': 'BARREL-PIPE-S20', 'qty': '1', 'panel': 1, 'cutLength': '-1'},
      {'code': 'ROLLER', 'qty': '1', 'panel': 1, 'cutLength': '1'},
      {'code': 'FOOTBOLT', 'qty': '1', 'panel': 2},
    ]) {
      final draft = auditDraft(project)..['extras'] = [extra];
      expect(
        () => const Costing().calculate(draft, referenceCatalog(true)),
        throwsA(isA<RuleError>()),
        reason: jsonEncode(extra),
      );
    }
  });

  test('Draft conversion is atomic and cannot be repeated or stale', () async {
    final draft = auditDraft(project);
    await store.saveDraft(draft);
    final stale = (await store.drafts()).single;
    await store.saveDraft(draft, loaded: stale);
    final (cost, _) = await store.previewQuotation(draft);
    await expectLater(
      store.saveQuotation(draft, cost, fromDraft: stale),
      throwsA(isA<RuleError>()),
    );
    expect(await store.quotations(), isEmpty);
    expect(await store.db.query('estimates'), isEmpty);
    expect((await store.projects()).single['next_quote'], 0);
    final current = (await store.drafts()).single;
    final quote = await save(fromDraft: current);
    expect(quote['status'], 'Awaiting feedback');
    expect(await store.drafts(), isEmpty);
    await expectLater(
      store.saveQuotation(draft, cost, fromDraft: current),
      throwsA(isA<RuleError>()),
    );
    expect(await store.quotations(), hasLength(1));
    expect(await store.db.query('estimates'), hasLength(1));
    expect((await store.projects()).single['next_quote'], 1);
    expect(await store.draftHistory(current['id'] as int), hasLength(2));
    final records = await store.savedRecords();
    expect(records.where((r) => r['kind'] == 'previous_draft'), hasLength(2));
    expect(records.every((r) => r['quotation_date'] != null), isTrue);
  });

  test(
    'Revisions preserve remarks and original amounts; stale changes fail',
    () async {
      final original = await save();
      await store.feedback(
        original,
        'For revision',
        'Keep the original finish',
      );
      var current = (await store.quotations()).single;
      await expectLater(
        store.discount(original, '1', 'Old record'),
        throwsA(isA<RuleError>()),
      );
      for (final amount in ['0', '-1', '999999999']) {
        expect(
          () => store.previewDiscount(current, amount, 'Adjustment'),
          throwsA(isA<RuleError>()),
        );
      }
      await store.discount(current, '1.01', 'Customer discount');
      current = (await store.quotations()).single;
      expect(current['status'], revisedStatus);
      expect(current['remarks'], 'Keep the original finish');
      expect(current['current'], (original['current'] as int) - 101);
      final draft = auditDraft(project)..['labor'] = '250';
      final (cost, _) = await store.previewQuotation(draft);
      await store.saveQuotation(
        draft,
        cost,
        editing: current,
        reason: 'Labor revised',
      );
      current = (await store.quotations()).single;
      expect(current['remarks'], 'Keep the original finish');
      expect(current['original'], original['original']);
      final history = await store.history(current['id'] as int);
      expect(history[0]['previous'], (original['current'] as int) - 101);
      expect(history[1]['previous'], original['current']);
      await expectLater(
        store.feedback(original, 'Approved', 'stale'),
        throwsA(isA<RuleError>()),
      );
    },
  );

  test(
    'Saved snapshots, dates and amounts survive edits and database reopen',
    () async {
      final quote = await save();
      final customer = (await store.customers()).single;
      final projectRow = (await store.projects()).single;
      await store.updateCustomer(
        customer,
        'Changed customer',
        'new@example.test',
        '09170000002',
      );
      await store.updateProject(
        projectRow,
        'Changed project',
        'Changed company',
        'Changed address',
      );
      await store.db.update('quotations', {'updated': '2099-01-01T00:00:00Z'});
      final saved = (await store.quotations()).single;
      for (final key in [
        'customer',
        'project_name',
        'company',
        'address',
        'email',
        'phone',
        'original',
        'current',
        'cost',
      ]) {
        expect(saved[key], quote[key], reason: key);
      }
      expect(saved['quotation_date'], quote['quotation_date']);
      expect(saved['quotation_date'], isNot(saved['updated']));
      expect(
        (await store.savedRecords()).single['quotation_date'],
        quote['quotation_date'],
      );
      await store.db.close();
      store = await SteelStore.open(
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      expect((await store.quotations()).single, saved);
      expect(await store.customers(), hasLength(1));
    },
  );

  test(
    'Original and revised PDF documents use saved costing and snapshots',
    () async {
      final original = await save();
      final cost = decode(original['cost']);
      final originalPdf = await createPdf(
        original,
        cost,
        0,
        original['original'] as int,
        original['quotation_date'] as String,
        sample: false,
      );
      await store.discount(original, '1.01', 'Discount');
      final revised = (await store.quotations()).single;
      final revisedPdf = await createPdf(
        revised,
        decode(revised['cost']),
        1,
        revised['current'] as int,
        revised['quotation_date'] as String,
        sample: false,
      );
      expect(ascii.decode(originalPdf.take(5).toList()), '%PDF-');
      expect(ascii.decode(revisedPdf.take(5).toList()), '%PDF-');
      expect(originalPdf, isNot(orderedEquals(revisedPdf)));
      expect(
        panelPrices(cost, revised['current'] as int).reduce((a, b) => a + b),
        revised['current'],
      );
      final records = await store.savedRecords();
      expect(
        records.singleWhere((r) => r['kind'] == 'previous')['amount'],
        original['original'],
      );
      expect(
        records.singleWhere((r) => r['kind'] == 'saved')['amount'],
        revised['current'],
      );
    },
  );

  testWidgets(
    'Reducing panels keeps added quantities and cut assignments valid',
    (tester) async {
      final form = auditDraft(project)
        ..['panels'] = [
          for (var i = 0; i < 3; i++)
            newPanel()..addAll({'width': '1', 'height': '2'}),
        ]
        ..['extras'] = [
          {
            'code': 'BARREL-PIPE-S20',
            'qty': '2',
            'panel': 3,
            'cutLength': '1.2',
          },
          {'code': 'FOOTBOLT', 'qty': '2', 'panel': 0},
        ];
      final data = (await tester.runAsync(
        () => Future.wait([store.projects(), store.materials()]),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: QuoteEditor(
            store: store,
            projects: data[0],
            catalog: data[1],
            draft: {'id': 999, 'version': 1, 'inputs': jsonEncode(form)},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(QuoteEditor));
      for (final count in [2, 1]) {
        state.changePanelCount(count);
        await tester.pumpAndSettle();
        final extras = rows(state.form['extras']);
        expect(extras[0]['panel'], count);
        expect(extras[0]['qty'], '2');
        expect(extras[0]['cutLength'], '1.2');
        expect(extras[1]['panel'], 0);
        expect(state.form['openingWidth'], '3');
        expect(
          const Costing().calculate(state.form as RecordRow, data[1]),
          isNotEmpty,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Navigation retains independent queries and active filters', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(
          store: store,
          theme: ThemeMode.light,
          onTheme: (_) async {},
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(Workspace));
    state.search = 'dashboard query';
    state.go(1);
    state.search = 'project query';
    state.customerFilter = (await tester.runAsync(store.customers))!
        .single['id'];
    state.go(2, project: project);
    state.go(3);
    state.search = 'steel';
    state.go(0);
    expect(state.search, 'dashboard query');
    state.go(1);
    expect(state.search, 'project query');
    expect(state.customerFilter, isNotNull);
    state.go(2);
    expect(state.projectFilter, project);
    expect(state.quotationCustomerFilter, isNotNull);
    state.go(3);
    expect(state.search, 'steel');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Material controls align and category dialog scrolls above keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: steelTheme(Brightness.light),
          home: Workspace(
            store: store,
            theme: ThemeMode.light,
            onTheme: (_) async {},
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(Workspace));
      state.go(3);
      await tester.pumpAndSettle();
      final price = tester.getRect(
        find.byKey(const ValueKey('material-unit-price')),
      );
      final picker = tester.getRect(
        find.byKey(const ValueKey(('control', 'Material', ''))),
      );
      final save = tester.getRect(
        find.byKey(const ValueKey('save-material-price')),
      );
      expect(price.height, picker.height);
      expect(price.height, save.height);
      expect(price.top, picker.top);
      expect(price.top, save.top);
      final Future<void> dialog = state.material();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(('Category', 'BARS'))), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Category code'), findsNothing);
      await tester.tap(find.widgetWithText(TextField, 'Material name'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final lastField = find.widgetWithText(
        TextField,
        'Stock length in metres (optional)',
      );
      await tester.ensureVisible(lastField);
      await tester.pumpAndSettle();
      expect(tester.getRect(lastField).bottom, lessThanOrEqualTo(400));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await dialog;
    },
  );

  testWidgets('Stock plans expose compact per-piece cut rows', (tester) async {
    final cost = const Costing().calculate(
      auditDraft(project),
      referenceCatalog(true),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: steelTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(child: MaterialBreakdown(cost)),
        ),
      ),
    );
    final title = find.text('Schedule 20 barrel pipe (6 m)').last;
    await tester.ensureVisible(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('Piece 1'), findsOneWidget);
    expect(find.text('Panel 1'), findsOneWidget);
    expect(find.textContaining('Required 3 m'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
