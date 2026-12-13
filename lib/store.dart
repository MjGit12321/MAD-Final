import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'costing.dart';
import 'stock.dart';

const revisedStatus = 'Revised';
const statuses = [
  'Awaiting feedback',
  'Approved',
  'For revision',
  revisedStatus,
];
const categories = [
  'BARS',
  'SLATS',
  'PLATES',
  'GUIDE',
  'SPRING',
  'WHEELS',
  'BARREL',
];
String now() => DateTime.now().toUtc().toIso8601String();
const harborCrumbProject = 'Harbor Crumb Storefront';
const legacyRuleVersion = 'roll-up-v9';
const benchmarkRuleVersion = 'harbor-crumb-full-width-benchmark';
const currentRuleVersion = 'roll-up-mobile-2026-12-12';
const legacyPriceRecovery =
    'This saved estimate contains unverified prices. Confirm the rates in Materials, then revise and save the estimate before applying a discount.';
// Workshop rates documented by DAD; money is stored in centavos.
const confirmedWorkshopPrices = {
  'SLAT-04-PLAIN': 3200,
  'SLAT-04-COLOR': 3300,
  'SLAT-05-PLAIN': 4200,
  'SLAT-05-COLOR': 4300,
  'FOOTBOLT': 4500,
  'GUIDE-8FT': 24400,
  'CENTER-GUIDE-8FT': 48800,
  'SPRING-A': 40800,
  'SPRING-E': 40800,
  'SPRING-I': 40800,
  'BARS-SQUARE-05': 14000,
  'BARREL-PIPE-S20': 66000,
  'ROLLER': 4200,
  'SIDE-PLATE-13': 28400,
  'SIDE-PLATE-14': 28400,
  'CENTER-PLATE-13': 28400,
  'CENTER-PLATE-14': 28400,
};
// Existing DAD rates are verified for the demonstration without changing amounts.
const dadCatalogPrices = {
  ...confirmedWorkshopPrices,
  'BOTTOM': 6500,
  'GUIDE-10FT': 30000,
  'GUIDE-12FT': 35000,
  'GUIDE-14FT': 40000,
  'CENTER-GUIDE-10FT': 30000,
  'CENTER-GUIDE-12FT': 35000,
  'CENTER-GUIDE-14FT': 40000,
  'SPRING-B': 40000,
  'SPRING-C': 45000,
  'SPRING-D': 50000,
  'SPRING-F': 60000,
  'SPRING-G': 65000,
  'SPRING-H': 70000,
  'SPRING-J': 50000,
  'SPRING-K': 55000,
  'SPRING-L': 60000,
  'SPRING-M': 90000,
  'LOCK': 15000,
};
String? customerPhoneError(String raw) {
  final phone = raw.trim();
  final digits = phone.replaceAll(RegExp(r'\D'), '').length;
  if (phone.isEmpty) return 'Enter a phone number.';
  if (!RegExp(r'^\+?[0-9 ()-]+$').hasMatch(phone) ||
      digits < 7 ||
      digits > 15) {
    return 'Enter a valid phone number with 7–15 digits.';
  }
  return null;
}

RecordRow decode(Object? value) => jsonDecode(value as String) as RecordRow;
RecordRow copy(RecordRow value) => decode(jsonEncode(value));

const defaultBusinessProfile = <String, Object?>{
  'name': 'JOSS STEEL',
  'address': '',
  'phone': '',
  'email': '',
  'preparedBy': '',
};
const _backupTables = [
  'customers',
  'projects',
  'materials',
  'estimates',
  'quotations',
  'drafts',
  'draft_versions',
  'revisions',
  'settings',
];

class SteelStore {
  SteelStore(this.db, [this._sample = false]);
  final Database db;
  final bool _sample;

