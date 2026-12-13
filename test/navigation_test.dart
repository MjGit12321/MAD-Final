import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
        open: ({bool sample = false}) async {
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
        JossSteelApp(open: ({bool sample = false}) async => store),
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
        matching: find.text('Projects'),
      ),
    );
    await tester.pumpAndSettle();
    final emptyCustomers = find.textContaining('No customers yet.');
    expect(emptyCustomers, findsOneWidget);
    expect(find.text('No projects yet.'), findsOneWidget);
    await tester.tap(find.byTooltip('Add customer'));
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
      expect(record['email'], emailAddress);
    });
    expect(emptyCustomers, findsNothing);
    expect(find.text('No projects yet.'), findsOneWidget);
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
        JossSteelApp(open: ({bool sample = false}) async => store),
      );
      await _renderUntil(tester, find.text('Recent quotations'));
    });
    expect(find.text('Harbor Crumb Storefront - Quotation 1'), findsOneWidget);
    expect(find.byTooltip('New Quotation'), findsOneWidget);
    expect(find.text('New Quotation'), findsNothing);
    expect(find.byTooltip('Search records'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Search records'), findsNothing);
    final recordSearch = tester.getRect(find.byTooltip('Search records'));
    expect(recordSearch.right, closeTo(390 - 16, 1));
    expect(
      recordSearch.top,
      greaterThan(tester.getRect(find.byType(AppBar)).bottom),
    );
    expect(
      recordSearch.center.dy,
      closeTo(tester.getCenter(find.text('Work records')).dy, 1),
    );

    await tester.tap(find.widgetWithText(NavigationDestination, 'Quotes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search quotations'));
    await tester.pumpAndSettle();
    final quoteSearch = find.widgetWithText(TextField, 'Search quotations');
    final projectFilter = find.widgetWithText(
      DropdownButtonFormField<int>,
      'Filter by project',
    );
    expect(
      tester.getRect(projectFilter).top - tester.getRect(quoteSearch).bottom,
      closeTo(16, 1),
    );

    await tester.tap(find.widgetWithText(NavigationDestination, 'Materials'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Search materials'), findsNothing);
    expect(
      tester.getRect(find.byTooltip('Search materials')).right,
      closeTo(390 - 16, 1),
    );
    await tester.tap(find.byTooltip('Search materials'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search materials'),
      'no matching item',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching materials.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.text('No matching materials.'), findsNothing);
    final addMaterial = find.byTooltip('Add material');
    expect(find.text('Add material'), findsNothing);
    final materialButtonBounds = tester.getRect(addMaterial);
    expect(materialButtonBounds.right, closeTo(390 - 16, 1));
    expect(
      materialButtonBounds.bottom,
      lessThan(tester.getTopLeft(find.byType(NavigationBar)).dy),
    );
    final catalogScroll = tester.state<ScrollableState>(_pageScroll);
    await tester.drag(_pageScroll, const Offset(0, -580));
    await tester.pumpAndSettle();
    expect(catalogScroll.position.pixels, greaterThan(0));
    expect(tester.getRect(addMaterial), materialButtonBounds);
    await tester.tap(addMaterial);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Material name'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Projects'),
      ),
    );
    await tester.pumpAndSettle();
    final addProject = find.byTooltip('Add project');
    final addCustomer = find.byTooltip('Add customer');
    expect(find.text('Add project'), findsNothing);
    expect(find.text('Add customer'), findsNothing);
    final projectSearch = tester.getRect(find.byTooltip('Search projects'));
    expect(projectSearch.right, closeTo(390 - 16, 1));
    expect(
      projectSearch.center.dy,
      closeTo(tester.getCenter(find.text('Work records')).dy, 1),
    );
    final divider = tester.getRect(find.byType(VerticalDivider));
    final projectButton = tester.getRect(addProject);
    final customerButton = tester.getRect(addCustomer);
    expect(projectButton.center.dy, customerButton.center.dy);
    expect(
      divider.center.dx,
      inExclusiveRange(customerButton.right, projectButton.left),
    );
    await tester.tap(addProject);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Project name'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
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
    expect(find.byTooltip('Search quotations'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Search quotations'), findsNothing);
    expect(find.text('Workshop draft'), findsNothing);
    await tester.tap(find.byTooltip('New Quotation'));
    await tester.pumpAndSettle();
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
    final height = find.widgetWithText(TextFormField, 'Height (m)');
    final width = find.widgetWithText(TextFormField, 'Width (m)');
    await tester.ensureVisible(height);
    await tester.enterText(height, '2');
    await tester.ensureVisible(width);
    await tester.enterText(width, '3');
    await tester.tap(find.text('Continue to Costs'));
    await tester.pumpAndSettle();
    final extraButton = find.widgetWithText(
      FloatingActionButton,
      'Add extra material',
    );
    final extraButtonBounds = tester.getRect(extraButton);
    await tester.drag(_pageScroll, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getRect(extraButton), extraButtonBounds);
    await tester.tap(extraButton);
    await tester.pumpAndSettle();
    final pickerSearch = find.widgetWithText(TextField, 'Search materials');
    expect(pickerSearch, findsNothing);
    expect(
      tester.getRect(find.byTooltip('Search materials')).right,
      closeTo(390 - 16, 1),
    );
    await tester.tap(find.byTooltip('Search materials'));
    await tester.pumpAndSettle();
    await tester.enterText(pickerSearch, 'no matching item');
    await tester.pumpAndSettle();
    expect(find.text('No matching materials.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.text('No matching materials.'), findsNothing);
    await tester.tap(find.byTooltip('Search materials'));
    await tester.pumpAndSettle();
    await tester.enterText(pickerSearch, 'BOTTOM');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Bottom bar'));
    await tester.pumpAndSettle();
    expect(find.text('Bottom bar').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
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
    expect(find.text('Saved quotations'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
            JossSteelApp(open: ({bool sample = false}) async => store),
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
            matching: find.text('Projects'),
          ),
        );
        await tester.pumpAndSettle();
        final search = find.widgetWithText(TextField, 'Search projects');
        expect(search, findsNothing);
        await tester.tap(find.byTooltip('Search projects'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(search).focusNode?.hasFocus, isTrue);
        expect(
          tester.getRect(search).top,
          greaterThan(tester.getRect(find.byTooltip('Close search')).bottom),
        );
        await tester.enterText(search, 'West Harbor');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(longName));
        await tester.pumpAndSettle();
        expect(find.text(longName).hitTestable(), findsOneWidget);
        await tester.tap(find.text(longName));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('New Quotation'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('New Quotation'));
        await tester.pumpAndSettle();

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
        JossSteelApp(open: ({bool sample = false}) async => store),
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
