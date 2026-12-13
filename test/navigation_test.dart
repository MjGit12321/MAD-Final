import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:joss_steel_mobile/main.dart';
import 'package:joss_steel_mobile/editor.dart';
import 'package:joss_steel_mobile/store.dart';
import 'package:joss_steel_mobile/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('Startup offers a retry when storage is unavailable', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      JossSteelApp(
        seedStarterData: false,
        open: ({bool sample = false}) async {
          expect(sample, isFalse);
          attempts++;
          throw const FileSystemException('Test database unavailable');
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The local database could not open.'), findsOneWidget);
    await tap(tester, find.text('Reload database'));
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add customer puts Phone before optional Email and saves both', (
    tester,
  ) async {
    final store = await openWorkspace(tester, sample: false);
    expect(find.byType(FloatingActionButton), findsNothing);
    await navigate(tester, 'Projects');
    final addProject = find.widgetWithText(TextButton, '+ Add project');
    expect(tester.widget<TextButton>(addProject).onPressed, isNull);
    await tap(tester, find.text('+ Add customer'));
    final phone = find.widgetWithText(TextField, 'Phone');
    final email = find.widgetWithText(TextField, 'Email (optional)');
    expect(tester.getTopLeft(phone).dy, lessThan(tester.getTopLeft(email).dy));
    await tester.enterText(
      find.widgetWithText(TextField, 'Customer name'),
      'Test customer',
    );
    await tap(
      tester,
      find.descendant(
        of: find.byType(AppModal),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    expect(find.text('Enter a phone number.'), findsOneWidget);
    await tester.enterText(phone, '+63 917 123 4567');
    await tester.enterText(email, 'customer@example.com');
    await tap(
      tester,
      find.descendant(
        of: find.byType(AppModal),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await waitGone(tester, find.byType(AppModal));
    final record = (await tester.runAsync(store.customers))!.single;
    expect(record['phone'], '+63 917 123 4567');
    expect(record['email'], 'customer@example.com');
    await waitFor(
      tester,
      find.byWidgetPredicate(
        (widget) =>
            widget is TextButton &&
            widget.onPressed != null &&
            widget.child is Text &&
            (widget.child as Text).data == '+ Add project',
      ),
    );
    expect(tester.widget<TextButton>(addProject).onPressed, isNotNull);
    await tap(tester, addProject);
    await tester.enterText(
      find.widgetWithText(TextField, 'Project name'),
      'First project',
    );
    await tap(
      tester,
      find.descendant(
        of: find.byType(AppModal),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await waitGone(tester, find.byType(AppModal));
    await waitFor(tester, find.text('First project'));
    await navigate(tester, 'Quotes');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '+ New quotation'),
          )
          .onPressed,
      isNotNull,
    );
    await navigate(tester, 'Settings');
    await waitFor(tester, find.text('Refresh records'));
    expect(find.text('Sample and testing'), findsNothing);
    expect(find.text('Open sample workspace'), findsNothing);
    expect(find.text('Reload database'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Phone layout selects customer projects, opens details and retains panel inputs',
    (tester) async {
      setViewport(tester, 390, 1);
      final store = await openWorkspace(tester);
      expect(find.byKey(const ValueKey('dashboard-quote-1')), findsOneWidget);
      await navigate(tester, 'Projects');
      final projects = (await tester.runAsync(store.projects))!;
      final harbor = projects.singleWhere(
        (p) => p['name'] == harborCrumbProject,
      );
      final workshop = projects.singleWhere(
        (p) => p['name'] == 'Workshop service bay',
      );
      await choose<int>(tester, 'Customer', 'Cedar Workshop (sample)');
      expect(find.text(harborCrumbProject), findsNothing);
      expect(find.text('Workshop service bay'), findsOneWidget);
      await choose<int>(tester, 'Customer', 'All customers');
      final details = find.descendant(
        of: find.byKey(ValueKey('project-row-${harbor['id']}')),
        matching: find.byTooltip('Project details'),
      );
      await tap(tester, details);
      expect(find.text('Project information'), findsOneWidget);
      expect(find.text('₱9,344.50'), findsOneWidget);
      await tap(tester, find.byTooltip('Close project information'));
      await startProjectQuotation(tester, harbor['id'] as int);
      expect(find.text('Material takeoff'), findsOneWidget);
      await fill(tester, 'Width (m)', '3');
      await fill(tester, 'Height (m)', '2');
      await choose<int>(tester, 'Number of panels', '5 panels');
      await tap(tester, find.text('Panel 5').first);
      await fill(tester, 'Height (m)', '2.5');
      await tap(tester, find.text('Panel 1').first);
      expect(
        tester.widget<TextFormField>(inputField('Height (m)')).initialValue,
        '2',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tap(tester, find.text('Keep editing'));
      await tap(tester, find.text('Panel 5').first);
      expect(
        tester.widget<TextFormField>(inputField('Height (m)')).initialValue,
        '2.5',
      );
      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.text('Discard changes'));
      await waitFor(tester, find.text('Project records'));
      expect(
        find.byKey(ValueKey('project-row-${workshop['id']}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Quotation records cap at five rows, scroll internally and retain View All filters',
    (tester) async {
      setViewport(tester, 390, 1);
      final store = await openWorkspace(
        tester,
        setup: (store) async {
          final template = decode((await store.quotations()).single['inputs']);
          for (var i = 0; i < 6; i++) {
            final draft = copy(template)..['name'] = 'List quote $i';
            final (cost, _) = await store.previewQuotation(draft);
            await store.saveQuotation(draft, cost);
            await store.saveDraft(copy(template)..['name'] = 'List draft $i');
          }
          final last = (await store.quotations()).first;
          await store.feedback(last, 'Approved', 'Confirmed for filtering');
        },
      );
      await choose<String>(tester, 'Status', 'Approved');
      expect(find.byKey(const ValueKey('dashboard-quote-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-quote-6')), findsNothing);
      await fillSearch(tester, 0, 'List quote 5');
      await tap(tester, find.text('View all quotations'));
      expect(find.byKey(const ValueKey('dashboard-quote-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-quote-6')), findsNothing);
      await tap(tester, find.byTooltip('Back'));
      await navigate(tester, 'Quotes');
      final key = PageStorageKey<Object>(('saved-records', null, null));
      final list = find.byKey(key);
      final count = (await tester.runAsync(store.savedRecords))!.length;
      expect(
        tester.widget<ListView>(list).childrenDelegate.estimatedChildCount,
        count,
      );
      final firstFive = find.descendant(
        of: list,
        matching: find.byType(InkWell),
      );
      expect(firstFive.evaluate().length, greaterThanOrEqualTo(5));
      final viewport = tester.getRect(list);
      final first = tester.getRect(firstFive.at(0));
      final fifth = tester.getRect(firstFive.at(4));
      expect(viewport.height, closeTo(fifth.bottom - first.top, .5));
      final savedRows = (await tester.runAsync(store.savedRecords))!;
      final lastRow = savedRows.last;
      final lastKey = ValueKey(
        'saved-record-${lastRow['kind']}-${lastRow['record_id']}-${lastRow['version']}',
      );
      await tester.drag(list, const Offset(0, -1600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(lastKey));
      await tester.pumpAndSettle();
      expect(find.byKey(lastKey).hitTestable(), findsOneWidget);
      await tap(tester, find.text('View All'));
      expect(find.byType(ListView), findsOneWidget);
      expect(
        tester
            .widget<ListView>(find.byType(ListView))
            .childrenDelegate
            .estimatedChildCount,
        count,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Material category dropdown combines with search and price and catalog edits persist',
    (tester) async {
      setViewport(tester, 390, 1);
      final store = await openWorkspace(tester, sample: false);
      await navigate(tester, 'Materials');
      await choose<String>(tester, 'Category', 'Barrel');
      expect(
        find.byKey(const ValueKey('material-BARREL-PIPE-S20')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('material-BARS-SQUARE-05')),
        findsNothing,
      );
      await fillSearch(tester, 3, 'square');
      expect(find.text('No matching materials.'), findsOneWidget);
      await choose<String>(tester, 'Category', 'All categories');
      await tap(tester, find.byKey(const ValueKey('material-BARS-SQUARE-05')));
      await tester.ensureVisible(
        find.byKey(const ValueKey('material-unit-price')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('material-unit-price')),
        '145.50',
      );
      await tap(tester, find.byKey(const ValueKey('save-material-price')));
      await waitFor(tester, find.text('Material price saved.'));
      final material = (await tester.runAsync(store.materials))!
          .singleWhere((r) => r['code'] == 'BARS-SQUARE-05');
      expect(material['price'], 14550);
      expect(material['stock_length_mm'], 6000);
      await tap(tester, find.text('+ Add material'));
      expect(find.text('Category code'), findsNothing);
      expect(find.byKey(const ValueKey(('Category', 'BARS'))), findsOneWidget);
      for (final (label, value) in [
        ('Material name', 'Test channel'),
        ('Unit', 'pc'),
        ('Unit price (₱)', '125'),
        ('Stock length in metres (optional)', '6'),
      ]) {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }
      await tap(
        tester,
        find.descendant(
          of: find.byType(AppModal),
          matching: find.widgetWithText(FilledButton, 'Save'),
        ),
      );
      await waitGone(tester, find.byType(AppModal));
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('search-3')))
            .controller!
            .text,
        isEmpty,
      );
      await fillSearch(tester, 3, 'Test channel');
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'Test channel',
        ),
        findsOneWidget,
      );
      expect(find.text('₱125.00'), findsOneWidget);
      final saved = (await tester.runAsync(store.materials))!
          .singleWhere((r) => r['name'] == 'Test channel');
      expect(saved['category'], 'BARS');
      expect(saved['stock_length_mm'], 6000);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.5]) {
      for (final dark in [false, true]) {
        testWidgets(
          'Workspace and quote editor fit at ${width.toInt()} dp and ${scale}x text in ${dark ? 'dark' : 'light'} mode',
          (tester) async {
            setViewport(tester, width, scale);
            final longName = List.filled(
              4,
              'West Harbor Bakery Extension',
            ).join(' ');
            late int project;
            await openWorkspace(
              tester,
              setup: (store) async {
                project = await store.addProject(
                  (await store.customers()).first['id'] as int,
                  longName,
                  '',
                  '',
                );
                await store.setSetting('theme', dark ? 'dark' : 'light');
              },
            );
            expect(
              Theme.of(tester.element(find.byType(NavigationBar))).brightness,
              dark ? Brightness.dark : Brightness.light,
            );
            expect(tester.takeException(), isNull);
            await navigate(tester, 'Materials');
            expect(find.text('Material catalog'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await navigate(tester, 'Projects');
            await fillSearch(tester, 1, 'West Harbor');
            expect(find.text(longName), findsOneWidget);
            await tap(tester, find.byKey(ValueKey('project-row-$project')));
            await tap(tester, find.text('+ New quotation'));
            expect(find.byType(QuoteEditor), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tap(tester, find.text('Continue to Costs'));
            expect(find.textContaining('Enter a valid height'), findsOneWidget);
            await fill(tester, 'Height (m)', '2');
            tester.view.viewInsets = const FakeViewPadding(bottom: 300);
            await tester.pumpAndSettle();
            await fill(tester, 'Width (m)', '3');
            expect(tester.takeException(), isNull);
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();
            await tap(tester, find.text('Continue to Costs'));
            await fill(tester, 'Labor (₱)', '300');
            await tap(tester, find.text('Back'));
            expect(
              tester
                  .widget<TextFormField>(inputField('Height (m)'))
                  .initialValue,
              '2',
            );
            expect(
              tester
                  .widget<TextFormField>(inputField('Width (m)'))
                  .initialValue,
              '3',
            );
            await tap(tester, find.text('Continue to Costs'));
            expect(
              tester
                  .widget<TextFormField>(inputField('Labor (₱)'))
                  .initialValue,
              '300',
            );
            await tap(tester, find.text('Review quotation'));
            await waitFor(tester, find.text('Quotation total'));
            expect(find.text('Save quotation').hitTestable(), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets(
    'Quotation details exposes feedback, discounts, saved summary and collapsible materials',
    (tester) async {
      setViewport(tester, 390, 1);
      final store = await openWorkspace(
        tester,
        sample: false,
        setup: (store) async {
          await store.ensureStarterRecords();
          await store.ensureStarterQuotations();
        },
      );
      final quotes = (await tester.runAsync(store.quotations))!;
      final quote = quotes.first;
      await tap(tester, find.byKey(ValueKey('dashboard-quote-${quote['id']}')));
      await waitFor(tester, find.text('Current quotation amount'));
      expect(find.text('Preview PDF'), findsOneWidget);
      expect(find.text('Revise'), findsOneWidget);
      expect(find.text('Unverified saved prices'), findsNothing);
      expect(find.byTooltip('Quotation actions'), findsNothing);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Apply discount'),
            )
            .onPressed,
        isNotNull,
      );
      await tap(tester, find.text('Customer feedback'));
      expect(find.text('Record customer feedback'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      final panel = find.text('Panel 1 materials');
      await tap(tester, panel);
      final cost = decode(quote['cost']);
      final materialName = (cost['lines'] as List).first['name'] as String;
      expect(find.text(materialName), findsOneWidget);
      final expansion = find.descendant(
        of: find.widgetWithText(ExpansionTile, 'Panel 1 materials'),
        matching: find.byType(Expansible),
      );
      expect(
        tester.widget<Expansible>(expansion).controller.isExpanded,
        isTrue,
      );
      await tap(tester, panel);
      expect(
        tester.widget<Expansible>(expansion).controller.isExpanded,
        isFalse,
      );
      expect(find.text(materialName).hitTestable(), findsNothing);
      expect(find.text('Stock cut plans'), findsNothing);
      await tester.ensureVisible(find.text('Quotation total'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Historical quotation keeps all revision amounts and version-specific PDF actions',
    (tester) async {
      setViewport(tester, 390, 1);
      await openWorkspace(tester);
      await tap(tester, find.byKey(const ValueKey('dashboard-quote-1')));
      await waitFor(tester, find.text('Current quotation amount'));
      expect(find.text('₱9,344.50'), findsWidgets);
      final original = find.text('R0 · Original quotation');
      await tester.scrollUntilVisible(
        original,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(original);
      expect(find.text('₱9,544.50'), findsWidgets);
      expect(find.text('₱9,244.50'), findsWidgets);
      final revision = find.text('R2 · Estimate revision');
      final revisionCard = find
          .ancestor(of: revision, matching: find.byType(Card))
          .first;
      expect(
        find.descendant(of: revisionCard, matching: find.text('PDF')),
        findsOneWidget,
      );
      await tap(
        tester,
        find.descendant(
          of: revisionCard,
          matching: find.text('View breakdown'),
        ),
      );
      await waitFor(tester, find.text('Saved estimate · R2'));
      expect(find.text('Quotation total'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

bool fontsLoaded = false;
Future<SteelStore> openWorkspace(
  WidgetTester tester, {
  bool sample = true,
  Future<void> Function(SteelStore)? setup,
}) async {
  late Directory directory;
  late SteelStore store;
  await tester.runAsync(() async {
    if (!fontsLoaded) {
      final fonts = FontLoader('Roboto')
        ..addFont(rootBundle.load('assets/roboto-regular.ttf'))
        ..addFont(rootBundle.load('assets/roboto-bold.ttf'));
      await fonts.load();
      fontsLoaded = true;
    }
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('mad-navigation-');
    store = await SteelStore.open(
      directory: directory.path,
      factory: databaseFactoryFfi,
      sample: sample,
      seedDemoData: sample,
    );
    if (setup != null) await setup(store);
    await tester.pumpWidget(
      JossSteelApp(
        seedStarterData: false,
        open: ({bool sample = false}) async => store,
      ),
    );
    await renderUntil(
      tester,
      find.widgetWithText(FilledButton, '+ New quotation'),
    );
  });
  addTearDown(() async {
    await tester.runAsync(() async {
      await store.db.rawQuery('SELECT 1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await store.db.close();
      await directory.delete(recursive: true);
    });
  });
  await tester.pumpAndSettle();
  return store;
}

void setViewport(WidgetTester tester, double width, double scale) {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> renderUntil(
  WidgetTester tester,
  Finder finder, {
  bool optional = false,
}) async {
  for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!optional) expect(finder, findsWidgets);
}

Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  bool optional = false,
}) async {
  await tester.runAsync(() => renderUntil(tester, finder, optional: optional));
  await tester.pumpAndSettle();
}

Future<void> waitGone(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 60 && finder.evaluate().isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsNothing);
  });
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(finder);
    // Let pushed routes build before checking their database-loading indicator.
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (
      var i = 0;
      i < 60 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
  });
  await tester.pumpAndSettle();
}

Future<void> navigate(WidgetTester tester, String destination) => tap(
  tester,
  find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(destination),
  ),
);
Future<void> choose<T>(WidgetTester tester, String label, String value) async {
  await tap(
    tester,
    find.byWidgetPredicate(
      (w) =>
          w is DropdownButtonFormField<T> &&
          w.key is ValueKey &&
          ((w.key! as ValueKey).value as (String, Object?)).$1 == label,
    ),
  );
  await tap(tester, find.text(value).last);
}

Finder inputField(String label) => find.widgetWithText(TextFormField, label);
Future<void> fill(WidgetTester tester, String label, String value) async {
  final field = inputField(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> fillSearch(WidgetTester tester, int tab, String value) async {
  final field = find.byKey(ValueKey('search-$tab'));
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> startProjectQuotation(WidgetTester tester, int project) async {
  await tap(tester, find.byKey(ValueKey('project-row-$project')));
  await tap(tester, find.text('+ New quotation'));
  expect(find.byType(QuoteEditor), findsOneWidget);
}