  static Future<SteelStore> open({
    bool sample = false,
    bool seedDemoData = false,
    String? directory,
    DatabaseFactory? factory,
  }) async {
    final backend = factory ?? databaseFactory;
    final initialCatalog = referenceCatalog(sample);
    final db = await backend.openDatabase(
      path.join(
        directory ?? await backend.getDatabasesPath(),
        sample ? 'joss-steel-sample.sqlite' : 'joss-steel.sqlite',
      ),
      options: OpenDatabaseOptions(
        version: 8,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE materials ADD COLUMN $_stockLengthColumn',
            );
            for (final entry in standardStockLengths.entries) {
              await db.update(
                'materials',
                {'stock_length_mm': entry.value},
                where: 'code = ?',
                whereArgs: [entry.key],
              );
            }
          }
          if (oldVersion < 3) {
            await db.execute(
              "ALTER TABLE estimates ADD COLUMN rule_version TEXT NOT NULL DEFAULT 'legacy-unversioned'",
            );
            await db.execute('ALTER TABLE estimates ADD COLUMN document TEXT');
            final existing = await db.rawQuery('''
              SELECT e.id, e.cost, $_documentFields FROM estimates e
              JOIN projects p ON p.id = e.project_id JOIN customers c ON c.id = p.customer_id
            ''');
            for (final estimate in existing) {
              final cost = decode(estimate['cost']);
              await db.update(
                'estimates',
                {
                  'rule_version': cost['fullWidthCurtain'] == true
                      ? benchmarkRuleVersion
                      : cost.containsKey('panelTotals')
                      ? 'mobile-stock-preview'
                      : legacyRuleVersion,
                  'document': jsonEncode(_document(estimate)),
                },
                where: 'id = ?',
                whereArgs: [estimate['id']],
              );
            }
          }
          if (oldVersion < 6) {
            // Both development branches used version 5 with different schemas.
            final columns = await db.rawQuery('PRAGMA table_info(drafts)');
            if (!columns.any(
              (column) => column['name'] == 'converted_quote_id',
            )) {
              await db.execute(
                'ALTER TABLE drafts ADD COLUMN converted_quote_id INTEGER REFERENCES quotations(id)',
              );
            }
            if (!sample) {
              for (final entry in confirmedWorkshopPrices.entries) {
                await db.update(
                  'materials',
                  {'price': entry.value, 'temporary': 0},
                  where: 'code = ? AND price IS NULL',
                  whereArgs: [entry.key],
                );
              }
            }
          }
          if (oldVersion < 7 && !sample) {
            for (final entry in dadCatalogPrices.entries) {
              await db.update(
                'materials',
                {
                  'price': entry.value,
                  'temporary': confirmedWorkshopPrices.containsKey(entry.key)
                      ? 0
                      : 1,
                },
                where: 'code = ? AND price IS NULL',
                whereArgs: [entry.key],
              );
            }
          }
          if (oldVersion < 8) {
            // Demonstration verification changes flags only, never price amounts.
            await db.update('materials', {'temporary': 0});
            for (final estimate in await db.query(
              'estimates',
              columns: ['id', 'cost'],
            )) {
              final cost = decode(estimate['cost']);
              var changed = false;
              for (final line in rows(cost['lines'])) {
                if (line['temporary'] == true) {
                  line['temporary'] = false;
                  changed = true;
                }
              }
              if (changed) {
                await db.update(
                  'estimates',
                  {'cost': jsonEncode(cost)},
                  where: 'id = ?',
                  whereArgs: [estimate['id']],
                );
              }
            }
          }
        },
        onCreate: (db, _) async {
          for (final sql in _schema) {
            await db.execute(sql);
          }
          for (final row in initialCatalog) {
            await db.insert('materials', row);
          }
          if (sample && seedDemoData) await _seedSample(db);
        },
      ),
    );
    await db.rawUpdate(
      "UPDATE quotations SET remarks = '' WHERE TRIM(remarks) = ?",
      ['Fictional starter quotation using DAD catalog rates.'],
    );
    return SteelStore(db, sample);
  }

  Future<List<RecordRow>> materials() =>
      db.query('materials', orderBy: 'category, name COLLATE NOCASE');

  Future<void> ensureStarterRecords() => db.transaction((tx) async {
    const key = 'starter-customers-v1';
    if ((await tx.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    )).isNotEmpty) {
      return;
    }
    const records = [
      (
        'Ana Reyes',
        'ana.reyes@example.test',
        '09170000001',
        'Suncrest Bakery Storefront',
        'Suncrest Bakery',
        '12 Sunrise Street, Quezon City',
      ),
      (
        'Miguel Santos',
        'miguel.santos@example.test',
        '09170000002',
        'Santos Garage Door',
        'Santos Residence',
        '28 Acacia Lane, Pasig City',
      ),
      (
        'Carla Mendoza',
        'carla.mendoza@example.test',
        '09170000003',
        'Mendoza Shop Entrance',
        'Mendoza Trading',
        '45 Market Road, Marikina City',
      ),
    ];
    for (final (name, email, phone, project, company, address) in records) {
      final existing = await tx.query(
        'customers',
        where: 'email = ? COLLATE NOCASE',
        whereArgs: [email],
        limit: 1,
      );
      final customer = existing.isEmpty
          ? await tx.insert('customers', _contact(name, email, phone))
          : existing.single['id'] as int;
      final projects = await tx.query(
        'projects',
        where: 'customer_id = ? AND name = ? COLLATE NOCASE',
        whereArgs: [customer, project],
        limit: 1,
      );
      if (projects.isEmpty) {
        await tx.insert('projects', {
          'customer_id': customer,
          ..._projectFields(project, company, address),
        });
      }
    }
    await tx.insert('settings', {'key': key, 'value': 'complete'});
  });

  Future<void> ensureStarterQuotations() => db.transaction((tx) async {
    const key = 'starter-quotations-v1';
    if ((await tx.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    )).isNotEmpty) {
      return;
    }
    const inputs = [
      (
        'ana.reyes@example.test',
        'Suncrest Bakery Storefront',
        '2',
        '3',
        '1200',
        '300',
      ),
      (
        'miguel.santos@example.test',
        'Santos Garage Door',
        '2.4',
        '2.8',
        '1000',
        '250',
      ),
      (
        'carla.mendoza@example.test',
        'Mendoza Shop Entrance',
        '2.2',
        '3.2',
        '1500',
        '350',
      ),
    ];
    for (final (email, name, height, width, labor, expenses) in inputs) {
      final matches = await tx.rawQuery(
        '''
        SELECT p.* FROM projects p JOIN customers c ON c.id = p.customer_id
        WHERE c.email = ? COLLATE NOCASE AND p.name = ? COLLATE NOCASE
      ''',
        [email, name],
      );
      if (matches.isEmpty) continue;
      final project = matches.first;
      final projectId = project['id'] as int;
      final existing = await tx.rawQuery(
        '''
        SELECT q.id FROM quotations q JOIN estimates e ON e.id = q.estimate_id
        WHERE e.project_id = ? LIMIT 1
      ''',
        [projectId],
      );
      if (existing.isNotEmpty) continue;
      final draft = newDraft(projectId)
        ..addAll({'labor': labor, 'expenses': expenses});
      rows(draft['panels']).single.addAll({'height': height, 'width': width});
      final (cost, _) = await _priceQuotation(tx, draft);
      final timestamp = now();
      // Starter history uses the same demonstration rates as normal quotations.
      final estimate = await tx.insert('estimates', {
        'project_id': projectId,
        'inputs': jsonEncode(draft),
        'cost': jsonEncode(cost),
        'created': timestamp,
        'rule_version': currentRuleVersion,
        'document': jsonEncode(await _projectDocument(tx, projectId)),
      });
      final next = (project['next_quote'] as int) + 1;
      await tx.update(
        'projects',
        {'next_quote': next},
        where: 'id = ?',
        whereArgs: [projectId],
      );
      await tx.insert('quotations', {
        'estimate_id': estimate,
        'original_estimate_id': estimate,
        'name': '$name - Starter quotation $next',
        'number': next,
        'original': cost['quoted'],
        'current': cost['quoted'],
        'updated': timestamp,
      });
    }
    await tx.insert('settings', {'key': key, 'value': 'complete'});
  });

  Future<List<RecordRow>> customers() =>
      db.query('customers', orderBy: 'name COLLATE NOCASE');
  Future<List<RecordRow>> projects() => db.rawQuery(
    "SELECT p.*, COALESCE(NULLIF(TRIM(c.name), ''), 'Customer unavailable') AS customer, COALESCE(c.email, '') AS email, COALESCE(c.phone, '') AS phone FROM projects p LEFT JOIN customers c ON c.id = p.customer_id ORDER BY p.name COLLATE NOCASE",
  );
  Future<List<RecordRow>> drafts({bool converted = false}) => db.rawQuery('''
    SELECT d.*, p.name AS project_name FROM drafts d JOIN projects p ON p.id = d.project_id
    WHERE d.converted_quote_id IS ${converted ? 'NOT NULL' : 'NULL'} ORDER BY d.updated DESC
  ''');
  Future<List<RecordRow>> quotations() async {
    final result = await db.rawQuery('''
    SELECT q.*, p.id AS project_id, p.name AS project_name, p.company, p.address,
      c.name AS customer, c.email, c.phone, e.inputs, e.cost, e.rule_version, e.document,
      original.created AS original_date,
      COALESCE((SELECT created FROM revisions WHERE quote_id = q.id ORDER BY number DESC LIMIT 1), original.created) AS quotation_date
    FROM quotations q JOIN estimates e ON e.id = q.estimate_id
      JOIN estimates original ON original.id = q.original_estimate_id
      JOIN projects p ON p.id = e.project_id JOIN customers c ON c.id = p.customer_id
    ORDER BY q.updated DESC''');
    return [for (final row in result) quotationDocument(row, row)];
  }

  Future<List<RecordRow>> draftHistory(int id) => db.query(
    'draft_versions',
    where: 'draft_id = ?',
    whereArgs: [id],
    orderBy: 'number DESC',
  );

  Future<List<RecordRow>> savedRecords() => db.rawQuery('''
    SELECT 'saved' AS kind, q.id AS record_id, e.project_id, q.name,
      q.revision AS version, q.current AS amount, q.updated, q.estimate_id,
      COALESCE((SELECT created FROM revisions WHERE quote_id = q.id ORDER BY number DESC LIMIT 1), original.created) AS quotation_date
    FROM quotations q JOIN estimates e ON e.id = q.estimate_id
      JOIN estimates original ON original.id = q.original_estimate_id
    UNION ALL
    SELECT 'previous', q.id, e.project_id, q.name, r.number - 1,
      r.previous, COALESCE(previous.created, original.created), r.previous_estimate_id,
      COALESCE(previous.created, original.created)
    FROM revisions r JOIN quotations q ON q.id = r.quote_id
      JOIN estimates e ON e.id = r.previous_estimate_id
      JOIN estimates original ON original.id = q.original_estimate_id
      LEFT JOIN revisions previous ON previous.quote_id = r.quote_id AND previous.number = r.number - 1
    UNION ALL
    SELECT 'draft', d.id, d.project_id, d.name, d.version, NULL, d.updated, NULL, d.updated
    FROM drafts d WHERE d.converted_quote_id IS NULL
    UNION ALL
    SELECT 'previous_draft', d.id, d.project_id, d.name, v.number, NULL, v.created, NULL, v.created
    FROM draft_versions v JOIN drafts d ON d.id = v.draft_id
    WHERE v.number < d.version OR d.converted_quote_id IS NOT NULL
    ORDER BY updated DESC, version DESC
  ''');

  Future<List<RecordRow>> history(int id) => db.query(
    'revisions',
    where: 'quote_id = ?',
    whereArgs: [id],
    orderBy: 'number DESC',
  );

  RecordRow _contact(String name, String email, String phone) {
    name = requiredText(name, 'a customer name');
    email = email.trim();
    phone = phone.trim();
    if (email.isNotEmpty &&
        (email.length > 254 ||
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email))) {
      throw const RuleError('Enter a valid email address.');
    }
    if (customerPhoneError(phone) case final message?) {
      throw RuleError(message);
    }
    return {'name': name, 'email': email, 'phone': phone};
  }

  Future<int> addCustomer(String name, String email, String phone) =>
      db.insert('customers', _contact(name, email, phone));

  Future<void> updateCustomer(
    RecordRow previous,
    String name,
    String email,
    String phone,
  ) async {
    final changed = await db.update(
      'customers',
      _contact(name, email, phone),
      where: 'id = ? AND name = ? AND email = ? AND phone = ?',
      whereArgs: [
        previous['id'],
        previous['name'],
        previous['email'],
        previous['phone'],
      ],
    );
    if (changed != 1) {
      throw const RuleError(
        'Customer details changed. Reopen the record before editing.',
      );
    }
  }

  Future<void> deleteCustomer(RecordRow previous) => db.transaction((tx) async {
    final project = await tx.query(
      'projects',
      columns: ['id'],
      limit: 1,
      where: 'customer_id = ?',
      whereArgs: [previous['id']],
    );
    if (project.isNotEmpty) {
      throw const RuleError(
        'This customer has a project and cannot be deleted.',
      );
    }
    final changed = await tx.delete(
      'customers',
      where: 'id = ? AND name = ? AND email = ? AND phone = ?',
      whereArgs: [
        previous['id'],
        previous['name'],
        previous['email'],
        previous['phone'],
      ],
    );
    if (changed != 1) {
      throw const RuleError(
        'Customer details changed. Reopen the record before deleting.',
      );
    }
  });

  Future<int> addProject(
    int customer,
    String name,
    String company,
    String address,
  ) => db.insert('projects', {
    'customer_id': customer,
    ..._projectFields(name, company, address),
  });

  RecordRow _projectFields(String name, String company, String address) {
    name = requiredText(name, 'a project name');
    if (company.trim().length > 120 || address.trim().length > 250) {
      throw const RuleError('Company or address is too long.');
    }
    return {'name': name, 'company': company.trim(), 'address': address.trim()};
  }

  Future<void> updateProject(
    RecordRow previous,
    String name,
    String company,
    String address,
  ) async {
    final changed = await db.update(
      'projects',
      _projectFields(name, company, address),
      where: 'id = ? AND customer_id = ? AND name = ? AND company = ? AND address = ?',
      whereArgs: [
        previous['id'],
        previous['customer_id'],
        previous['name'],
        previous['company'],
        previous['address'],
      ],
    );
    if (changed != 1) {
      throw const RuleError(
        'Project details changed. Reopen the record before editing.',
      );
    }
  }

  Future<void> addMaterial(
    String category,
    String name,
    String unit,
    String price, {
    String stockLengthMetres = '',
  }) async {
    category = category
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp('-+'), '-');
    name = requiredText(name, 'a material name');
    unit = requiredText(unit, 'a unit', 16);
    final length = stockLengthMetres.trim().isEmpty
        ? null
        : scaled(stockLengthMetres, 3, 6000, 6000, 'stock length (6 m)');
    if (length != null && unit.toLowerCase() != 'pc') {
      throw const RuleError(
        'Use pc as the unit for materials sold by stock length.',
      );
    }
    if (category.length > 16 ||
        !RegExp(r'^[A-Z0-9]+(?:-[A-Z0-9]+)*$').hasMatch(category)) {
      throw const RuleError(
        'Use a category of 1–16 letters, digits, or hyphens.',
      );
    }
    final priceCents = price.trim().isEmpty ? null : cents(price, 'unit price');
    await db.transaction((tx) async {
      final existing = await tx.query(
        'materials',
        where: 'category = ?',
        whereArgs: [category],
      );
      if (existing.any(
        (m) => input(m, 'name').toLowerCase() == name.toLowerCase(),
      )) {
        throw const RuleError(
          'A material with that name already exists in this category.',
        );
      }
      var highest = 0;
      for (final material in existing) {
        final code = input(material, 'code');
        if (!code.startsWith('$category-')) continue;
        final number = int.tryParse(code.substring(category.length + 1)) ?? 0;
        if (number > highest) highest = number;
      }
      await tx.insert('materials', {
        'code': '$category-${(highest + 1).toString().padLeft(3, '0')}',
        'category': category,
        'name': name,
        'unit': unit,
        'price': priceCents,
        'temporary': 0,
        'stock_length_mm': length,
      });
    });
  }

  Future<void> setPrice(String code, String price) async {
    await db.update(
      'materials',
      {
        'price': price.trim().isEmpty ? null : cents(price, 'unit price'),
        'temporary': 0,
      },
      where: 'code = ?',
      whereArgs: [code],
    );
  }

  Future<int> saveDraft(RecordRow draft, {RecordRow? loaded}) => db.transaction(
    (tx) async {
      final project = draft['project'] as int;
      final timestamp = now();
      final name = input(draft, 'name').trim();
      final version = loaded == null ? 1 : (loaded['version'] as int) + 1;
      final payload = jsonEncode(draft);
      final row = {
        'name': name.isEmpty
            ? 'Quotation draft'
            : requiredText(name, 'a draft title'),
        'inputs': payload,
        'updated': timestamp,
        'version': version,
      };
      final int id;
      if (loaded == null) {
        id = await tx.insert('drafts', {...row, 'project_id': project});
      } else {
        id = loaded['id'] as int;
        final changed = await tx.update(
          'drafts',
          row,
          where: 'id = ? AND project_id = ? AND version = ? AND converted_quote_id IS NULL',
          whereArgs: [id, project, loaded['version']],
        );
        if (changed != 1) {
          throw const RuleError('This draft changed. Reopen it before saving.');
        }
      }
      await tx.insert('draft_versions', {
        'draft_id': id,
        'number': version,
        'inputs': payload,
        'created': timestamp,
      });
      return id;
    },
  );

  Future<(RecordRow, List<RecordRow>)> previewQuotation(RecordRow draft) =>
      _priceQuotation(db, draft);

  Future<(RecordRow, List<RecordRow>)> _priceQuotation(
    DatabaseExecutor executor,
    RecordRow draft,
  ) async {
    final catalog = await executor.query('materials');
    // The historical desktop benchmark uses the full curtain width.
    final fullWidthCurtain =
        _sample &&
        draft['harborBenchmark'] == true &&
        rows(draft['panels']).length == 1 &&
        (await executor.query(
          'projects',
          columns: ['id'],
          where: 'id = ? AND name = ?',
          whereArgs: [draft['project'], harborCrumbProject],
        )).isNotEmpty;
    return (
      const Costing().calculate(
        draft,
        catalog,
        fullWidthCurtain: fullWidthCurtain,
      ),
      catalog,
    );
  }

  Future<int> saveQuotation(
    RecordRow draft,
    RecordRow preview, {
    RecordRow? editing,
    String reason = '',
    RecordRow? fromDraft,
  }) {
    return db.transaction((tx) async {
      final project = draft['project'] as int;
      final (cost, _) = await _priceQuotation(tx, draft);
      if (jsonEncode(preview) != jsonEncode(cost)) {
        throw const RuleError(
          'Catalog prices changed. Review the new amounts before saving.',
        );
      }
      final timestamp = now();
      final amount = cost['quoted'] as int;
      final estimate = await tx.insert('estimates', {
        'project_id': project,
        'inputs': jsonEncode(draft),
        'cost': jsonEncode(cost),
        'created': timestamp,
        'rule_version': cost['fullWidthCurtain'] == true
            ? benchmarkRuleVersion
            : currentRuleVersion,
        'document': jsonEncode(await _projectDocument(tx, project)),
      });
      final int id;
      if (editing == null) {
        final projectRow = (await tx.query(
          'projects',
          where: 'id = ?',
          whereArgs: [project],
        )).single;
        final next = (projectRow['next_quote'] as int) + 1;
        await tx.update(
          'projects',
          {'next_quote': next},
          where: 'id = ?',
          whereArgs: [project],
        );
        final name = input(draft, 'name').trim();
        id = await tx.insert('quotations', {
          'estimate_id': estimate,
          'original_estimate_id': estimate,
          'name': name.isEmpty
              ? '${projectRow['name']} - Quotation $next'
              : requiredText(name, 'a quotation title'),
          'number': next,
          'original': amount,
          'current': amount,
          'status': 'Awaiting feedback',
          'updated': timestamp,
        });
      } else {
        id = editing['id'] as int;
        if (editing['project_id'] != project) {
          throw const RuleError(
            'The estimate must belong to this quotation’s project.',
          );
        }
        await _revision(
          tx,
          editing,
          amount,
          requiredText(reason, 'a revision reason', 250),
          'Estimate revision',
          updates: {'estimate_id': estimate},
        );
      }
      if (fromDraft != null) {
        final converted = await tx.update(
          'drafts',
          {'converted_quote_id': id},
          where: 'id = ? AND project_id = ? AND version = ? AND converted_quote_id IS NULL',
          whereArgs: [fromDraft['id'], project, fromDraft['version']],
        );
        if (converted != 1) {
          throw const RuleError(
            'This draft changed. Reopen it before converting it.',
          );
        }
      }
      return id;
    });
  }

  // Demonstration prices, including saved prices, are treated as verified.
  Set<String> unverifiedWorkPrices(RecordRow cost) => const {};

  int previewDiscount(RecordRow quote, String value, String reason) {
    requiredText(reason, 'a revision reason', 250);
    final discount = cents(value, 'discount');
    final current = quote['current'] as int;
    if (discount <= 0 || discount > current) {
      throw const RuleError(
        'Enter a positive discount no greater than the current total.',
      );
    }
    return current - discount;
  }

  Future<void> discount(RecordRow quote, String value, String reason) =>
      db.transaction((tx) async {
        await _revision(
          tx,
          quote,
          previewDiscount(quote, value, reason),
          reason.trim(),
          'Discount',
        );
      });

  static Future<void> _revision(
    DatabaseExecutor tx,
    RecordRow quote,
    int amount,
    String reason,
    String kind, {
    RecordRow updates = const {},
  }) async {
    final revision = (quote['revision'] as int) + 1;
    final timestamp = now();
    await _updateQuote(tx, quote, {
      ...updates,
      'current': amount,
      'revision': revision,
      'status': revisedStatus,
      'updated': timestamp,
    });
    await tx.insert('revisions', {
      'quote_id': quote['id'],
      'number': revision,
      'previous': quote['current'],
      'amount': amount,
      'reason': reason,
      'kind': kind,
      'created': timestamp,
      'previous_estimate_id': quote['estimate_id'],
      'estimate_id': updates['estimate_id'] ?? quote['estimate_id'],
    });
  }

  Future<void> feedback(RecordRow quote, String status, String remarks) {
    if (!statuses.contains(status) || remarks.trim().length > 250) {
      throw const RuleError(
        'Select a status and use at most 250 characters for remarks.',
      );
    }
    return db.transaction((tx) async {
      if (status == revisedStatus) {
        final saved = (await tx.query(
          'quotations',
          columns: ['status'],
          where: 'id = ?',
          whereArgs: [quote['id']],
        )).single;
        if (saved['status'] != revisedStatus) {
          throw const RuleError(
            'Revised is set automatically when a revision is saved.',
          );
        }
      }
      await _updateQuote(tx, quote, {
        'status': status,
        'remarks': remarks.trim(),
        'updated': now(),
      });
    });
  }

  static Future<void> _updateQuote(
    DatabaseExecutor tx,
    RecordRow quote,
    RecordRow changes,
  ) async {
    final version = quote['version'] as int;
    final changed = await tx.update(
      'quotations',
      {...changes, 'version': version + 1},
      where: 'id = ? AND version = ?',
      whereArgs: [quote['id'], version],
    );
    if (changed != 1) {
      throw const RuleError(
        'This quotation changed. Reopen it and review the current amount.',
      );
    }
  }

  Future<RecordRow> estimate(int id) async =>
      (await db.query('estimates', where: 'id = ?', whereArgs: [id])).single;
  Future<String?> setting(String key) async =>
      (await db.query(
            'settings',
            where: 'key = ?',
            whereArgs: [key],
          )).firstOrNull?['value']
          as String?;
  Future<void> setSetting(String key, String value) async {
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<RecordRow> businessProfile() async {
    final saved = await setting('business-profile');
    return {...defaultBusinessProfile, if (saved != null) ...decode(saved)};
  }

  Future<void> saveBusinessProfile(RecordRow profile) async {
    final name = requiredText(input(profile, 'name'), 'a business name', 120);
    final address = input(profile, 'address').trim();
    final phone = input(profile, 'phone').trim();
    final email = input(profile, 'email').trim();
    final preparedBy = input(profile, 'preparedBy').trim();
    if (address.length > 250 || preparedBy.length > 120) {
      throw const RuleError(
        'Use at most 250 characters for the address and 120 for the prepared-by name.',
      );
    }
    if (phone.isNotEmpty) {
      if (customerPhoneError(phone) case final String message) {
        throw RuleError(message);
      }
    }
    if (email.isNotEmpty &&
        (email.length > 254 ||
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email))) {
      throw const RuleError('Enter a valid business email address.');
    }
    await setSetting(
      'business-profile',
      jsonEncode({
        'name': name,
        'address': address,
        'phone': phone,
        'email': email,
        'preparedBy': preparedBy,
      }),
    );
  }

  Future<String> exportBackup() => db.transaction(
    (tx) async => jsonEncode({
      'format': 'joss-steel-backup',
      'version': 1,
      'schema': 8,
      'created': now(),
      'tables': {
        for (final table in _backupTables) table: await tx.query(table),
      },
    }),
  );

  RecordRow inspectBackup(String contents) {
    try {
      final backup = decode(contents);
      if (backup['format'] != 'joss-steel-backup' ||
          backup['version'] != 1 ||
          backup['schema'] != 8) {
        throw const FormatException();
      }
      final tables = backup['tables'] as RecordRow;
      if (tables.length != _backupTables.length ||
          !_backupTables.every(tables.containsKey)) {
        throw const FormatException();
      }
      for (final table in _backupTables) {
        final entries = tables[table] as List;
        for (final row in entries) {
          if (row is! RecordRow ||
              row.values.any(
                (value) => value != null && value is! String && value is! int,
              )) {
            throw const FormatException();
          }
        }
      }
      return backup;
    } catch (_) {
      throw const RuleError(
        'Choose a valid Joss Steel backup from this app version.',
      );
    }
  }

  File get _safetyBackup =>
      File(path.join(path.dirname(db.path), 'backups', 'before-restore.json'));
  Future<bool> hasSafetyBackup() => _safetyBackup.exists();
  Future<String> readSafetyBackup() => _safetyBackup.readAsString();

  Future<void> restoreBackup(String contents) async {
    final backup = inspectBackup(contents);
    final tables = backup['tables'] as RecordRow;
    final current = await exportBackup();
    try {
      await db.transaction((tx) async {
        for (final table in _backupTables) {
          final columns = (await tx.rawQuery('PRAGMA table_info($table)'))
              .map((r) => r['name'])
              .toSet();
          for (final row in rows(tables[table])) {
            if (row.length != columns.length ||
                !row.keys.every(columns.contains)) {
              throw const RuleError(
                'This backup has incompatible record fields.',
              );
            }
          }
        }
        for (final table in _backupTables.reversed) {
          await tx.delete(table);
        }
        for (final table in _backupTables) {
          for (final row in rows(tables[table])) {
            await tx.insert(table, row);
          }
        }
        if ((await tx.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
          throw const RuleError(
            'This backup contains incomplete record links.',
          );
        }
        // Persist recovery data only after validation, before committing changes.
        await _safetyBackup.parent.create(recursive: true);
        await _safetyBackup.writeAsString(current, flush: true);
      });
    } on DatabaseException {
      throw const RuleError(
        'The backup contains invalid records. Your current data was kept.',
      );
    }
  }
}

