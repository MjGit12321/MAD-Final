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

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Projects'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harbor Crumb Storefront'));
    await tester.pumpAndSettle();
    expect(find.text('Saved quotations'), findsOneWidget);
    expect(find.text('Workshop draft'), findsNothing);
    await tester.tap(find.text('New Quotation'));
    await tester.pumpAndSettle();
    expect(find.text('Height (m)'), findsOneWidget);
    expect(find.text('Width (m)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _renderUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}
