import 'package:intl/intl.dart';

typedef RecordRow = Map<String, Object?>;

class RuleError implements Exception {
  const RuleError(this.message);
  final String message;
  @override
  String toString() => message;
}

String requiredText(String input, String label, [int max = 120]) {
  final value = input.trim();
  if (value.isEmpty || value.length > max) {
    throw RuleError('Enter $label (1–$max characters).');
  }
  return value;
}

int scaled(String input, int places, int min, int max, String label) {
  final value = input.trim();
  if (!RegExp('^(?:[0-9]+(?:\\.[0-9]{0,$places})?|\\.[0-9]{1,$places})\$')
      .hasMatch(value)) {
    throw RuleError('Enter a valid $label with up to $places decimal places.');
  }
  final parts = value.split('.');
  final factor = [1, 10, 100, 1000][places];
  final whole = parts.first.isEmpty ? 0 : int.tryParse(parts.first);
  if (whole == null || whole > max ~/ factor) {
    throw RuleError('$label is outside the allowed range.');
  }
  final result =
      whole * factor +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(places, '0')));
  if (result < min || result > max) {
    throw RuleError('$label is outside the allowed range.');
  }
  return result;
}

int cents(String value, String label) => scaled(value, 2, 0, 1000000000, label);
int roundRatio(int value, int divisor) => (value + divisor ~/ 2) ~/ divisor;
String peso(int value) => '₱${decimalMoney(value)}';
String decimalMoney(int value) =>
    NumberFormat('#,##0.00', 'en_PH').format(value / 100);
String quantity(int value) =>
    NumberFormat('0.###', 'en_PH').format(value / 1000);

const partNames = {
  'CURTAIN': 'Curtain slats',
  'COVER': 'Cover slats',
  'GUIDE': 'Side guides',
  'BOTTOM': 'Bottom bar',
  'SIDE-PLATE': 'Side plates',
  'BARREL-PIPE-S20': 'Barrel pipe',
  'BARS-SQUARE-05': 'Square bar',
  'ROLLER': 'Wheels',
  'SPRING': 'Springs',
};
const springs = {
  'A': '5 mm × 3 in × 16 ft',
  'B': '5 mm × 3 in × 18 ft',
  'C': '5 mm × 3 in × 20 ft',
  'D': '5 mm × 3 in × 24 ft',
  'E': '6 mm × 3 in × 16 ft',
  'F': '6 mm × 3 in × 18 ft',
  'G': '6 mm × 3 in × 20 ft',
  'H': '6 mm × 3 in × 24 ft',
  'I': '5.5 mm × 3 in × 16 ft',
  'J': '5.5 mm × 3 in × 18 ft',
  'K': '5.5 mm × 3 in × 20 ft',
  'L': '5.5 mm × 3 in × 24 ft',
  'M': '6 mm × 4 in × 24 ft',
};

const _matrix = [
  'i i i i i i e e f f f i2 i2 i2',
  'i i i i i i e e f f f i2 i2 i2',
  'i i i i i i e e f f f i2 i2 i2',
  'i i i i i i f f f f f i2 i2 i2',
  'i i i i i e f f f f f i2 i2 i2',
  'i i i i i e f f f h i2 i2 i2 i2',
  'i i i i i f h h h i2 i2 i2 i2 i2',
  'i i i i i f h h h i2 i2 i2 h2 h2',
  'i i e e f f h i2 i2 i2 i2 h2 h2 h2',
  'i i e e f h h i2 i2 i2 i2 h2 h2 h2',
  'i i e e f h i2 i2 i2 i2 h2 h2 h2 h2',
  'i i e e f h i2 i2 i2 i2 h2 h2 h2 h2',
];

(String, int)? lookupSpring(int height, int width) {
  if (height < 800 || height > 3800 || width < 800 || width > 3400) return null;
  final row = (height + 199) ~/ 200 - 8;
  if (row < 0) return null;
  final cell = _matrix[row].split(' ')[(width + 199) ~/ 200 - 4];
  return (cell[0].toUpperCase(), cell.length);
}

RecordRow newPanel() => {
  'height': '',
  'width': '',
  'thickness': '0.4',
  'color': 'Silver',
  'spring': '',
  'springCount': 1,
  'slats': '',
  'adjust': <String, Object?>{},
};

