import 'package:intl/intl.dart';

import 'stock.dart';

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

(String, int)? resolveSpring(RecordRow panel, (String, int)? automatic) {
  final code = input(panel, 'spring');
  if (code.isNotEmpty) {
    final count = panel['springCount'];
    if (!springs.containsKey(code) || (count != 1 && count != 2)) {
      throw const RuleError(
        'Select a valid manual spring and one or two springs.',
      );
    }
    return (code, count as int);
  }
  return automatic;
}

RecordRow newPanel() => {
  'height': '',
  'width': '',
  'thickness': '0.4',
  'color': 'Silver',
  'spring': '',
  'springCount': 1,
  'cuts': <String, Object?>{},
  'cutCounts': <String, Object?>{},
  'slats': '',
  'adjust': <String, Object?>{},
};

RecordRow newDraft(int project) => {
  'project': project,
  'name': '',
  'panels': [newPanel()],
  'openingWidth': '',
  'openingHeight': '',
  'plate': 13,
  'extras': <RecordRow>[],
  'shared': <String, Object?>{},
  'labor': '0',
  'expenses': '0',
  'markup': '10',
  'discount': '0',
};

List<RecordRow> rows(Object? value) => (value as List).cast<RecordRow>();
String input(RecordRow row, String key) => (row[key] ?? '').toString();

final _sixMetreStockName = RegExp(
  r'(?:^|[^\d.])6(?:\.0+)?\s*(?:m|metres?|meters?)\b',
  caseSensitive: false,
);

int? stockLength(RecordRow material) {
  final configured =
      standardStockLengths[material['code']] ??
      material['stock_length_mm'] as int?;
  if (configured != null) return configured;
  final name = input(material, 'name').toLowerCase();
  final category = input(material, 'category').toUpperCase();
  return input(material, 'unit').toLowerCase() == 'pc' &&
          (_sixMetreStockName.hasMatch(name) ||
              name.contains('pipe') ||
              ((category == 'BARS' ||
                      input(material, 'code').startsWith('BARS-')) &&
                  !name.contains('bottom')))
      ? 6000
      : null;
}

int stockCutLength(
  String raw,
  int stockSize, [
  String label = 'stock cut length',
]) => scaled(raw, 3, 100, stockSize < 6000 ? stockSize : 6000, label);

const standardCutWidthError =
    'Clear the previous cut length. Standard pipe and bar cuts use the panel width.';
const stockCutPanelError = 'Choose a panel for this stock cut.';

bool supportsStock(RecordRow material, int size) =>
    size == 6000 && input(material, 'unit').toLowerCase() == 'pc';

void validateStockMaterial(RecordRow material, int size) {
  if (!supportsStock(material, size)) {
    throw RuleError(
      '${material['name']} must be 6 m stock priced per piece (pc). Replace this material with an approved catalog item.',
    );
  }
}

int extraCutLength(RecordRow extra, int? size) {
  if (size == null) {
    throw const RuleError('Cut lengths require a 6 m stock material.');
  }
  final length = stockCutLength(input(extra, 'cutLength').trim(), size);
  if ((extra['panel'] as int? ?? 0) == 0) {
    throw const RuleError(stockCutPanelError);
  }
  return length;
}

void validateOpening(RecordRow draft, String key, int expected) {
  final width = key == 'openingWidth';
  final label = width ? 'opening width' : 'opening height';
  if (scaled(input(draft, key), 3, 100, 100000, label) != expected) {
    throw RuleError(
      width
          ? 'Opening width must equal the combined panel width of ${quantity(expected)} m.'
          : 'Opening height must equal the tallest panel at ${quantity(expected)} m.',
    );
  }
}

List<int> panelPrices(RecordRow cost, int quoted) {
  final totals = (cost['panelWeights'] ?? cost['panelTotals']) as List?;
  return totals == null ? [] : allocateAmount(quoted, totals.cast<int>());
}

int wholeCount(String raw, String label) {
  final count = int.tryParse(raw);
  if (count == null || count < 1 || count > 10000) {
    throw RuleError('Enter a whole count from 1 to 10,000 for $label.');
  }
  return count;
}

class Costing {
  const Costing();

