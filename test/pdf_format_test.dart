import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:joss_steel_mobile/costing.dart';
import 'package:joss_steel_mobile/quotation.dart';
import 'package:joss_steel_mobile/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (name, count, longDetails) in [
    ('single-panel', 1, false),
    ('legacy-single-panel', 1, false),
    ('five-panel-revision', 5, false),
    ('long-details', 5, true),
    ('business-profile', 1, false),
  ]) {
    test('DAD PDF layout: $name', () async {
      final draft = newDraft(1)
        ..['panels'] = [
          for (var i = 0; i < count; i++)
            newPanel()..addAll({'width': '1.5', 'height': '2'}),
        ]
        ..['openingWidth'] = '${count * 1.5}'
        ..['openingHeight'] = '2'
        ..['labor'] = '1500';
      final cost = const Costing().calculate(draft, referenceCatalog(true));
      if (name == 'legacy-single-panel') cost.remove('panelWeights');
      final revision = count == 1 ? 0 : 2;
      final amount = (cost['quoted'] as int) - (revision > 0 ? 101 : 0);
      final quote = <String, Object?>{
        if (name == 'business-profile')
          'business': {
            'name': 'JOSS STEEL FABRICATION',
            'address': '18 Workshop Road, Pasig City',
            'phone': '09170000010',
            'email': 'office@joss.example.test',
            'preparedBy': 'Alex Cruz',
          },
        'id': 9,
        'name': 'Saved quotation',
        'original_date': '2026-12-12T04:00:00Z',
        'customer': longDetails
            ? List.filled(6, 'Customer with a long name').join(' ')
            : 'Carla Mendoza',
        'phone': '09170000003',
        'email': longDetails
            ? '${List.filled(100, 'a').join()}@example.test'
            : 'carla@example.test',
        'project_name': longDetails
            ? List.filled(8, 'Warehouse entrance').join(' ')
            : 'Mendoza Shop Entrance',
        'address': longDetails
            ? List.filled(8, '45 Market Road, Marikina City').join(' ')
            : '45 Market Road, Marikina City',
        'company': longDetails
            ? List.filled(5, 'Mendoza Trading Company').join(' ')
            : 'Mendoza Trading',
      };
      final bytes = await createPdf(
        quote,
        cost,
        revision,
        amount,
        '2026-12-14T04:00:00Z',
        sample: false,
      );
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(10000));
      const output = String.fromEnvironment('PDF_LAYOUT_OUTPUT');
      if (output.isNotEmpty) {
        final directory = await Directory(output).create(recursive: true);
        await File('${directory.path}/$name.pdf').writeAsBytes(bytes);
        await File('${directory.path}/$name.json').writeAsString(
          jsonEncode({
            'amount': decimalMoney(amount),
            'prices': panelPrices(cost, amount).map(decimalMoney).toList(),
            'panels': count,
            'revision': revision,
          }),
        );
      }
    });
  }
}
