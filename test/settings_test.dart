import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/settings.dart';
import 'package:joss_steel_mobile/store.dart';
import 'package:joss_steel_mobile/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late SteelStore store;
  late int project;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('mad-settings-');
    store = await SteelStore.open(
      directory: directory.path,
      factory: databaseFactoryFfi,
    );
    final customer = await store.addCustomer(
      'Settings customer',
      'settings@example.test',
      '09170000001',
    );
    project = await store.addProject(
      customer,
      'Settings project',
      'Customer company',
      'Installation address',
    );
  });
  tearDown(() async {
    await store.db.close();
    await directory.delete(recursive: true);
  });
  Future<RecordRow> quote() async {
    final form = newDraft(project);
    rows(form['panels']).single.addAll({'width': '3', 'height': '2'});
    final (cost, _) = await store.previewQuotation(form);
    final id = await store.saveQuotation(form, cost);
    return (await store.quotations()).singleWhere((q) => q['id'] == id);
  }

  test(
    'Business profile validates, persists and snapshots each quotation',
    () async {
      final original = await quote();
      expect(original['business'], defaultBusinessProfile);
      await store.saveBusinessProfile({
        'name': 'Updated workshop',
        'phone': '09170000002',
        'preparedBy': 'Alex Cruz',
      });
      final updated = await quote();
      expect((updated['business'] as RecordRow)['name'], 'Updated workshop');
      expect((updated['business'] as RecordRow)['preparedBy'], 'Alex Cruz');
      final saved = (await store.quotations()).singleWhere(
        (q) => q['id'] == original['id'],
      );
      expect(saved['business'], defaultBusinessProfile);
      expect(saved['original'], original['original']);
      await expectLater(
        store.saveBusinessProfile({'name': ''}),
        throwsA(isA<RuleError>()),
      );
      await expectLater(
        store.saveBusinessProfile({'name': 'Valid', 'email': 'bad'}),
        throwsA(isA<RuleError>()),
      );
      await expectLater(
        store.saveBusinessProfile({'name': 'Valid', 'phone': 'bad'}),
        throwsA(isA<RuleError>()),
      );
      await store.db.close();
      store = await SteelStore.open(
        directory: directory.path,
        factory: databaseFactoryFfi,
      );
      expect((await store.businessProfile())['name'], 'Updated workshop');
    },
  );

  test('Backup round trip preserves history, drafts, prices, settings and safety copy', () async {
    final original = await quote();
    await store.feedback(original, 'For revision', 'Retain these remarks');
    final pending = (await store.quotations()).single;
    await store.discount(pending, '1.01', 'Discount');
    final form = newDraft(project);
    rows(form['panels']).single.addAll({'width': '3', 'height': '2'});
    await store.saveDraft(form);
    final draft = (await store.drafts()).single;
    form['name'] = 'Updated draft';
    await store.saveDraft(form, loaded: draft);
    await store.setSetting('theme', 'dark');
    final backup = await store.exportBackup();
    final tables = store.inspectBackup(backup)['tables'];
    await store.addCustomer('Extra customer', '', '09170000002');
    await store.setPrice('BOTTOM', '999');
    await store.setSetting('theme', 'light');
    final beforeRestore = store.inspectBackup(
      await store.exportBackup(),
    )['tables'];
    await store.restoreBackup(backup);
    expect(store.inspectBackup(await store.exportBackup())['tables'], tables);
    expect(await store.hasSafetyBackup(), isTrue);
    expect(
      store.inspectBackup(await store.readSafetyBackup())['tables'],
      beforeRestore,
    );
    expect(
      (await store.quotations()).single['remarks'],
      'Retain these remarks',
    );
    expect(await store.history(original['id'] as int), hasLength(1));
    expect(await store.draftHistory(draft['id'] as int), hasLength(2));
    await store.restoreBackup(await store.readSafetyBackup());
    expect(
      store.inspectBackup(await store.exportBackup())['tables'],
      beforeRestore,
    );
  });

  test(
    'Invalid restore rolls back all records and preserves the last safety copy',
    () async {
      await quote();
      final valid = await store.exportBackup();
      await store.restoreBackup(valid);
      final safety = await store.readSafetyBackup();
      final bad = decode(valid);
      final tables = bad['tables'] as RecordRow;
      rows(tables['projects']).single['customer_id'] = 99999;
      await expectLater(
        store.restoreBackup(jsonEncode(bad)),
        throwsA(isA<RuleError>()),
      );
      expect(
        store.inspectBackup(await store.exportBackup())['tables'],
        store.inspectBackup(valid)['tables'],
      );
      expect(await store.readSafetyBackup(), safety);
      for (final contents in [
        'not json',
        '{}',
        jsonEncode({...bad, 'schema': 99}),
      ]) {
        await expectLater(
          store.restoreBackup(contents),
          throwsA(isA<RuleError>()),
        );
      }
      expect(await store.readSafetyBackup(), safety);
    },
  );

  testWidgets(
    'Settings shows compact sections and exports through native picker',
    (tester) async {
      const channel = MethodChannel('ph.josssteel/settings');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'appInfo' => {'version': '1.0.0+1'},
              'saveBackup' => true,
              _ => null,
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: steelTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsContent(
                store: store,
                theme: ThemeMode.light,
                onTheme: (_) async {},
                onRefresh: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('Business information'), findsOneWidget);
      expect(find.text('Backup and restore'), findsOneWidget);
      expect(find.text('Version 1.0.0+1'), findsOneWidget);
      expect(find.text('Reload database'), findsNothing);
      await tester.ensureVisible(find.text('Export backup'));
      await tester.tap(find.text('Export backup'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      final export = calls.singleWhere((c) => c.method == 'saveBackup');
      final data = export.arguments as Map;
      final contents = utf8.decode(data['bytes'] as List<int>);
      expect(store.inspectBackup(contents)['format'], 'joss-steel-backup');
      expect(find.text('Backup saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