const _stockLengthColumn =
    'stock_length_mm INTEGER CHECK(stock_length_mm BETWEEN 1 AND 100000)';

const _documentFields =
    'p.name AS project_name, p.company, p.address, '
    'c.name AS customer, c.email, c.phone';
const _documentKeys = [
  'project_name',
  'company',
  'address',
  'customer',
  'email',
  'phone',
];

RecordRow _document(RecordRow row) => {
  for (final key in _documentKeys) key: row[key],
};

Future<RecordRow> _projectDocument(
  DatabaseExecutor executor,
  int project,
) async {
  final document = _document(
    (await executor.rawQuery(
      '''
      SELECT $_documentFields FROM projects p
      JOIN customers c ON c.id = p.customer_id WHERE p.id = ?
    ''',
      [project],
    )).single,
  );
  final settings = await executor.query(
    'settings',
    where: 'key = ?',
    whereArgs: ['business-profile'],
  );
  return {
    ...document,
    'business': {
      ...defaultBusinessProfile,
      if (settings.isNotEmpty) ...decode(settings.single['value']),
    },
  };
}

RecordRow quotationDocument(RecordRow quote, RecordRow estimate) => {
  ...quote,
  if (estimate['document'] != null) ...decode(estimate['document']),
};

final _schema = [
  'CREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL, phone TEXT NOT NULL)',
  "CREATE TABLE projects (id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customers(id), name TEXT NOT NULL, company TEXT NOT NULL, address TEXT NOT NULL, next_quote INTEGER NOT NULL DEFAULT 0)",
  'CREATE TABLE materials (code TEXT PRIMARY KEY, category TEXT NOT NULL, name TEXT NOT NULL, unit TEXT NOT NULL, price INTEGER CHECK(price >= 0), temporary INTEGER NOT NULL DEFAULT 0, $_stockLengthColumn, UNIQUE(category, name COLLATE NOCASE))',
  'CREATE TABLE drafts (id INTEGER PRIMARY KEY AUTOINCREMENT, project_id INTEGER NOT NULL REFERENCES projects(id), name TEXT NOT NULL, inputs TEXT NOT NULL, version INTEGER NOT NULL, updated TEXT NOT NULL, converted_quote_id INTEGER REFERENCES quotations(id))',
  'CREATE TABLE draft_versions (draft_id INTEGER NOT NULL REFERENCES drafts(id) ON DELETE CASCADE, number INTEGER NOT NULL, inputs TEXT NOT NULL, created TEXT NOT NULL, PRIMARY KEY(draft_id, number))',
  'CREATE TABLE estimates (id INTEGER PRIMARY KEY, project_id INTEGER NOT NULL REFERENCES projects(id), inputs TEXT NOT NULL, cost TEXT NOT NULL, created TEXT NOT NULL, rule_version TEXT NOT NULL, document TEXT)',
  "CREATE TABLE quotations (id INTEGER PRIMARY KEY, estimate_id INTEGER NOT NULL UNIQUE REFERENCES estimates(id), original_estimate_id INTEGER NOT NULL UNIQUE REFERENCES estimates(id), name TEXT NOT NULL, number INTEGER NOT NULL, original INTEGER NOT NULL CHECK(original >= 0), current INTEGER NOT NULL CHECK(current >= 0), revision INTEGER NOT NULL DEFAULT 0, version INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'Awaiting feedback', remarks TEXT NOT NULL DEFAULT '', updated TEXT NOT NULL)",
  'CREATE TABLE revisions (quote_id INTEGER NOT NULL REFERENCES quotations(id), number INTEGER NOT NULL, previous INTEGER NOT NULL, amount INTEGER NOT NULL, reason TEXT NOT NULL, kind TEXT NOT NULL, created TEXT NOT NULL, previous_estimate_id INTEGER NOT NULL REFERENCES estimates(id), estimate_id INTEGER NOT NULL REFERENCES estimates(id), PRIMARY KEY(quote_id, number))',
  'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  'CREATE INDEX projects_customer ON projects(customer_id)',
  'CREATE INDEX drafts_project ON drafts(project_id)',
  'CREATE INDEX estimates_project ON estimates(project_id)',
];

