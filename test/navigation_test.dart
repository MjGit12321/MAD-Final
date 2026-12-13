import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:joss_steel_mobile/main.dart';
import 'package:joss_steel_mobile/store.dart';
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
    await tester.tap(find.text('Reload database'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add customer puts Phone before optional Email and saves both', (
    tester,
  ) async {
    late Directory dir;
    late SteelStore store;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      dir = await Directory.systemTemp.createTemp('joss-steel-contact-');
      store = await SteelStore.open(
        directory: dir.path,
        factory: databaseFactoryFfi,
      );
      await tester.pumpWidget(
        JossSteelApp(
          seedStarterData: false,
          open: ({bool sample = false}) async => store,
        ),
      );
      await _renderUntil(tester, find.text('Recent quotations'));
    });
    addTearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byTooltip('Add customer or project'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add project'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add customer'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byTooltip('Close add menu'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Projects'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add project'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add customer'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add customer'));
    await tester.pumpAndSettle();
    const phoneNumber = '+63 917 123 4567';
    const emailAddress = 'customer@example.com';
    final phone = find.widgetWithText(TextField, 'Phone');
    final email = find.widgetWithText(TextField, 'Email (optional)');
    expect(tester.getTopLeft(phone).dy, lessThan(tester.getTopLeft(email).dy));
    await tester.enterText(
      find.widgetWithText(TextField, 'Customer name'),
      'Test customer',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a phone number.'), findsOneWidget);
    await tester.enterText(phone, phoneNumber);
    await tester.enterText(email, emailAddress);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _renderUntil(
        tester,
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Test customer'),
        ),
      );
      final record = (await store.customers()).single;
      expect(record['phone'], phoneNumber);
      await tester.pumpAndSettle();
      expect(record['email'], emailAddress);
    });
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Add project'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add project'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Project name'),
      'First project',
    );
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _renderUntil(
        tester,
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('First project'),
        ),
      );
    });
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Quotes'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNotNull,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Settings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sample and testing'), findsNothing);
    expect(find.text('Open sample workspace'), findsNothing);
    expect(find.text('Reload database'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Phone layout opens bakery records and starts a fresh editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Directory dir;
    late SteelStore store;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      dir = await Directory.systemTemp.createTemp('joss-steel-ui-');
      store = await SteelStore.open(
        directory: dir.path,
        factory: databaseFactoryFfi,
        sample: true,
      );
    });

    addTearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(
        JossSteelApp(
          seedStarterData: false,
          open: ({bool sample = false}) async => store,
        ),
      );
      await _renderUntil(tester, find.text('Recent quotations'));
    });
    expect(find.text('Harbor Crumb Storefront - Quotation 1'), findsOneWidget);
    expect(find.byTooltip('Add customer or project'), findsOneWidget);
    expect(find.text('New Quotation'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Projects'),
      ),
    );
    await tester.pumpAndSettle();
    final noQuotes = find.widgetWithText(ChoiceChip, 'No quotes (1)');
    await tester.ensureVisible(noQuotes);
    await tester.tap(noQuotes);
    await tester.pumpAndSettle();
    expect(find.text('Harbor Crumb Storefront'), findsNothing);
    expect(find.text('Workshop service bay'), findsOneWidget);
    final withQuotes = find.widgetWithText(ChoiceChip, 'With quotes (1)');
    await tester.ensureVisible(withQuotes);
    await tester.tap(withQuotes);
    await tester.pumpAndSettle();
    expect(find.text('Workshop service bay'), findsNothing);
    expect(find.text('Latest quote · #1'), findsOneWidget);
    expect(find.text('₱9,344.50'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Latest quote · #1'));
      await _renderUntil(tester, find.text('Current quotation amount'));
    });
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Back'));
      await store.projects();
    });
    await tester.pumpAndSettle();
    final harborActions = find.descendant(
      of: find.ancestor(
        of: find.text('Harbor Crumb Storefront'),
        matching: find.byType(Card),
      ),
      matching: find.byTooltip('Project actions'),
    );
    await tester.tap(harborActions);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit project'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(TextField, 'Harbor Crumb Storefront'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harbor Crumb Storefront'));
    await tester.pumpAndSettle();
    expect(find.text('Saved quotations'), findsOneWidget);
    expect(find.text('Workshop draft'), findsNothing);
    await _startProjectQuotation(tester, 'Harbor Crumb Storefront');
    expect(find.text('Height (m)'), findsOneWidget);
    expect(find.text('Width (m)'), findsOneWidget);
    expect(find.text('Panel 1 materials'), findsOneWidget);
    expect(find.text('Barrel pipe'), findsOneWidget);
    final bottomBar = find.widgetWithText(ExpansionTile, 'Bottom bar');
    await tester.ensureVisible(bottomBar);
    await tester.pumpAndSettle();
    await tester.tap(bottomBar);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bottom bar quantity (auto if blank)'),
      '10',
    );
    await tester.pumpAndSettle();
    expect(find.text('Included · quantity override: 10'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Omit Bottom bar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Omit Bottom bar'));
    await tester.pumpAndSettle();
    expect(find.text('Omitted'), findsOneWidget);
    final panelCount = find.widgetWithText(
      DropdownButtonFormField<int>,
      'Number of panels',
    );
    await tester.ensureVisible(panelCount);
    await tester.pumpAndSettle();
    await tester.tap(panelCount);
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 panels').last);
    await tester.pumpAndSettle();
    expect(find.text('Panel 5'), findsOneWidget);
    expect(find.text('Opening width (m)'), findsOneWidget);
    expect(find.text('Opening height (m)'), findsOneWidget);

    final height = find.widgetWithText(TextFormField, 'Height (m)');
    await tester.ensureVisible(height);
    await tester.enterText(height, '2');
    await tester.ensureVisible(find.text('Panel 5'));
    await tester.tap(find.text('Panel 5'));
    await tester.pumpAndSettle();
    expect(find.text('Panel 5 · Editing'), findsOneWidget);
    await tester.ensureVisible(height);
    await tester.enterText(height, '2.5');
    await tester.ensureVisible(find.text('Panel 1'));
    await tester.tap(find.text('Panel 1'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(height).initialValue, '2');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Panel 5'));
    await tester.tap(find.text('Panel 5'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(height).initialValue, '2.5');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      // Wait for the workspace's serialized database reload after the pop.
      await store.projects();
    });
    await tester.pumpAndSettle();
    expect(find.text('Project records'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Quotation sections show five records, expand independently and scroll',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late Directory dir;
      late SteelStore store;
      await tester.runAsync(() async {
        sqfliteFfiInit();
        dir = await Directory.systemTemp.createTemp('joss-steel-record-lists-');
        store = await SteelStore.open(
          directory: dir.path,
          factory: databaseFactoryFfi,
          sample: true,
        );
        final template = decode((await store.quotations()).single['inputs']);
        for (var index = 0; index < 6; index++) {
          final draft = copy(template)..['name'] = 'List quote $index';
          final (cost, _) = await store.previewQuotation(draft);
          await store.saveQuotation(draft, cost);
          await store.saveDraft(copy(template)..['name'] = 'List draft $index');
        }
        final approved = (await store.quotations()).first;
        await store.feedback(
          approved,
          'Approved',
          'Confirmed for dashboard filtering',
        );
        await tester.pumpWidget(
          JossSteelApp(
            seedStarterData: false,
            open: ({bool sample = false}) async => store,
          ),
        );
        await _renderUntil(tester, find.text('Recent quotations'));
      });
      addTearDown(() async {
        await store.db.close();
        await dir.delete(recursive: true);
      });
      await tester.tap(find.byTooltip('Pending quotations'));
      await tester.pumpAndSettle();
      expect(find.text('List quote 5'), findsNothing);
      final approvedChip = find.widgetWithText(ChoiceChip, 'Approved (1)');
      await tester.ensureVisible(approvedChip);
      await tester.tap(approvedChip);
      await tester.pumpAndSettle();
      expect(find.text('List quote 5'), findsOneWidget);
      expect(find.text('List quote 4'), findsNothing);
      final pendingChip = find.widgetWithText(ChoiceChip, 'Pending (6)');
      await tester.ensureVisible(pendingChip);
      await tester.tap(pendingChip);
      await tester.pumpAndSettle();
      expect(find.text('List quote 5'), findsNothing);
      final draftsChip = find.widgetWithText(ChoiceChip, 'Drafts (7)');
      await tester.ensureVisible(draftsChip);
      await tester.tap(draftsChip);
      await tester.pumpAndSettle();
      expect(find.text('Recent drafts'), findsOneWidget);
      expect(find.text('List draft 5'), findsOneWidget);
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      Finder section(String title, bool expanded) => find.byKey(
        PageStorageKey<Object>(('record-section', title, null, '', expanded)),
      );
      int count(String title, bool expanded) => tester
          .widget<ListView>(section(title, expanded))
          .childrenDelegate
          .estimatedChildCount!;
      expect(count('Saved quotations', false), 5);
      expect(count('Drafts', false), 5);
      expect(
        tester.getTopLeft(find.text('Saved quotations')).dy,
        lessThan(tester.getTopLeft(find.text('Drafts')).dy),
      );
      await tester.tap(find.text('View all (7)').first);
      await tester.pumpAndSettle();
      expect(count('Saved quotations', true), 7);
      expect(count('Drafts', false), 5);
      await tester.scrollUntilVisible(
        find.text('List quote 0'),
        160,
        scrollable: find.descendant(
          of: section('Saved quotations', true),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('List quote 0').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(count('Saved quotations', false), 5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Material category chips combine with search and prices remain editable',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late Directory dir;
      late SteelStore store;
      await tester.runAsync(() async {
        sqfliteFfiInit();
        dir = await Directory.systemTemp.createTemp(
          'joss-steel-material-filters-',
        );
        store = await SteelStore.open(
          directory: dir.path,
          factory: databaseFactoryFfi,
        );
        await tester.pumpWidget(
          JossSteelApp(
            seedStarterData: false,
            open: ({bool sample = false}) async => store,
          ),
        );
        await _renderUntil(tester, find.text('Recent quotations'));
      });
      addTearDown(() async {
        await store.db.close();
        await dir.delete(recursive: true);
      });
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Materials'),
        ),
      );
      await tester.pumpAndSettle();
      final barrel = find.widgetWithText(ChoiceChip, 'Barrel (1)');
      await tester.ensureVisible(barrel);
      await tester.tap(barrel);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('material-BARREL-PIPE-S20')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('material-BARS-SQUARE-05')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Search materials'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('search-3')), 'square');
      await tester.pumpAndSettle();
      expect(find.text('No matching materials.'), findsOneWidget);
      final allMaterials = find.widgetWithText(ChoiceChip, 'All (1)');
      await tester.ensureVisible(allMaterials);
      await tester.tap(allMaterials);
      await tester.pumpAndSettle();
      final square = find.byKey(const ValueKey('material-BARS-SQUARE-05'));
      expect(square, findsOneWidget);
      await tester.tap(square);
      await tester.pumpAndSettle();
      expect(find.text('Update price'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Unit price (₱)'),
        '145.50',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await _renderUntil(tester, find.text('₱145.50'));
        final saved = (await store.materials()).singleWhere(
          (row) => row['code'] == 'BARS-SQUARE-05',
        );
        expect(saved['price'], 14550);
        expect(saved['stock_length_mm'], 6000);
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add material'));
      await tester.pumpAndSettle();
      expect(find.text('Category code'), findsOneWidget);
      expect(find.text('Material name'), findsOneWidget);
      for (final (label, value) in [
        ('Category code', 'BARS'),
        ('Material name', 'Test channel'),
        ('Unit', 'pc'),
        ('Unit price (₱)', '125'),
        ('Stock length in metres (optional)', '6'),
      ]) {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await _renderUntil(tester, find.widgetWithText(ChoiceChip, 'All (36)'));
      });
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('search-3')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All (36)'))
            .selected,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const ValueKey('search-3')),
        'Test channel',
      );
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'Test channel',
        ),
        findsOneWidget,
      );
      expect(find.text('₱125.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, dark, scale) in [
    for (final width in [320.0, 390.0, 430.0])
      for (final scale in [1.0, 1.5])
        for (final dark in [false, true]) (width, dark, scale),
  ]) {
    testWidgets(
      'Workspace and quote editor fit at ${width.toInt()} dp and ${scale}x text in ${dark ? 'dark' : 'light'} mode',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final longName = List.filled(
          4,
          'West Harbor Bakery Extension',
        ).join(' ');
        late Directory dir;
        late SteelStore store;
        await tester.runAsync(() async {
          sqfliteFfiInit();
          dir = await Directory.systemTemp.createTemp('joss-steel-phone-');
          store = await SteelStore.open(
            directory: dir.path,
            factory: databaseFactoryFfi,
            sample: true,
          );
          final customer = (await store.customers()).first['id'] as int;
          await store.addProject(customer, longName, '', '');
          await store.setSetting('theme', dark ? 'dark' : 'light');
          await tester.pumpWidget(
            JossSteelApp(
              seedStarterData: false,
              open: ({bool sample = false}) async => store,
            ),
          );
          await _renderUntil(tester, find.text('Recent quotations'));
        });
        addTearDown(() async {
          await store.db.close();
          await dir.delete(recursive: true);
        });
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.text('Recent quotations'))).brightness,
          dark ? Brightness.dark : Brightness.light,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Materials'),
          ),
        );
        await tester.pumpAndSettle();
        final catalogTitle = tester.widget<Text>(find.text('Material catalog'));
        final categoryTitle = tester.widget<Text>(find.text('BARREL'));
        final materialPrice = tester.widget<Text>(find.text('₱650.00').first);
        expect(materialPrice.style!.fontSize, greaterThanOrEqualTo(22));
        expect(find.text('per 6 m piece'), findsWidgets);
        expect(
          catalogTitle.style!.fontSize,
          greaterThan(categoryTitle.style!.fontSize!),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Projects'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Search projects'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Search projects'),
          'West Harbor',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(longName));
        await tester.pumpAndSettle();
        expect(find.text(longName).hitTestable(), findsOneWidget);
        await tester.tap(find.text(longName));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Search quotations'));
        await tester.pumpAndSettle();
        final searchField = find.widgetWithText(TextField, 'Search quotations');
        final projectFilter = find.byTooltip('Filter by project');
        expect(
          tester.getTopLeft(projectFilter).dx,
          greaterThan(tester.getTopRight(searchField).dx),
        );
        await tester.tap(projectFilter);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(CheckedPopupMenuItem<int>, 'All projects'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Add customer or project'));
        await tester.pumpAndSettle();
        expect(find.text('Add customer'), findsOneWidget);
        expect(find.text('Add project'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Close add menu'));
        await tester.pumpAndSettle();
        await _startProjectQuotation(tester, longName);

        Finder inputField(String label) =>
            find.widgetWithText(TextFormField, label);
        final height = inputField('Height (m)');
        final panelWidth = inputField('Width (m)');
        await tester.tap(find.text('Continue to Costs'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Enter a valid height'), findsOneWidget);
        expect(height.hitTestable(), findsOneWidget);

        await tester.enterText(height, '2');
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pumpAndSettle();
        await tester.ensureVisible(panelWidth);
        await tester.enterText(panelWidth, '3');
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue to Costs'));
        await tester.pumpAndSettle();
        final labor = inputField('Labor (₱)');
        await tester.ensureVisible(labor);
        await tester.enterText(labor, '300');
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextFormField>(height).initialValue, '2');
        expect(tester.widget<TextFormField>(panelWidth).initialValue, '3');
        await tester.tap(find.text('Continue to Costs'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextFormField>(labor).initialValue, '300');
        expect(find.text('Save draft').hitTestable(), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(find.text('Review quotation'));
          await _renderUntil(tester, find.text('Quotation total'));
        });
        await tester.pumpAndSettle();
        expect(find.text('Save quotation').hitTestable(), findsOneWidget);
        expect(find.text('Panel 1 materials'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Quotation details exposes PDF actions, saved summary and collapsible breakdowns',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late Directory dir;
      late SteelStore store;
      late String quoteName, materialName, stockName;
      await tester.runAsync(() async {
        final fonts = FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/roboto-regular.ttf'))
          ..addFont(rootBundle.load('assets/roboto-bold.ttf'));
        await fonts.load();
        sqfliteFfiInit();
        dir = await Directory.systemTemp.createTemp(
          'joss-steel-quote-details-',
        );
        store = await SteelStore.open(
          directory: dir.path,
          factory: databaseFactoryFfi,
        );
        await store.ensureStarterRecords();
        await store.ensureStarterQuotations();
        final quote = (await store.quotations()).first;
        quoteName = quote['name'] as String;
        final lines = (decode(quote['cost'])['lines'] as List)
            .cast<Map<String, Object?>>();
        materialName = lines.first['name'] as String;
        stockName =
            lines.firstWhere((row) => row['bars'] != null)['name'] as String;
        await tester.pumpWidget(
          JossSteelApp(
            seedStarterData: false,
            open: ({bool sample = false}) async => store,
          ),
        );
        await _renderUntil(tester, find.text('Recent quotations'));
        final quotationCard = find.ancestor(
          of: find.text(quoteName),
          matching: find.byType(Card),
        );
        final revision = find.descendant(
          of: quotationCard,
          matching: find.text('R0'),
        );
        final status = find.descendant(
          of: quotationCard,
          matching: find.text('Awaiting feedback'),
        );
        final price = find.descendant(
          of: quotationCard,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Text && (widget.data?.startsWith('₱') ?? false),
          ),
        );
        expect(
          tester.getCenter(revision).dx,
          lessThan(tester.getCenter(status).dx),
        );
        expect(
          tester.getCenter(status).dx,
          lessThan(tester.getCenter(price).dx),
        );
        expect(
          tester.getCenter(revision).dy,
          closeTo(tester.getCenter(status).dy, 1),
        );
        expect(
          tester.getCenter(status).dy,
          closeTo(tester.getCenter(price).dy, 1),
        );
        await tester.ensureVisible(find.text(quoteName));
        await tester.tap(find.text(quoteName));
        await _renderUntil(tester, find.text('Current quotation amount'));
      });
      addTearDown(() async {
        await store.db.close();
        await dir.delete(recursive: true);
      });
      await tester.pumpAndSettle();
      expect(find.text('Preview PDF'), findsOneWidget);
      expect(find.text('Unverified saved prices'), findsOneWidget);
      await tester.tap(find.byTooltip('Quotation actions'));
      await tester.pumpAndSettle();
      expect(find.text('Print / Save PDF'), findsOneWidget);
      expect(find.text('Share PDF'), findsOneWidget);
      final discount = find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuItem<String> && widget.value == 'discount',
      );
      expect(tester.widget<PopupMenuItem<String>>(discount).enabled, isFalse);
      await tester.tapAt(const Offset(2, 200));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Cost summary'),
        200,
        scrollable: _pageScroll,
      );
      expect(find.text('Materials'), findsOneWidget);
      final panel = find.text('Panel 1 materials');
      await tester.scrollUntilVisible(panel, 200, scrollable: _pageScroll);
      await tester.tap(panel);
      await tester.pumpAndSettle();
      expect(find.text(materialName), findsOneWidget);
      await tester.ensureVisible(panel);
      await tester.tap(panel);
      await tester.pumpAndSettle();
      expect(find.text(materialName), findsNothing);
      final stockPlan = find.widgetWithText(ExpansionTile, stockName);
      await tester.scrollUntilVisible(stockPlan, 200, scrollable: _pageScroll);
      await tester.tap(stockPlan);
      await tester.pumpAndSettle();
      expect(find.textContaining('× Panel 1 ·'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Harbor Crumb shows all three amounts and revision PDF actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Directory dir;
    late SteelStore store;
    final lastRevision = find.text('R2 · Estimate revision');
    await tester.runAsync(() async {
      sqfliteFfiInit();
      dir = await Directory.systemTemp.createTemp('joss-steel-revisions-');
      store = await SteelStore.open(
        directory: dir.path,
        factory: databaseFactoryFfi,
        sample: true,
      );
      await tester.pumpWidget(
        JossSteelApp(
          seedStarterData: false,
          open: ({bool sample = false}) async => store,
        ),
      );
      final quote = find.text('Harbor Crumb Storefront - Quotation 1');
      await _renderUntil(tester, quote);
      await tester.ensureVisible(quote);
      await tester.tap(quote);
      await _renderUntil(tester, find.text('Current quotation amount'));
    });
    addTearDown(() async {
      await store.db.close();
      await dir.delete(recursive: true);
    });
    await tester.pumpAndSettle();
    expect(find.text('Preview PDF'), findsOneWidget);
    expect(find.text('₱9,344.50'), findsWidgets);
    expect(find.text('₱9,544.50'), findsWidgets);
    await tester.scrollUntilVisible(lastRevision, 200, scrollable: _pageScroll);
    await tester.pumpAndSettle();
    expect(find.text('₱9,244.50'), findsWidgets);
    expect(find.text('PDF'), findsWidgets);
    expect(find.text('View breakdown'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

Finder get _pageScroll => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    )
    .first;

Future<void> _renderUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _startProjectQuotation(
  WidgetTester tester,
  String projectName,
) async {
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Projects'),
    ),
  );
  await tester.pumpAndSettle();
  expect(
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
    1,
  );
  tester.state<ScrollableState>(_pageScroll).position.jumpTo(0);
  await tester.pumpAndSettle();
  final searchToggle = find.byTooltip('Search projects');
  if (searchToggle.evaluate().isNotEmpty) {
    await tester.tap(searchToggle);
    await tester.pumpAndSettle();
  }
  await tester.enterText(
    find.widgetWithText(TextField, 'Search projects'),
    projectName,
  );
  await tester.pumpAndSettle();
  final actions = find.byTooltip('Project actions');
  await tester.ensureVisible(actions);
  await tester.tap(actions);
  await tester.pumpAndSettle();
  await tester.tap(find.text('New Quotation'));
  await tester.pumpAndSettle();
}