  RecordRow calculate(
    RecordRow draft,
    List<RecordRow> catalog, {
    bool legacySample = false,
    bool fullWidthCurtain = false,
  }) {
    final panels = rows(draft['panels']);
    if (panels.isEmpty || panels.length > 5) {
      throw const RuleError('Select one to five panels.');
    }
    final height = panels
        .map((p) => scaled(input(p, 'height'), 3, 100, 100000, 'height'))
        .toList();
    final width = panels
        .map((p) => scaled(input(p, 'width'), 3, 100, 100000, 'width'))
        .toList();
    final combinedWidth = width.reduce((a, b) => a + b);
    if (combinedWidth > 100000) {
      throw const RuleError('Combined panel width cannot exceed 100 metres.');
    }
    final tallest = height.reduce((a, b) => a > b ? a : b);
    for (final (key, expected) in [
      ('openingWidth', combinedWidth),
      ('openingHeight', tallest),
    ]) {
      if (panels.length > 1 || input(draft, key).trim().isNotEmpty) {
        validateOpening(draft, key, expected);
      }
    }
    final guide = [
      8,
      10,
      12,
      14,
    ].where((ft) => ft * 3048 >= tallest * 10).firstOrNull;
    final plate = draft['plate'];
    if (plate is! int || (plate != 13 && plate != 14)) {
      throw const RuleError('Select a supported plate size: 13 or 14 inches.');
    }
    final materials = {for (final row in catalog) row['code'] as String: row};
    final lines = <RecordRow>[];
    final panelMaterials = List.filled(panels.length, 0);
    final stockCuts = <String, List<StockCut>>{};
    var joinsStock = false;
    final pooledAmounts = <({int amount, List<int>? weights})>[];
    final areas = [for (final (index, w) in width.indexed) w * height[index]];

    void line(
      String code,
      int qty,
      int panel, {
      String? label,
      bool extra = false,
      List<int>? weights,
      int? stockSize,
      List<List<StockCut>>? bars,
      int? maxQuantity,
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
      final limit =
          maxQuantity ??
          (!extra && code.startsWith('SLAT-') ? 200000000 : 10000000);
      if (qty <= 0 || qty > limit) {
        throw RuleError(
          'Quantity for ${material['name']} is outside the allowed range.',
        );
      }
      final amount = roundRatio(price * qty, 1000);
      if (panel > 0 && bars == null) {
        panelMaterials[panel - 1] += amount;
      } else {
        pooledAmounts.add((amount: amount, weights: weights));
      }
      lines.add({
        'code': code,
        'name': label ?? material['name'],
        'unit': material['unit'],
        'price': price,
        'qty': qty,
        'total': amount,
        'panel': panel,
        'extra': extra,
        'temporary': false,
        if (bars != null) ...{
          'stockLength': stockSize,
          'bars': [
            for (final bar in bars)
              [
                for (final cut in bar)
                  {'panel': cut.panel, 'mm': cut.millimetres},
              ],
          ],
        },
      });
    }

    void stockLine(String code, int size, List<List<StockCut>> bars) {
      final weights = List.filled(panels.length, 0);
      for (final cut in bars.expand((bar) => bar)) {
        weights[cut.panel - 1] += cut.millimetres;
      }
      line(
        code,
        bars.length * 1000,
        panels.length == 1 ? 1 : 0,
        weights: weights,
        stockSize: size,
        bars: bars,
        maxQuantity: bars.length * 1000,
      );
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
      final spring = resolveSpring(p, lookupSpring(h, w));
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
      if (!const ['0.4', '0.5'].contains(thickness)) {
        throw const RuleError(
          'Select a supported slat thickness: 0.4 or 0.5 mm.',
        );
      }
      if (!const ['Silver', 'Blue', 'Beige'].contains(color)) {
        throw const RuleError(
          'Select a supported slat color: Silver, Blue, or Beige.',
        );
      }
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
        slats * (legacySample || fullWidthCurtain ? w : w - 30),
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
      for (final (code, defaultCuts) in [
        ('BARREL-PIPE-S20', 1),
        ('BARS-SQUARE-05', 2),
      ]) {
        final reserved = input(adjust, code).trim();
        if (reserved == 'omit') continue;
        final size = standardStockLengths[code]!;
        final material = materials[code];
        if (material != null) validateStockMaterial(material, size);
        if (legacySample) {
          part(code, code, (w + size - 1) ~/ size * 1000);
          continue;
        }
        final lengths = (p['cuts'] as RecordRow?) ?? const <String, Object?>{};
        final specified = input(lengths, code).trim();
        if (specified.isNotEmpty) {
          throw RuleError('Panel ${i + 1}: $standardCutWidthError');
        }
        final length = w;
        joinsStock = joinsStock || length > size;
        final counts = p['cutCounts'] as RecordRow? ?? const {};
        final requested = input(counts, code).trim();
        final pieces = requested.isEmpty
            ? defaultCuts
            : wholeCount(requested, '${partNames[code]} cuts');
        final cuts = <StockCut>[
          for (var piece = 0; piece < pieces; piece++)
            for (var left = length; left > 0; left -= size)
              (panel: i + 1, millimetres: left > size ? size : left),
        ];
        (stockCuts[code] ??= []).addAll(cuts);
        if (reserved.isNotEmpty) {
          final planned = planStock(size, cuts).length;
          final actual = scaled(reserved, 3, 1000, 10000000, partNames[code]!);
          if (actual % 1000 != 0 || actual ~/ 1000 < planned) {
            throw RuleError(
              'Panel ${i + 1} needs at least $planned whole stock pieces for ${partNames[code]}.',
            );
          }
          final surplus = actual - planned * 1000;
          if (surplus > 0) line(code, surplus, i + 1, extra: true);
        }
      }
      part('ROLLER', 'ROLLER', spring?.$2 == 2 ? 4000 : 3000);
      part('SPRING', 'SPRING-${spring?.$1}', (spring?.$2 ?? 0) * 1000);
    }
    final shared = draft['shared'] as RecordRow;
    for (final (key, code) in [
      ('CENTER-GUIDE', 'CENTER-GUIDE-${guide}FT'),
      ('CENTER-PLATE', 'CENTER-PLATE-$plate'),
      ('FOOTBOLT', 'FOOTBOLT'),
    ]) {
      if (panels.length == 1) break;
      final override = input(shared, key).trim();
      if (override == 'omit') continue;
      var quantity = 0;
      for (var i = 1; i < panels.length; i++) {
        // Older drafts can still carry adjustments for individual connections.
        final change = override.isEmpty ? input(shared, '$key-$i').trim() : '';
        if (change == 'omit') continue;
        final count = change.isEmpty
            ? 1
            : wholeCount(change, 'shared materials');
        quantity += count;
      }
      if (override.isNotEmpty) {
        quantity = wholeCount(override, 'shared materials');
      }
      if (quantity == 0) continue;
      if (key == 'CENTER-GUIDE' && guide == null) {
        throw const RuleError('Height exceeds a 14 ft center guide.');
      }
      line(
        code,
        quantity * 1000,
        0,
        maxQuantity: (panels.length - 1) * 10000000,
      );
    }
    for (final extra in rows(draft['extras'])) {
      final code = input(extra, 'code');
      final panel = extra['panel'] as int? ?? 0;
      if (panel < 0 || panel > panels.length) {
        throw const RuleError(
          'Choose an existing panel for each extra material.',
        );
      }
      final qty = scaled(input(extra, 'qty'), 3, 1, 10000000, 'extra quantity');
      final material = materials[code];
      final size = material == null ? null : stockLength(material);
      final cut = input(extra, 'cutLength').trim();
      if (size != null) validateStockMaterial(material!, size);
      if (cut.isNotEmpty) {
        if (qty % 1000 != 0) {
          throw const RuleError('Enter a whole number of stock cuts.');
        }
        final length = extraCutLength(extra, size);
        (stockCuts[code] ??= []).addAll(
          List.filled(qty ~/ 1000, (panel: panel, millimetres: length)),
        );
      } else {
        if (size != null && qty % 1000 != 0) {
          throw const RuleError('Enter a whole number of stock pieces.');
        }
        line(code, qty, panel, extra: true);
      }
    }
    final commonWeights = panelMaterials.any((amount) => amount > 0)
        ? List.of(panelMaterials)
        : areas;
    for (final entry in stockCuts.entries) {
      final size = stockLength(materials[entry.key] ?? {'code': entry.key})!;
      stockLine(entry.key, size, planStock(size, entry.value));
    }
    for (final pooled in pooledAmounts) {
      final shares = allocateAmount(
        pooled.amount,
        pooled.weights ?? commonWeights,
      );
      for (final (index, amount) in shares.indexed) {
        panelMaterials[index] += amount;
      }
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
      if (joinsStock) 'joinsStock': true,
      if (fullWidthCurtain) 'fullWidthCurtain': true,
      if (!legacySample)
        'panelWeights': materialsTotal == 0 ? areas : panelMaterials,
      'measurements': [
        for (var i = 0; i < panels.length; i++)
          '${panels.length == 1 ? '' : 'Panel ${i + 1} · '}${quantity(width[i])} m wide × ${quantity(height[i])} m high',
      ],
    };
  }
}