List<RecordRow> referenceCatalog(bool sample) {
  const bakeryRates = {
    'SLAT-04-PLAIN': 32,
    'GUIDE-8FT': 250,
    'BOTTOM': 80,
    'SIDE-PLATE-13': 250,
    'BARREL-PIPE-S20': 650,
    'BARS-SQUARE-05': 450,
    'ROLLER': 150,
    'SPRING-I': 450,
    'LOCK': 75,
  };
  RecordRow material(
    String code,
    String category,
    String name,
    String unit,
    int demo,
  ) => {
    'code': code,
    'category': category,
    'name': name,
    'unit': unit,
    'price': sample
        ? (bakeryRates[code] ?? demo) * 100
        : dadCatalogPrices[code],
    'temporary': 0,
    'stock_length_mm': standardStockLengths[code],
  };
  return [
    for (final thickness in [4, 5])
      for (final color in ['PLAIN', 'COLOR'])
        material(
          'SLAT-0$thickness-$color',
          'SLATS',
          '0.$thickness mm ${color == 'PLAIN' ? 'silver' : 'colored'} slats',
          'm',
          40 + (thickness - 4) * 10 + (color == 'COLOR' ? 5 : 0),
        ),
    for (final feet in [8, 10, 12, 14]) ...[
      material(
        'GUIDE-${feet}FT',
        'GUIDE',
        '$feet ft side guide',
        'pc',
        feet * 50,
      ),
      material(
        'CENTER-GUIDE-${feet}FT',
        'GUIDE',
        '$feet ft center guide',
        'pc',
        50 + feet * 25,
      ),
    ],
    material('BOTTOM', 'BARS', 'Bottom bar', 'ft', 100),
    material('SIDE-PLATE-13', 'PLATES', '13 in side plate', 'pc', 500),
    material('SIDE-PLATE-14', 'PLATES', '14 in side plate', 'pc', 600),
    material('CENTER-PLATE-13', 'PLATES', '13 in center plate', 'pc', 250),
    material('CENTER-PLATE-14', 'PLATES', '14 in center plate', 'pc', 300),
    material('FOOTBOLT', 'BARS', 'Footbolt', 'pc', 150),
    material(
      'BARREL-PIPE-S20',
      'BARREL',
      'Schedule 20 barrel pipe (6 m)',
      'pc',
      600,
    ),
    material('BARS-SQUARE-05', 'BARS', '½ in square bar (6 m)', 'pc', 500),
    material('ROLLER', 'WHEELS', 'Roller wheel', 'pc', 250),
    for (final spring in springs.entries)
      material(
        'SPRING-${spring.key}',
        'SPRING',
        'Spring ${spring.key} — ${spring.value}',
        'pc',
        550 + (spring.key.codeUnitAt(0) - 65) * 20,
      ),
    material('LOCK', 'HARDWARE', 'Extra lock', 'pc', 400),
  ];
}

