import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/quotation.dart';
import 'package:joss_steel_mobile/stock.dart';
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
  test('New drafts default to ten percent material markup', () {
    expect(newDraft(1)['markup'], '10');
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  test('General estimates deduct 30 mm from curtain slats only', () {
    final cost = const Costing().calculate(bakery(1), referenceCatalog(true));
    final lines = rows(cost['lines']);
    expect(lines[0]['qty'], 98010);
    expect(lines[1]['qty'], 24000);
    expect(lines[0]['total'], 313632);
    expect(lines[1]['total'], 76800);
    expect(cost['materials'], 836332);
    expect(cost['markup'], 83633);
    expect(cost['quoted'], 950965);
  });

  test(
    'Report bakery fixture with two locks reconciles every line to ₱9,592.15',
    () {
      final draft = bakery(1)
        ..['extras'] = [
          {'code': 'LOCK', 'qty': '2'},
        ];
      final cost = const Costing().calculate(draft, referenceCatalog(true));
      expect(
        rows(cost['lines']).map(
          (line) => (line['code'], line['qty'], line['price'], line['total']),
        ),
        unorderedEquals([
          ('SLAT-04-PLAIN', 98010, 3200, 313632),
          ('SLAT-04-PLAIN', 24000, 3200, 76800),
          ('GUIDE-8FT', 2000, 25000, 50000),
          ('BOTTOM', 9800, 8000, 78400),
          ('SIDE-PLATE-13', 2000, 25000, 50000),
          ('BARREL-PIPE-S20', 1000, 65000, 65000),
          ('BARS-SQUARE-05', 1000, 45000, 45000),
          ('ROLLER', 4000, 15000, 60000),
          ('SPRING-I', 2000, 45000, 90000),
          ('LOCK', 2000, 7500, 15000),
        ]),
      );
      expect(cost['materials'], 843832);
      expect(cost['markup'], 84383);
      expect(cost['quoted'], 959215);
      final panel = rows(draft['panels']).single;
      panel['slats'] = '35';
      expect(
        rows(const Costing().calculate(draft, referenceCatalog(true))['lines'])
            .first['qty'],
        103950,
      );
      panel['slats'] = '0';
      expect(
        () => const Costing().calculate(draft, referenceCatalog(true)),
        throwsA(isA<RuleError>()),
      );
    },
  );

  test('Stock planning finds an exact two-piece residual layout and tracks full stock', () {
    final lengths = [6000, 2400, 2400, 1800, 1800, 1800, 1800];
    final bars = planStock(6000, [
      for (final (index, length) in lengths.indexed)
        (panel: index % 5 + 1, millimetres: length),
    ]);
    expect(bars, hasLength(3));
    expect(
      bars.expand((bar) => bar).map((cut) => cut.millimetres),
      unorderedEquals(lengths),
    );
    expect(
      bars.map(
        (bar) => 6000 - bar.fold<int>(0, (sum, cut) => sum + cut.millimetres),
      ),
      everyElement(0),
    );
    final large = planStock(
      6000,
      List.filled(21, (panel: 1, millimetres: 1700)),
    );
    expect(large, hasLength(7));
    expect(stockLength({'name': 'Galvanized channel 6 m', 'unit': 'pc'}), 6000);
    expect(
      stockLength({'name': 'Galvanized channel 6 mm', 'unit': 'pc'}),
      isNull,
    );
    expect(stockCutLength('0.1', 6000), 100);
    expect(stockCutLength('6', 6000), 6000);
    expect(() => stockCutLength('0.099', 6000), throwsA(isA<RuleError>()));
    expect(() => stockCutLength('6.001', 10000), throwsA(isA<RuleError>()));
  });

  for (final panels in [4, 5]) {
    test(
      '$panels unequal panels share tallest guides and consolidated overrides',
      () {
        final draft = newDraft(1)
          ..['panels'] = [
            for (var i = 0; i < panels; i++)
              newPanel()
                ..addAll({'height': i == 2 ? '2.9' : '2', 'width': '3'}),
          ]
          ..['openingWidth'] = '${panels * 3}'
          ..['openingHeight'] = '2.9'
          ..['shared'] = {'FOOTBOLT-1': 'omit', 'CENTER-PLATE': '7'};
        final cost = const Costing().calculate(draft, referenceCatalog(true));
        final lines = rows(cost['lines']);
        expect(
          lines
              .where((line) => line['code'] == 'GUIDE-10FT')
              .map((line) => line['panel']),
          [1, panels],
        );
        expect(
          lines.singleWhere(
            (line) => line['code'] == 'CENTER-GUIDE-10FT',
          )['qty'],
          (panels - 1) * 1000,
        );
        expect(
          lines.singleWhere((line) => line['code'] == 'CENTER-PLATE-13')['qty'],
          7000,
        );
        expect(
          lines.singleWhere((line) => line['code'] == 'FOOTBOLT')['qty'],
          (panels - 2) * 1000,
        );
      },
    );
  }

  test('Two panels validate the opening and pool cut-count overrides', () {
    final draft = newDraft(1)
      ..addAll({
        'openingWidth': '4.9',
        'openingHeight': '2',
        'panels': [
          for (var i = 0; i < 2; i++)
            newPanel()..addAll({'width': '3', 'height': '2'}),
        ],
      });
    final catalog = referenceCatalog(true);
    expect(
      () => const Costing().calculate(draft, catalog),
      throwsA(
        predicate(
          (Object error) => error.toString().contains(
            'Opening width must equal the combined panel width of 6 m',
          ),
        ),
      ),
    );
    draft['openingWidth'] = '6';
    var lines = rows(const Costing().calculate(draft, catalog)['lines']);
    int purchased(String code) =>
        lines.singleWhere((line) => line['code'] == code)['qty'] as int;
    expect(purchased('BARREL-PIPE-S20'), 1000);
    expect(purchased('BARS-SQUARE-05'), 2000);
    (rows(draft['panels']).first['cutCounts'] as RecordRow)['BARREL-PIPE-S20'] =
        '3';
    lines = rows(const Costing().calculate(draft, catalog)['lines']);
    expect(purchased('BARREL-PIPE-S20'), 2000);
  });

  test('Common costs follow frozen direct shares and zero-cost fallback uses panel area', () {
    final draft = newDraft(1)
      ..addAll({
        'openingWidth': '5',
        'openingHeight': '2',
        'panels': [
          for (final width in ['2', '3'])
            newPanel()..addAll({
              'width': width,
              'height': '2',
              'adjust': {for (final key in partNames.keys) key: 'omit'},
            }),
        ],
        'shared': {
          'FOOTBOLT': 'omit',
          'CENTER-GUIDE': 'omit',
          'CENTER-PLATE': 'omit',
        },
        'extras': [
          {'code': 'LOCK', 'qty': '1', 'panel': 1},
          {'code': 'LOCK', 'qty': '3', 'panel': 2},
          {'code': 'LOCK', 'qty': '2'},
        ],
      });
    final cost = const Costing().calculate(draft, referenceCatalog(true));
    expect(cost['panelWeights'], [11250, 33750]);
    expect(panelPrices(cost, 44999), [11250, 33749]);
    final zero = referenceCatalog(true)
        .map((row) => {...row, 'price': 0})
        .toList();
    draft['labor'] = '100';
    expect(panelPrices(const Costing().calculate(draft, zero), 10000), [
      4000,
      6000,
    ]);
  });

  test('Panel allocation distributes centavos by saved material shares', () {
    expect(
      panelPrices({
        'panelWeights': [1, 1, 1],
      }, 100),
      [34, 33, 33],
    );
    expect(
      panelPrices({
        'panelWeights': [2, 1, 1],
      }, 99),
      [49, 25, 25],
    );
    expect(
      panelPrices({
        'panelTotals': [20, 80],
      }, 75),
      [15, 60],
    );
  });

  test('Bad dimensions and missing prices are rejected; out-of-range spring requires a choice', () {
    final draft = bakery(1);
    final panel = rows(draft['panels']).single;
    panel['height'] = '0';
    expect(
      () => const Costing().calculate(draft, referenceCatalog(true)),
      throwsA(isA<RuleError>()),
    );
    panel.addAll({
      'height': '2',
      'width': '3',
      'spring': 'H',
      'springCount': 1,
    });
    final manual = rows(
      const Costing().calculate(draft, referenceCatalog(true))['lines'],
    );
    expect(
      manual.singleWhere((line) => line['code'] == 'SPRING-H')['qty'],
      1000,
    );
    expect(manual.singleWhere((line) => line['code'] == 'ROLLER')['qty'], 3000);
    panel.addAll({'width': '3.6', 'spring': ''});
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
    final missingPrice = referenceCatalog(false);
    missingPrice.firstWhere((row) => row['code'] == 'BOTTOM')['price'] = null;
    expect(
      () => const Costing().calculate(draft, missingPrice),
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
      ]
      ..['openingWidth'] = '6'
      ..['openingHeight'] = '2.9';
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
      lines.singleWhere((line) => line['code'] == 'CENTER-GUIDE-10FT')['qty'],
      2000,
    );
    expect(
      lines.singleWhere((line) => line['code'] == 'FOOTBOLT')['qty'],
      2000,
    );
  });

  test('Five panels share their stock and keep panel-specific costs', () {
    final draft = newDraft(1)
      ..addAll({
        'openingWidth': '10',
        'openingHeight': '2',
        'panels': [
          for (var i = 0; i < 5; i++)
            newPanel()..addAll({'height': '2', 'width': '2'}),
        ],
        'labor': '123.45',
        'expenses': '67.89',
        'markup': '12.34',
        'discount': '0.07',
        'extras': [
          {'code': 'LOCK', 'qty': '1', 'panel': 1},
          {'code': 'LOCK', 'qty': '2', 'panel': 5},
          {'code': 'CUSTOM-001', 'qty': '1', 'cutLength': '3', 'panel': 1},
          {'code': 'CUSTOM-001', 'qty': '1', 'cutLength': '3', 'panel': 5},
        ],
      });
    final catalog = [
      ...referenceCatalog(true),
      {
        'code': 'CUSTOM-001',
        'name': 'Custom stock',
        'unit': 'pc',
        'price': 12345,
        'stock_length_mm': 6000,
      },
    ];
    final cost = const Costing().calculate(draft, catalog);
    final lines = rows(cost['lines']);
    final pipe = lines.singleWhere((line) => line['code'] == 'BARREL-PIPE-S20');
    final bars = lines.singleWhere((line) => line['code'] == 'BARS-SQUARE-05');
    final stock = lines.singleWhere((line) => line['code'] == 'CUSTOM-001');
    expect(pipe['qty'], 2000);
    expect(bars['qty'], 4000);
    expect((bars['bars'] as List).expand(rows).length, 10);
    expect(stock['qty'], 1000);
    expect(rows((stock['bars'] as List).single).map((cut) => cut['panel']), [
      1,
      5,
    ]);
    expect(
      lines.singleWhere((line) => line['code'] == 'FOOTBOLT')['qty'],
      4000,
    );
    expect(
      lines
          .where((line) => line['code'] == 'LOCK')
          .map((line) => line['panel']),
      [1, 5],
    );
    final prices = panelPrices(cost, cost['quoted'] as int);
    expect(prices.length, 5);
    expect(prices.fold(0, (total, item) => total + item), cost['quoted']);
    expect(prices.last, greaterThan(prices.first));
    final revised = panelPrices(cost, (cost['quoted'] as int) - 117);
    expect(
      revised.fold(0, (total, item) => total + item),
      (cost['quoted'] as int) - 117,
    );
  });

  for (final withOverrides in [false, true]) {
    test(
      'Desktop unequal-panel BOM and centavo allocation (overrides: $withOverrides)',
      () {
        // Expected values were generated by the desktop calculator at 2c6ce6c.
        final first = newPanel()..addAll({'height': '2', 'width': '2'});
        final second = newPanel()..addAll({'height': '2', 'width': '3'});
        final draft = newDraft(1)
          ..addAll({
            'openingWidth': '5',
            'openingHeight': '2',
            'panels': [first, second],
            'labor': '300',
            'expenses': '100',
            'markup': '10',
          });
        if (withOverrides) {
          second['cutCounts'] = {'BARREL-PIPE-S20': '2', 'BARS-SQUARE-05': '1'};
          draft['extras'] = [
            {'code': 'CUSTOM-001', 'qty': '1', 'cutLength': '1', 'panel': 1},
            {'code': 'CUSTOM-001', 'qty': '1', 'cutLength': '3', 'panel': 2},
          ];
        }
        final catalog = [
          for (final material in referenceCatalog(true))
            {
              ...material,
              ...switch (material['code']) {
                'SPRING-E' => {'price': 41000},
                'CENTER-GUIDE-8FT' => {'price': 50000},
                _ => <String, Object?>{},
              },
            },
          {
            'code': 'CUSTOM-001',
            'name': 'Custom channel',
            'unit': 'pc',
            'stock_length_mm': 6000,
            'price': 12345,
          },
        ];
        final cost = const Costing().calculate(draft, catalog);
        expect(
          rows(cost['lines'])
              .map((l) => (l['code'], l['panel'], l['qty'], l['total'])),
          unorderedEquals([
            ('SLAT-04-PLAIN', 1, 65010, 208032),
            ('SLAT-04-PLAIN', 1, 16000, 51200),
            ('GUIDE-8FT', 1, 1000, 25000),
            ('BOTTOM', 1, 6600, 52800),
            ('SIDE-PLATE-13', 1, 1000, 25000),
            ('ROLLER', 1, 3000, 45000),
            ('SPRING-E', 1, 1000, 41000),
            ('SLAT-04-PLAIN', 2, 98010, 313632),
            ('SLAT-04-PLAIN', 2, 24000, 76800),
            ('GUIDE-8FT', 2, 1000, 25000),
            ('BOTTOM', 2, 9800, 78400),
            ('SIDE-PLATE-13', 2, 1000, 25000),
            ('ROLLER', 2, 4000, 60000),
            ('SPRING-I', 2, 2000, 90000),
            ('CENTER-GUIDE-8FT', 0, 1000, 50000),
            ('CENTER-PLATE-13', 0, 1000, 25000),
            ('FOOTBOLT', 0, 1000, 15000),
            (
              'BARREL-PIPE-S20',
              0,
              withOverrides ? 2000 : 1000,
              withOverrides ? 130000 : 65000,
            ),
            ('BARS-SQUARE-05', 0, 2000, 90000),
            if (withOverrides) ('CUSTOM-001', 0, 1000, 12345),
          ]),
        );
        final total = cost['quoted'] as int;
        expect(total, withOverrides ? 1623130 : 1538050);
        expect(
          panelPrices(cost, total),
          withOverrides ? [644140, 978990] : [616790, 921260],
        );
        expect(
          panelPrices(cost, total - 10000),
          withOverrides ? [640172, 972958] : [612780, 915270],
        );
      },
    );
  }

  test('Calculation rejects incompatible saved stock inputs', () {
    final draft = bakery(1);
    final panel = rows(draft['panels']).single;
    final catalog = [
      ...referenceCatalog(true),
      {
        'code': 'CUSTOM-001',
        'name': 'Custom channel',
        'unit': 'pc',
        'stock_length_mm': 6000,
        'price': 12345,
      },
      {
        'code': 'CUSTOM-002',
        'name': 'Custom bar',
        'unit': 'ft',
        'stock_length_mm': 6000,
        'price': 12345,
      },
    ];
    void rejects(String message) => expect(
      () => const Costing().calculate(draft, catalog),
      throwsA(
        isA<RuleError>().having((e) => e.message, 'message', contains(message)),
      ),
    );

    panel['cuts'] = {'BARREL-PIPE-S20': '2'};
    rejects(standardCutWidthError);
    panel['cuts'] = <String, Object?>{};
    final extra = <String, Object?>{
      'code': 'LOCK',
      'qty': '1',
      'panel': 1,
      'cutLength': '1',
    };
    draft['extras'] = [extra];
    rejects('Cut lengths require a 6 m stock material');
    extra['code'] = 'CUSTOM-002';
    rejects('priced per piece');
    extra.addAll({'code': 'CUSTOM-001', 'qty': '1.5'});
    rejects('whole number of stock cuts');
    extra.addAll({'qty': '1', 'panel': 0});
    rejects(stockCutPanelError);
    extra.addAll({'panel': 1, 'cutLength': '6.001'});
    rejects('stock cut length');
    extra['cutLength'] = '6';
    expect(
      rows(const Costing().calculate(draft, catalog)['lines']).last['qty'],
      1000,
    );
  });

  test(
    'New work and sample databases do not seed records automatically',
    () async {
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp(
        'mad-no-auto-seed-',
      );
      try {
        for (final sample in [false, true]) {
          final empty = await SteelStore.open(
            directory: directory.path,
            factory: databaseFactoryFfi,
            sample: sample,
          );
          try {
            expect(await empty.customers(), isEmpty);
            expect(await empty.projects(), isEmpty);
            expect(await empty.quotations(), isEmpty);
            expect(await empty.drafts(), isEmpty);
          } finally {
            await empty.db.close();
          }
        }
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  group('SQLite workflow', () {
    late Directory dir;
    late SteelStore store;
    late RecordRow quote;

    Future<SteelStore> fresh({bool sample = true}) => SteelStore.open(
      directory: dir.path,
      factory: databaseFactoryFfi,
      sample: sample,
      seedDemoData: sample,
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

    test(
      'Starter records add three linked customers and projects only once',
      () async {
        var primary = await fresh(sample: false);
        try {
          final existing = await primary.addCustomer(
            'Existing customer',
            '',
            '09171112222',
          );
          await primary.addProject(existing, 'Existing project', '', '');
          await primary.ensureStarterRecords();
          expect(await primary.customers(), hasLength(4));
          final projects = await primary.projects();
          expect(projects, hasLength(4));
          expect(
            projects.singleWhere(
              (row) => row['name'] == 'Suncrest Bakery Storefront',
            )['customer'],
            'Ana Reyes',
          );
          expect(
            projects.singleWhere(
              (row) => row['name'] == 'Santos Garage Door',
            )['customer'],
            'Miguel Santos',
          );
          expect(
            projects.singleWhere(
              (row) => row['name'] == 'Mendoza Shop Entrance',
            )['customer'],
            'Carla Mendoza',
          );
          await primary.db.close();
          primary = await fresh(sample: false);
          await primary.ensureStarterRecords();
          expect(await primary.customers(), hasLength(4));
          expect(await primary.projects(), projects);
          final removed = (await primary.customers()).singleWhere(
            (row) => row['name'] == 'Ana Reyes',
          );
          await primary.db.delete(
            'projects',
            where: 'customer_id = ?',
            whereArgs: [removed['id']],
          );
          await primary.deleteCustomer(removed);
          await primary.ensureStarterRecords();
          expect(await primary.customers(), hasLength(3));
          expect(await primary.projects(), hasLength(3));
        } finally {
          await primary.db.close();
        }
      },
    );

    test('A failed starter project write rolls back all starter data and can retry', () async {
      final primary = await fresh(sample: false);
      try {
        await primary.db.execute(
          "CREATE TRIGGER reject_starter BEFORE INSERT ON projects BEGIN SELECT RAISE(ABORT, 'injected starter failure'); END",
        );
        await expectLater(primary.ensureStarterRecords(), throwsException);
        expect(await primary.customers(), isEmpty);
        expect(await primary.projects(), isEmpty);
        expect(await primary.setting('starter-customers-v1'), isNull);
        await primary.db.execute('DROP TRIGGER reject_starter');
        await primary.ensureStarterRecords();
        expect(await primary.customers(), hasLength(3));
        expect(await primary.projects(), hasLength(3));
      } finally {
        await primary.db.close();
      }
    });

    test('Each starter project receives one quotation with frozen costs and no duplicates', () async {
      var primary = await fresh(sample: false);
      try {
        await primary.ensureStarterRecords();
        await primary.ensureStarterQuotations();
        final quotes = await primary.quotations();
        expect(quotes, hasLength(3));
        expect(quotes.map((row) => row['project_id']).toSet(), hasLength(3));
        final snapshots = <int, RecordRow>{};
        for (final quote in quotes) {
          expect(quote['status'], 'Awaiting feedback');
          expect(quote['revision'], 0);
          expect(quote['number'], 1);
          expect(quote['original'], quote['current']);
          expect(quote['current'] as int, greaterThan(0));
          expect(quote['remarks'], isEmpty);
          final cost = decode(quote['cost']);
          expect(cost['quoted'], quote['current']);
          expect(rows(cost['lines']), isNotEmpty);
          expect(primary.unverifiedWorkPrices(cost), isEmpty);
          final id = quote['estimate_id'] as int;
          snapshots[id] = await primary.estimate(id);
        }
        await primary.setPrice('BOTTOM', '90');
        await primary.db.close();
        primary = await fresh(sample: false);
        await primary.ensureStarterQuotations();
        expect(await primary.quotations(), quotes);
        for (final entry in snapshots.entries) {
          expect(await primary.estimate(entry.key), entry.value);
        }
        await primary.db.delete(
          'quotations',
          where: 'id = ?',
          whereArgs: [quotes.first['id']],
        );
        await primary.ensureStarterQuotations();
        expect(await primary.quotations(), hasLength(2));
      } finally {
        await primary.db.close();
      }
    });

    test(
      'Starter quotation failure rolls back estimates, numbering and marker',
      () async {
        final primary = await fresh(sample: false);
        try {
          await primary.ensureStarterRecords();
          await primary.db.execute(
            "CREATE TRIGGER reject_starter_quote BEFORE INSERT ON quotations BEGIN SELECT RAISE(ABORT, 'injected starter quotation failure'); END",
          );
          await expectLater(primary.ensureStarterQuotations(), throwsException);
          expect(await primary.quotations(), isEmpty);
          expect(await primary.db.query('estimates'), isEmpty);
          expect(
            (await primary.projects()).every((row) => row['next_quote'] == 0),
            isTrue,
          );
          expect(await primary.setting('starter-quotations-v1'), isNull);
          await primary.db.execute('DROP TRIGGER reject_starter_quote');
          await primary.ensureStarterQuotations();
          expect(await primary.quotations(), hasLength(3));
        } finally {
          await primary.db.close();
        }
      },
    );

    test('Sample and work records are isolated and sample revisions survive reopening', () async {
      final primary = await fresh(sample: false);
      expect(await primary.projects(), isEmpty);
      final byCode = {
        for (final row in await primary.materials()) row['code']: row,
      };
      for (final row in referenceCatalog(false)) {
        expect(byCode[row['code']], row);
      }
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

    test(
      'Fresh Harbor Crumb estimate matches the desktop BOM and both revisions',
      () async {
        const expected = [
          ('SLAT-04-PLAIN', 'm', 3200, 99000),
          ('SLAT-04-PLAIN', 'm', 3200, 24000),
          ('GUIDE-8FT', 'pc', 25000, 2000),
          ('BOTTOM', 'ft', 8000, 9800),
          ('SIDE-PLATE-13', 'pc', 25000, 2000),
          ('BARREL-PIPE-S20', 'pc', 65000, 1000),
          ('BARS-SQUARE-05', 'pc', 45000, 1000),
          ('ROLLER', 'pc', 15000, 4000),
          ('SPRING-I', 'pc', 45000, 2000),
          ('LOCK', 'pc', 7500, 1000),
        ];
        final project = quote['project_id'] as int;
        final draft = bakery(project)..['harborBenchmark'] = true;
        final (cost, catalog) = await store.previewQuotation(draft);
        for (final (code, unit, price, _) in expected.toSet()) {
          final entry = catalog.singleWhere((row) => row['code'] == code);
          expect(
            (entry['unit'], entry['price'], entry['temporary']),
            (unit, price, 0),
            reason: code,
          );
        }
        final lines = rows(cost['lines']);
        expect(
          lines.map(
            (row) => (row['code'], row['unit'], row['price'], row['qty']),
          ),
          unorderedEquals(expected),
        );
        expect(lines.every((row) => row['temporary'] != true), isTrue);
        expect(cost['materials'], 839500);
        expect(cost['markup'], 83950);
        expect(cost['labor'], 30000);
        expect(cost['expenses'], 1000);
        final id = await store.saveQuotation(draft, cost);
        Future<RecordRow> current() async =>
            (await store.quotations()).singleWhere((row) => row['id'] == id);
        final r0 = await current();
        expect((r0['revision'], r0['current']), (0, 954450));
        await store.discount(r0, '300', 'Desktop benchmark discount');
        final r1 = await current();
        expect((r1['revision'], r1['current']), (1, 924450));
        final revised = decode(r1['inputs'])
          ..addAll({'labor': '400', 'discount': '300'});
        final (review, _) = await store.previewQuotation(revised);
        await store.saveQuotation(
          revised,
          review,
          editing: r1,
          reason: 'After-hours labor',
        );
        final r2 = await current();
        expect((r2['revision'], r2['current']), (2, 934450));

        final primary = await fresh(sample: false);
        try {
          final customer = await primary.addCustomer(
            'Work customer',
            '',
            '09171234567',
          );
          final workProject = await primary.addProject(
            customer,
            'Harbor Crumb Storefront',
            '',
            '',
          );
          expect(workProject, project);
          for (final (code, _, price, _) in expected) {
            await primary.setPrice(code, decimalMoney(price));
          }
          final (workCost, _) = await primary.previewQuotation(
            bakery(workProject)..['harborBenchmark'] = true,
          );
          expect(workCost['quoted'], 950965);
          expect((await primary.quotations()), isEmpty);
          await store.setPrice('LOCK', '125');
          expect(
            (await primary.materials()).singleWhere(
              (row) => row['code'] == 'LOCK',
            )['price'],
            7500,
          );
        } finally {
          await primary.db.close();
        }
        await store.db.close();
        store = await fresh();
        final lock = (await store.materials()).singleWhere(
          (row) => row['code'] == 'LOCK',
        );
        expect((lock['price'], lock['temporary']), (12500, 0));
        final saved = decode(
          (await store.estimate(r0['estimate_id'] as int))['cost'],
        );
        expect(rows(saved['lines']), lines);
        expect((await current())['current'], 934450);
      },
    );

    for (final hasConvertedColumn in [false, true]) {
      test(
        'Version five upgrade supports converted column: $hasConvertedColumn',
        () async {
          var primary = await fresh(sample: false);
          try {
            final customer = await primary.addCustomer(
              'Upgrade customer',
              '',
              '09171234567',
            );
            final project = await primary.addProject(
              customer,
              'Upgrade project',
              '',
              '',
            );
            await primary.saveDraft(bakery(project));
            await primary.db.update(
              'materials',
              {'price': 9900, 'temporary': 1},
              where: 'code = ?',
              whereArgs: ['SLAT-04-COLOR'],
            );
            await primary.setPrice('ROLLER', '55');
            if (!hasConvertedColumn) {
              await primary.db.execute(
                'ALTER TABLE drafts DROP COLUMN converted_quote_id',
              );
            }
            await primary.db.setVersion(5);
            await primary.db.close();
            primary = await fresh(sample: false);
            expect(await primary.db.getVersion(), 8);
            expect(await primary.drafts(), hasLength(1));
            expect(await primary.drafts(converted: true), isEmpty);
            final catalog = {
              for (final row in await primary.materials()) row['code']: row,
            };
            expect(catalog['SLAT-04-COLOR']!['price'], 9900);
            expect(catalog['SLAT-04-COLOR']!['temporary'], 0);
            expect(catalog['ROLLER']!['price'], 5500);
            await primary.setPrice('SLAT-04-COLOR', '44');
            await primary.db.close();
            primary = await fresh(sample: false);
            expect(
              (await primary.materials()).singleWhere(
                (row) => row['code'] == 'SLAT-04-COLOR',
              )['price'],
              4400,
            );
          } finally {
            await primary.db.close();
          }
        },
      );
    }

    test('Version one workspace upgrades in place without recalculating saved history', () async {
      final savedDrafts = await store.drafts();
      final savedHistory = await store.history(quote['id'] as int);
      final savedEstimate = await store.estimate(quote['estimate_id'] as int);
      await store.setPrice('BARREL-PIPE-S20', '987.65');
      await store.db.execute(
        'ALTER TABLE materials DROP COLUMN stock_length_mm',
      );
      await store.db.execute('ALTER TABLE estimates DROP COLUMN document');
      await store.db.execute('ALTER TABLE estimates DROP COLUMN rule_version');
      await store.db.execute(
        'ALTER TABLE drafts DROP COLUMN converted_quote_id',
      );
      await store.db.setVersion(1);
      await store.db.close();
      store = await fresh();
      expect(await store.db.getVersion(), 8);
      expect(await store.drafts(), savedDrafts);
      expect(await store.history(quote['id'] as int), savedHistory);
      expect(await store.estimate(quote['estimate_id'] as int), {
        ...savedEstimate,
        // Schema-one documents had no business-profile snapshot to recover.
        'document': jsonEncode(
          decode(savedEstimate['document'])..remove('business'),
        ),
      });
      final pipe = (await store.materials()).singleWhere(
        (line) => line['code'] == 'BARREL-PIPE-S20',
      );
      expect(pipe['stock_length_mm'], 6000);
      expect(pipe['price'], 98765);
      await store.addMaterial(
        'BARS',
        'Custom tube',
        'pc',
        '425',
        stockLengthMetres: '6',
      );
      final custom = (await store.materials()).singleWhere(
        (line) => line['name'] == 'Custom tube',
      );
      expect(custom['stock_length_mm'], 6000);
    });

    test('Version seven copies DAD rates and preserves manual prices and sample data', () async {
      var primary = await fresh(sample: false);
      try {
        expect(
          (await primary.materials()).every((row) => row['price'] != null),
          isTrue,
        );
        await primary.setPrice('BOTTOM', '77');
        await primary.db.update(
          'materials',
          {'price': null, 'temporary': 0},
          where: 'code = ?',
          whereArgs: ['SPRING-H'],
        );
        await primary.db.update(
          'materials',
          {'price': 99900, 'temporary': 1},
          where: 'code = ?',
          whereArgs: ['GUIDE-14FT'],
        );
        final sampleBefore = await store.materials();
        await primary.db.setVersion(6);
        await primary.db.close();
        primary = await fresh(sample: false);
        final catalog = {
          for (final row in await primary.materials()) row['code']: row,
        };
        expect(catalog['BOTTOM']!['price'], 7700);
        expect(catalog['BOTTOM']!['temporary'], 0);
        expect(catalog['SPRING-H']!['price'], 70000);
        expect(catalog['SPRING-H']!['temporary'], 0);
        expect(catalog['GUIDE-14FT']!['price'], 99900);
        expect(catalog['GUIDE-14FT']!['temporary'], 0);
        expect(await store.materials(), sampleBefore);
        await primary.setPrice('SPRING-H', '720');
        await primary.db.close();
        primary = await fresh(sample: false);
        expect(
          (await primary.materials()).singleWhere(
            (row) => row['code'] == 'SPRING-H',
          )['price'],
          72000,
        );
      } finally {
        await primary.db.close();
      }
    });

    test('Legacy upgrade preserves existing prices, fills missing rates and verifies demonstration prices', () async {
      var primary = await fresh(sample: false);
      try {
        final customer = await primary.addCustomer(
          'Work customer',
          '',
          '09171234567',
        );
        final project = await primary.addProject(
          customer,
          'Storefront',
          '',
          '',
        );
        final draft = bakery(project);
        for (final row in referenceCatalog(true)) {
          await primary.setPrice(
            input(row, 'code'),
            decimalMoney(row['price'] as int),
          );
        }
        final (oldCost, _) = await primary.previewQuotation(draft);
        await primary.saveQuotation(draft, oldCost);
        final quotation = (await primary.quotations()).single;
        final estimateId = quotation['estimate_id'] as int;
        final snapshot = await primary.estimate(estimateId);
        await primary.addMaterial('EXTRA', 'Custom hardware', 'pc', '');
        await primary.addMaterial(
          'STOCK',
          'Legacy channel',
          'pc',
          '123.45',
          stockLengthMetres: '6',
        );
        await primary.db.update(
          'materials',
          {'stock_length_mm': 10000},
          where: 'code = ?',
          whereArgs: ['STOCK-001'],
        );
        final legacyDraft = bakery(project)
          ..['extras'] = [
            {'code': 'STOCK-001', 'qty': '1', 'panel': 1, 'cutLength': '3'},
          ];
        await primary.saveDraft(legacyDraft);
        for (final row in referenceCatalog(true)) {
          await primary.db.update(
            'materials',
            {'price': row['price'], 'temporary': 1},
            where: 'code = ?',
            whereArgs: [row['code']],
          );
        }
        await primary.setPrice('ROLLER', '123.45');
        await primary.setPrice('LOCK', '0');
        await primary.setPrice('GUIDE-8FT', '');
        await store.setPrice('SLAT-04-PLAIN', '96');
        await primary.db.execute(
          'ALTER TABLE drafts DROP COLUMN converted_quote_id',
        );
        await primary.db.setVersion(4);
        await primary.db.close();
        primary = await fresh(sample: false);

        final catalog = {
          for (final row in await primary.materials()) row['code']: row,
        };
        for (final sample in referenceCatalog(true)) {
          final code = sample['code'];
          final actual = catalog[code]!;
          final expected = (
            code == 'ROLLER'
                ? 12345
                : code == 'LOCK'
                ? 0
                : code == 'GUIDE-8FT'
                ? confirmedWorkshopPrices[code]
                : sample['price'],
            0,
          );
          expect(
            (actual['price'], actual['temporary']),
            expected,
            reason: '$code',
          );
        }
        expect(catalog['EXTRA-001']?['price'], isNull);
        expect(catalog['STOCK-001']?['stock_length_mm'], 10000);
        final reopenedDraft = (await primary.drafts()).single;
        await expectLater(
          primary.previewQuotation(decode(reopenedDraft['inputs'])),
          throwsA(
            isA<RuleError>().having(
              (e) => e.message,
              'message',
              contains('must be 6 m stock'),
            ),
          ),
        );
        expect(await primary.estimate(estimateId), snapshot);
        expect(
          (await primary.quotations()).single['current'],
          oldCost['quoted'],
        );
        final (preview, _) = await primary.previewQuotation(draft);
        expect(primary.unverifiedWorkPrices(preview), isEmpty);
        await primary.saveQuotation(draft, preview);
        expect(await primary.quotations(), hasLength(2));
        await primary.setPrice('SLAT-04-PLAIN', '96');
        await primary.setPrice('BOTTOM', '90');
        final (confirmed, _) = await primary.previewQuotation(draft);
        await primary.saveQuotation(draft, confirmed);
        expect(await primary.quotations(), hasLength(3));
      } finally {
        await primary.db.close();
      }
    });

    test('Legacy price flags permit discounts and revisions without changing original history', () async {
      final work = await fresh(sample: false);
      addTearDown(work.db.close);
      final customer = await work.addCustomer(
        'Legacy customer',
        '',
        '09171234567',
      );
      final project = await work.addProject(customer, 'Old storefront', '', '');
      final draft = bakery(project);
      for (final row in referenceCatalog(true)) {
        await work.setPrice(
          input(row, 'code'),
          decimalMoney(row['price'] as int),
        );
      }
      final (cost, _) = await work.previewQuotation(draft);
      final id = await work.saveQuotation(draft, cost);
      final quote = (await work.quotations()).single;
      final originalId = quote['estimate_id'] as int;
      rows(cost['lines']).first['temporary'] = true;
      await work.db.update(
        'estimates',
        {'cost': jsonEncode(cost)},
        where: 'id = ?',
        whereArgs: [originalId],
      );
      final archived = await work.estimate(originalId);
      final legacy = (await work.quotations()).single;
      expect(
        work.previewDiscount(legacy, '100', 'Customer request'),
        (legacy['current'] as int) - 10000,
      );
      await work.discount(legacy, '100', 'Customer request');
      expect(await work.history(id), hasLength(1));
      final discountedLegacy = (await work.quotations()).single;
      await work.setPrice('SLAT-04-PLAIN', '33');
      final (reviewed, _) = await work.previewQuotation(draft);
      await work.saveQuotation(
        draft,
        reviewed,
        editing: discountedLegacy,
        reason: 'Reviewed approved rates',
      );
      final revised = (await work.quotations()).single;
      await work.discount(revised, '100', 'Customer request');
      final discounted = (await work.quotations()).single;
      expect(discounted['current'], (reviewed['quoted'] as int) - 10000);
      expect(discounted['original'], cost['quoted']);
      expect(discounted['revision'], 3);
      expect(await work.estimate(originalId), archived);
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
        '09172345678',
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
      final unused = await store.addCustomer(
        'Unused test customer',
        '',
        '09171234567',
      );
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
      expect(saved['original'], 955965);
      expect((await store.drafts()).where((d) => d['id'] == draftId), isEmpty);
      final archived = (await store.drafts(converted: true)).single;
      expect(
        (
          archived['id'],
          archived['project_id'],
          archived['converted_quote_id'],
        ),
        (draftId, project, id),
      );
      expect((await store.draftHistory(draftId)).map((row) => row['number']), [
        2,
        1,
      ]);
      await expectLater(
        store.saveDraft(input, loaded: latest),
        throwsA(isA<RuleError>()),
      );
    });

    test(
      'Catalog edits invalidate stale previews and preserve saved line prices',
      () async {
        final draft = bakery(quote['project_id'] as int);
        final (cost, _) = await store.previewQuotation(draft);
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
        final (repriced, _) = await store.previewQuotation(draft);
        expect(repriced['quoted'], 956465);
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
      expect(saved['status'], revisedStatus);
      expect(saved['current'], 924450);
      expect(
        (await store.history(saved['id'] as int)).first['reason'],
        'Final change',
      );
    });

    test('Project edits preserve finalized PDF details and discounts retain their estimate', () async {
      final projectId = quote['project_id'] as int;
      final project = (await store.projects()).singleWhere(
        (row) => row['id'] == projectId,
      );
      final customer = (await store.customers()).singleWhere(
        (row) => row['id'] == project['customer_id'],
      );
      final draft = bakery(projectId);
      final (cost, _) = await store.previewQuotation(draft);
      final id = await store.saveQuotation(draft, cost);
      Future<RecordRow> current() async =>
          (await store.quotations()).singleWhere((row) => row['id'] == id);
      final r0 = await current();
      final firstEstimate = await store.estimate(r0['estimate_id'] as int);
      expect(firstEstimate['rule_version'], currentRuleVersion);
      await expectLater(
        store.updateProject(project, '', '', ''),
        throwsA(isA<RuleError>()),
      );
      await store.updateProject(
        project,
        'New storefront name',
        'New Company',
        'New address',
      );
      await expectLater(
        store.updateProject(project, 'Stale edit', '', ''),
        throwsA(isA<RuleError>()),
      );
      await store.updateCustomer(
        customer,
        'New customer name',
        'new@example.test',
        '09991234567',
      );
      final renamed = await current();
      expect(renamed['project_name'], project['name']);
      expect(
        (await store.projects()).singleWhere(
          (row) => row['id'] == projectId,
        )['name'],
        'New storefront name',
      );
      final historical = quotationDocument(renamed, firstEstimate);
      expect(historical['project_name'], project['name']);
      expect(historical['address'], project['address']);
      expect(historical['customer'], customer['name']);
      expect(historical['email'], customer['email']);

      await store.feedback(renamed, 'Approved', '');
      await store.discount(await current(), '100', 'First discount');
      await store.discount(await current(), '50', 'Second discount');
      final discounted = await current();
      expect(
        (discounted['status'], discounted['remarks']),
        (revisedStatus, ''),
      );
      expect(discounted['estimate_id'], r0['estimate_id']);
      expect(discounted['current'], 935965);
      expect(decode(discounted['cost'])['quoted'], 950965);
      await store.feedback(discounted, 'Approved', '');
      final revision = decode(discounted['inputs'])
        ..addAll({'labor': '400', 'discount': '150'});
      final (preview, _) = await store.previewQuotation(revision);
      await store.saveQuotation(
        revision,
        preview,
        editing: await current(),
        reason: 'After-hours work',
      );
      final revised = await current();
      expect(
        (revised['revision'], revised['status'], revised['current']),
        (3, revisedStatus, 945965),
      );
      final latest = await store.estimate(revised['estimate_id'] as int);
      expect(
        quotationDocument(revised, latest)['project_name'],
        'New storefront name',
      );
      expect(
        quotationDocument(revised, latest)['customer'],
        'New customer name',
      );
      expect((await store.history(id)).map((row) => row['amount']), [
        945965,
        935965,
        940965,
      ]);
      expect(await store.estimate(firstEstimate['id'] as int), firstEstimate);
      final pdf = await createPdf(
        historical,
        decode(firstEstimate['cost']),
        0,
        r0['original'] as int,
        input(r0, 'original_date'),
        sample: true,
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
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
