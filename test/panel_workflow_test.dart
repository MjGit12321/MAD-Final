import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/editor.dart';
import 'package:joss_steel_mobile/stock.dart';
import 'package:joss_steel_mobile/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RecordRow opening(List<int> widths) => newDraft(1)
  ..addAll({
    'openingWidth': quantity(widths.fold<int>(0, (sum, width) => sum + width)),
    'openingHeight': '2',
    'panels': [
      for (final width in widths)
        newPanel()..addAll({'width': quantity(width), 'height': '2'}),
    ],
  });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (var count = 1; count <= 5; count++) {
    test('$count panels match DAD takeoff, pooled stock and exact totals', () {
      final input = opening(List.filled(count, 1500))
        ..addAll({'labor': '300', 'expenses': '10', 'discount': '0.07'});
      final cost = const Costing().calculate(input, referenceCatalog(true));
      final lines = rows(cost['lines']);
      RecordRow byCode(String code) =>
          lines.singleWhere((row) => row['code'] == code);
      for (var panel = 1; panel <= count; panel++) {
        expect(
          lines.singleWhere(
            (row) =>
                row['panel'] == panel && inputName(row).startsWith('Slats —'),
          )['qty'],
          48510,
        );
        expect(
          lines.singleWhere(
            (row) => row['panel'] == panel && row['code'] == 'SPRING-I',
          )['qty'],
          1000,
        );
        expect(
          lines.singleWhere(
            (row) => row['panel'] == panel && row['code'] == 'ROLLER',
          )['qty'],
          3000,
        );
      }
      expect(byCode('BARREL-PIPE-S20')['qty'], ((count + 3) ~/ 4) * 1000);
      expect(byCode('BARS-SQUARE-05')['qty'], ((count + 1) ~/ 2) * 1000);
      expect(
        lines
            .where((row) => row['code'] == 'GUIDE-8FT')
            .fold<int>(0, (sum, row) => sum + (row['qty'] as int)),
        2000,
      );
      expect(
        lines
            .where((row) => row['code'] == 'SIDE-PLATE-13')
            .fold<int>(0, (sum, row) => sum + (row['qty'] as int)),
        2000,
      );
      for (final code in ['CENTER-GUIDE-8FT', 'CENTER-PLATE-13', 'FOOTBOLT']) {
        if (count == 1)
          expect(lines.where((row) => row['code'] == code), isEmpty);
        else
          expect(byCode(code)['qty'], (count - 1) * 1000);
      }
      final materialTotal = lines.fold<int>(
        0,
        (sum, line) => sum + (line['total'] as int),
      );
      expect(cost['materials'], materialTotal);
      expect(cost['markup'], roundRatio(materialTotal, 10));
      expect(
        cost['quoted'],
        materialTotal + (cost['markup'] as int) + 31000 - 7,
      );
      expect(
        panelPrices(
          cost,
          cost['quoted'] as int,
        ).fold<int>(0, (sum, price) => sum + price),
        cost['quoted'],
      );
    });
  }

  for (final (cut, pieces) in [(1500, 1), (3000, 2), (4000, 3)]) {
    test(
      'Added angle bars pool $cut mm cuts by actual fit ($pieces pieces)',
      () {
        final draft = opening([1500, 1500, 1500])
          ..['extras'] = [
            for (var panel = 1; panel <= 3; panel++)
              {
                'code': 'BARS-999',
                'qty': '1',
                'cutLength': quantity(cut),
                'panel': panel,
              },
          ];
        final cost = const Costing().calculate(draft, [
          ...referenceCatalog(true),
          {
            'code': 'BARS-999',
            'category': 'BARS',
            'name': 'Angle bar QA',
            'unit': 'pc',
            'price': 60000,
          },
        ]);
        final line = rows(cost['lines'])
            .singleWhere((row) => row['code'] == 'BARS-999');
        expect(line['qty'], pieces * 1000);
        expect(line['total'], pieces * 60000);
        expect((line['bars'] as List).expand(rows).length, 3);
        for (final bar in line['bars'] as List) {
          expect(
            rows(bar).fold<int>(0, (sum, cut) => sum + (cut['mm'] as int)),
            lessThanOrEqualTo(6000),
          );
        }
      },
    );
  }

  test('Additional stock matches DAD classification without classifying bottom bars', () {
    expect(
      stockLength({'category': 'BARS', 'name': 'Angle bar', 'unit': 'pc'}),
      6000,
    );
    expect(stockLength({'name': 'GI pipe', 'unit': 'pc'}), 6000);
    expect(
      stockLength({'category': 'BARS', 'name': 'Bottom bar', 'unit': 'pc'}),
      isNull,
    );
    expect(
      stockLength({'category': 'BARS', 'name': 'Angle bar', 'unit': 'ft'}),
      isNull,
    );
  });

  test(
    'Residual optimization reuses offcuts and rejects cuts that cannot fit',
    () {
      final cuts = [2400, 2400, 1800, 1800, 1800, 1800];
      final plan = planStock(6000, [
        for (final cut in cuts) (panel: 1, millimetres: cut),
      ]);
      expect(plan.length, 2);
      expect(
        plan.expand((bar) => bar).map((cut) => cut.millimetres).toList()
          ..sort(),
        List<int>.of(cuts)..sort(),
      );
      expect(
        () => planStock(6000, [(panel: 1, millimetres: 6001)]),
        throwsArgumentError,
      );
      expect(
        () => planStock(6000, [(panel: 1, millimetres: 0)]),
        throwsArgumentError,
      );
    },
  );

  test('Independent specifications and saved overrides recalculate without duplicating supports', () {
    final draft = opening([1000, 2000, 1500]);
    final panels = rows(draft['panels']);
    panels[1].addAll({
      'thickness': '0.5',
      'color': 'Blue',
      'spring': 'E',
      'springCount': 1,
    });
    panels[0]['slats'] = '40';
    (panels[2]['adjust'] as RecordRow)['BOTTOM'] = '5.5';
    final cost = const Costing().calculate(draft, referenceCatalog(true));
    expect(
      rows(cost['lines'])
          .where((row) => row['panel'] == 2 && row['code'] == 'SLAT-05-COLOR')
          .length,
      2,
    );
    expect(
      rows(cost['lines']).singleWhere(
        (row) => row['panel'] == 2 && row['code'] == 'SPRING-E',
      )['qty'],
      1000,
    );
    expect(
      rows(cost['lines']).singleWhere(
        (row) => row['panel'] == 2 && row['code'] == 'ROLLER',
      )['qty'],
      3000,
    );
    expect(
      rows(cost['lines']).singleWhere(
        (row) => row['panel'] == 1 && inputName(row).startsWith('Slats —'),
      )['qty'],
      38800,
    );
    expect(
      rows(cost['lines']).singleWhere(
        (row) => row['panel'] == 3 && row['code'] == 'BOTTOM',
      )['qty'],
      5500,
    );
    expect(
      rows(cost['lines']).where(
        (row) =>
            row['panel'] == 2 &&
            (row['code'] == 'GUIDE-8FT' || row['code'] == 'SIDE-PLATE-13'),
      ),
      isEmpty,
    );
    final shares = panelPrices(cost, (cost['quoted'] as int) - 10001);
    expect(
      shares.fold<int>(0, (sum, price) => sum + price),
      (cost['quoted'] as int) - 10001,
    );
    expect(
      () => const Costing().calculate(
        copy(draft)..['openingWidth'] = '5',
        referenceCatalog(true),
      ),
      throwsA(isA<RuleError>()),
    );
  });

  group('Panel editor confirmations and historical preservation', () {
    late Directory directory;
    late SteelStore store;
    setUp(() async {
      sqfliteFfiInit();
      directory = await Directory.systemTemp.createTemp(
        'mad-panel-regression-',
      );
      store = await SteelStore.open(
        sample: true,
        seedDemoData: true,
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
    });
    tearDown(() async {
      await store.db.close();
      await directory.delete(recursive: true);
    });

    Future<dynamic> editor(WidgetTester tester, RecordRow form) async {
      final data = await tester.runAsync(
        () => Future.wait([store.projects(), store.materials()]),
      );
      final projects = data![0];
      form['project'] = projects.first['id'];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(),
          home: QuoteEditor(
            store: store,
            projects: projects,
            catalog: data[1],
            draft: {'id': 999, 'version': 1, 'inputs': jsonEncode(form)},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state(find.byType(QuoteEditor));
    }

    testWidgets(
      'Two widths balance; three widths and fixed opening remain independent',
      (tester) async {
        final dynamic state = await editor(tester, opening([1500, 1500]));
        rows(state.form['panels'])[0]['width'] = '1.2';
        state.panelDimensionChanged(0, 'width');
        await tester.pumpAndSettle();
        expect(rows(state.form['panels'])[1]['width'], '1.8');
        expect(state.form['openingWidth'], '3');
        rows(state.form['panels'])[0]['height'] = '2.6';
        state.panelDimensionChanged(0, 'height');
        expect(state.form['openingHeight'], '2');
        expect(rows(state.form['panels'])[1]['height'], '2');
        rows(state.form['panels'])[0]['height'] = '2';
        state.changePanelCount(3);
        rows(state.form['panels'])[0]['width'] = '1.2';
        state.panelDimensionChanged(0, 'width');
        await tester.pumpAndSettle();
        expect(rows(state.form['panels']).map((row) => row['width']), [
          '1.2',
          '1',
          '1',
        ]);
        expect(state.error, contains('Combined panel width'));
        rows(state.form['panels'])[2]['width'] = '0.8';
        state.panelDimensionChanged(2, 'width');
        expect(state.error, isNull);
        expect(state.form['openingWidth'], '3');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Quantity edits and removals require confirmation; restore retains unrelated values',
      (tester) async {
        final draft = opening([3000]);
        (rows(draft['panels']).single['adjust'] as RecordRow)['BOTTOM'] = '10';
        final dynamic state = await editor(tester, draft);
        final edit = find.byKey(const ValueKey('edit-0-CURTAIN'));
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Slat count'),
          '40',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(rows(state.form['panels']).single['slats'], '');
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Slat count'),
          '40',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(rows(state.form['panels']).single['slats'], '40');
        expect(find.byKey(const ValueKey('edit-0-COVER')), findsNothing);
        expect(find.byKey(const ValueKey('edit-0-SPRING')), findsNothing);
        final remove = find.byKey(const ValueKey('remove-0-CURTAIN'));
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(
          (rows(state.form['panels']).single['adjust'] as RecordRow)['CURTAIN'],
          isNull,
        );
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(
          (rows(state.form['panels']).single['adjust'] as RecordRow)['CURTAIN'],
          'omit',
        );
        final restore = find.byKey(const ValueKey('restore-materials-0'));
        await tester.ensureVisible(restore);
        await tester.tap(restore);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(
          (rows(state.form['panels']).single['adjust'] as RecordRow)['CURTAIN'],
          isNull,
        );
        expect(
          (rows(state.form['panels']).single['adjust'] as RecordRow)['BOTTOM'],
          '10',
        );
        expect(rows(state.form['panels']).single['slats'], '40');
        expect(find.text('Material adjustments'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Multi-panel stock quantities stay read-only and saved cut counts survive',
      (tester) async {
        final form = opening([1500, 1500, 1500]);
        (rows(form['panels']).first['cutCounts']
                as RecordRow)['BARS-SQUARE-05'] =
            '3';
        final dynamic state = await editor(tester, form);
        expect(
          find.byKey(const ValueKey('edit-0-BARREL-PIPE-S20')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('edit-0-BARS-SQUARE-05')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('edit-0-ROLLER')), findsNothing);
        expect(find.text('Spring selection'), findsOneWidget);
        expect(find.text('Add material'), findsOneWidget);
        expect(
          (rows(state.form['panels']).first['cutCounts']
              as RecordRow)['BARS-SQUARE-05'],
          '3',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Added stock edits and removal are applied only after confirmation',
      (tester) async {
        final form = opening([3000])
          ..['extras'] = [
            {
              'code': 'BARREL-PIPE-S20',
              'qty': '1',
              'panel': 1,
              'cutLength': '1.5',
            },
          ];
        final dynamic state = await editor(tester, form);
        final edit = find.byKey(const ValueKey('edit-extra-0'));
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Quantity / cut pieces'),
          '2',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(rows(state.form['extras']).single['qty'], '1');
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Quantity / cut pieces'),
          '2',
        );
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Cut length (m, blank for whole pieces)',
          ),
          '1.2',
        );
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(rows(state.form['extras']).single['qty'], '2');
        expect(rows(state.form['extras']).single['cutLength'], '1.2');
        final remove = find.byTooltip('Remove added material');
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(rows(state.form['extras']), hasLength(1));
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(rows(state.form['extras']), isEmpty);
        expect(state.form['openingWidth'], '3');
        expect(tester.takeException(), isNull);
      },
    );

    test('Historical estimates, revision amounts and saved panel pricing do not change with catalog edits', () async {
      final quote = (await store.quotations()).first;
      final before = await store.history(quote['id'] as int);
      final cost = decode(quote['cost']);
      final prices = panelPrices(cost, quote['current'] as int);
      await store.setPrice('BARREL-PIPE-S20', '99999');
      final after = (await store.quotations()).firstWhere(
        (row) => row['id'] == quote['id'],
      );
      expect(after['cost'], quote['cost']);
      expect(after['current'], quote['current']);
      expect(after['original'], quote['original']);
      expect(await store.history(quote['id'] as int), before);
      expect(
        panelPrices(decode(after['cost']), after['current'] as int),
        prices,
      );
    });
  });
}

String inputName(RecordRow row) => input(row, 'name');