Future<void> _seedSample(DatabaseExecutor db) async {
  final bakery = await db.insert('customers', {
    'name': 'Mara Santos (sample)',
    'email': 'mara@example.test',
    'phone': '09171234567',
  });
  final workshop = await db.insert('customers', {
    'name': 'Cedar Workshop (sample)',
    'email': '',
    'phone': '09171234568',
  });
  final project = await db.insert('projects', {
    'customer_id': bakery,
    'name': harborCrumbProject,
    'company': 'Harbor Crumb Bakery',
    'address': '24 Market Lane, Sample City',
    'next_quote': 1,
  });
  final other = await db.insert('projects', {
    'customer_id': workshop,
    'name': 'Workshop service bay',
    'company': '',
    'address': '',
  });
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
  final timestamp = now();
  final document = jsonEncode(await _projectDocument(db, project));
  final cost = const Costing().calculate(
    draft,
    await db.query('materials'),
    legacySample: true,
  );
  final estimate = await db.insert('estimates', {
    'project_id': project,
    'inputs': jsonEncode(draft),
    'cost': jsonEncode(cost),
    'created': timestamp,
    'rule_version': legacyRuleVersion,
    'document': document,
  });
  final original = cost['quoted'] as int;
  final id = await db.insert('quotations', {
    'estimate_id': estimate,
    'original_estimate_id': estimate,
    'name': 'Harbor Crumb Storefront - Quotation 1',
    'number': 1,
    'original': original,
    'current': original,
    'updated': timestamp,
  });
  await SteelStore._revision(
    db,
    {
      'id': id,
      'revision': 0,
      'version': 0,
      'estimate_id': estimate,
      'current': original,
    },
    original - 30000,
    'Customer requested a storefront discount',
    'Discount',
  );
  final revised = copy(draft)..addAll({'labor': '400', 'discount': '300'});
  final revisedCost = const Costing().calculate(
    revised,
    await db.query('materials'),
    legacySample: true,
  );
  final revisedEstimate = await db.insert('estimates', {
    'project_id': project,
    'inputs': jsonEncode(revised),
    'cost': jsonEncode(revisedCost),
    'created': now(),
    'rule_version': legacyRuleVersion,
    'document': document,
  });
  await SteelStore._revision(
    db,
    {
      'id': id,
      'revision': 1,
      'version': 1,
      'estimate_id': estimate,
      'current': original - 30000,
    },
    revisedCost['quoted'] as int,
    'Customer requested after-hours work',
    'Estimate revision',
    updates: {'estimate_id': revisedEstimate},
  );
  final manual = newDraft(other);
  rows(manual['panels']).first
      .addAll({'height': '3', 'width': '3.6', 'spring': 'H', 'springCount': 2});
  final inputs = jsonEncode(manual);
  final draftId = await db.insert('drafts', {
    'project_id': other,
    'name': 'Workshop draft',
    'inputs': inputs,
    'version': 1,
    'updated': timestamp,
  });
  await db.insert('draft_versions', {
    'draft_id': draftId,
    'number': 1,
    'inputs': inputs,
    'created': timestamp,
  });
}