RecordRow newDraft(int project) => {
  'project': project,
  'name': '',
  'panels': [newPanel()],
  'plate': 13,
  'extras': <RecordRow>[],
  'shared': <String, Object?>{},
  'labor': '0',
  'expenses': '0',
  'markup': '0',
  'discount': '0',
};

List<RecordRow> rows(Object? value) => (value as List).cast<RecordRow>();
String input(RecordRow row, String key) => (row[key] ?? '').toString();

class Costing {
  const Costing();

  RecordRow calculate(RecordRow draft, List<RecordRow> catalog) {
    final panels = rows(draft['panels']);
    if (panels.isEmpty || panels.length > 3) {
      throw const RuleError('Select one to three panels.');
    }
    final height = panels
        .map((p) => scaled(input(p, 'height'), 3, 100, 100000, 'height'))
        .toList();
    final width = panels
        .map((p) => scaled(input(p, 'width'), 3, 100, 100000, 'width'))
        .toList();
    if (width.reduce((a, b) => a + b) > 100000) {
      throw const RuleError('Combined panel width cannot exceed 100 metres.');
    }
    final tallest = height.reduce((a, b) => a > b ? a : b);
    final guide = [
      8,
      10,
      12,
      14,
    ].where((ft) => ft * 3048 >= tallest * 10).firstOrNull;
    final plate = draft['plate'] as int;
    final materials = {for (final row in catalog) row['code'] as String: row};
    final lines = <RecordRow>[];

    void line(
      String code,
      int qty,
      int panel, {
      String? label,
      bool extra = false,
    }) {
      final material = materials[code];
      if (material == null) {
        throw RuleError('Material $code is missing from the catalog.');
      }
      final price = material['price'] as int?;
      if (price == null) {
        throw RuleError(
          'Set a unit price for ${material['name']} in Materials.',
        );
      }
      final limit = !extra && code.startsWith('SLAT-') ? 200000000 : 10000000;
      if (qty <= 0 || qty > limit) {
        throw RuleError(
          'Quantity for ${material['name']} is outside the allowed range.',
        );
      }
      lines.add({
        'code': code,
        'name': label ?? material['name'],
        'unit': material['unit'],
        'price': price,
        'qty': qty,
        'total': roundRatio(price * qty, 1000),
        'panel': panel,
        'extra': extra,
        'temporary': material['temporary'] == 1,
      });
    }

    for (var i = 0; i < panels.length; i++) {
      final p = panels[i];
      final h = height[i], w = width[i];
      final adjust = p['adjust'] as RecordRow;
      final outside = i == 0 || i == panels.length - 1;
      final needsGuide = outside && adjust['GUIDE'] != 'omit';
      if (needsGuide && guide == null) {
        throw const RuleError(
          'Height exceeds a 14 ft guide. Confirm the arrangement with the installer.',
        );
      }
      var spring = lookupSpring(h, w);
      final manual = input(p, 'spring');
      if (spring == null && springs.containsKey(manual)) {
        spring = (manual, p['springCount'] as int);
      }
      if (spring == null &&
          (adjust['SPRING'] != 'omit' || adjust['ROLLER'] != 'omit')) {
        throw RuleError(
          'Panel ${i + 1} has no spring matrix entry. Choose a spring and quantity manually.',
        );
      }
      final slatsText = input(p, 'slats').trim();
      final slats = slatsText.isEmpty
          ? (h + 61) ~/ 62
          : int.tryParse(slatsText);
      if (slats == null || slats < 1 || slats > 200000) {
        throw const RuleError('Enter a whole slat count from 1 to 200,000.');
      }
      final thickness = input(p, 'thickness'), color = input(p, 'color');
      final slat =
          'SLAT-${thickness.replaceAll('.', '')}-${color == 'Silver' ? 'PLAIN' : 'COLOR'}';
      void part(
        String key,
        String code,
        int defaultQty, {
        int places = 0,
        String? title,
      }) {
        final change = adjust[key] as String?;
        if (change == 'omit') return;
        final factor = [1000, 100, 10, 1][places];
        final qty = change == null || change.isEmpty
            ? defaultQty
            : scaled(
                    change,
                    places == 0 ? 3 : places,
                    1,
                    200000000,
                    partNames[key]!,
                  ) *
                  (places == 0 ? 1 : factor);
        if (places == 0 && qty % 1000 != 0) {
          throw RuleError('Use whole pieces for ${partNames[key]}.');
        }
        if ((key == 'SPRING' ||
                key == 'ROLLER' ||
                key == 'COVER' ||
                (key == 'CURTAIN' && slatsText.isNotEmpty)) &&
            qty != defaultQty) {
          throw RuleError(
            '${partNames[key]} must match the selected configuration.',
          );
        }
        line(code, qty, i + 1, label: title);
      }

      part(
        'CURTAIN',
        slat,
        slats * w,
        places: 3,
        title: 'Slats — $thickness mm, $color',
      );
      part(
        'COVER',
        slat,
        (plate == 13 ? 8 : 9) * w,
        places: 3,
        title: 'Cover slats — $thickness mm, $color',
      );
      if (outside) {
        part('GUIDE', 'GUIDE-${guide}FT', panels.length == 1 ? 2000 : 1000);
      }
      part('BOTTOM', 'BOTTOM', roundRatio(w * 100, 3048) * 100, places: 1);
      if (outside) {
        part(
          'SIDE-PLATE',
          'SIDE-PLATE-$plate',
          panels.length == 1 ? 2000 : 1000,
        );
      }
      final stock = (w + 5999) ~/ 6000 * 1000;
      part('BARREL-PIPE-S20', 'BARREL-PIPE-S20', stock);
      part('BARS-SQUARE-05', 'BARS-SQUARE-05', stock);
      part('ROLLER', 'ROLLER', spring?.$2 == 2 ? 4000 : 3000);
      part('SPRING', 'SPRING-${spring?.$1}', (spring?.$2 ?? 0) * 1000);
    }
    final shared = draft['shared'] as RecordRow;
    for (var i = 1; i < panels.length; i++) {
      for (final item in [
        ('CENTER-GUIDE', 'CENTER-GUIDE-${guide}FT'),
        ('CENTER-PLATE', 'CENTER-PLATE-$plate'),
        ('FOOTBOLT', 'FOOTBOLT'),
      ]) {
        final change = shared['${item.$1}-$i'] as String?;
        if (change == 'omit') continue;
        if (item.$1 == 'CENTER-GUIDE' && guide == null) {
          throw const RuleError('Height exceeds a 14 ft center guide.');
        }
        final count = change == null || change.isEmpty
            ? 1
            : int.tryParse(change);
        if (count == null || count < 1 || count > 10000) {
          throw const RuleError(
            'Use positive whole pieces for shared materials.',
          );
        }
        line(
          item.$2,
          count * 1000,
          0,
          label:
              'Panels $i–${i + 1} · ${materials[item.$2]?['name'] ?? item.$2}',
        );
      }
    }
    for (final extra in rows(draft['extras'])) {
      line(
        input(extra, 'code'),
        scaled(input(extra, 'qty'), 3, 1, 10000000, 'extra quantity'),
        0,
        extra: true,
      );
    }
    if (lines.isEmpty) throw const RuleError('Include at least one material.');
    final materialsTotal = lines.fold<int>(
      0,
      (total, line) => total + (line['total'] as int),
    );
    final labor = cents(input(draft, 'labor'), 'labor'),
        expenses = cents(input(draft, 'expenses'), 'expenses');
    final rate = scaled(
      input(draft, 'markup'),
      2,
      0,
      10000,
      'markup percentage',
    );
    final markup =
        (materialsTotal ~/ 10000) * rate +
        roundRatio((materialsTotal % 10000) * rate, 10000);
    final total = materialsTotal + labor + expenses + markup;
    final discount = cents(input(draft, 'discount'), 'discount');
    if (discount > total) {
      throw const RuleError('Discount cannot exceed the calculated total.');
    }
    return {
      'lines': lines,
      'materials': materialsTotal,
      'labor': labor,
      'expenses': expenses,
      'markup': markup,
      'total': total,
      'discount': discount,
      'quoted': total - discount,
      'measurements': [
        for (var i = 0; i < panels.length; i++)
          '${panels.length == 1 ? '' : 'Panel ${i + 1} · '}${quantity(width[i])} m wide × ${quantity(height[i])} m high',
      ],
    };
  }
}
