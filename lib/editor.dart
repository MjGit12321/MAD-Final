import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class QuoteEditor extends StatefulWidget {
  const QuoteEditor({
    super.key,
    required this.store,
    required this.projects,
    required this.catalog,
    this.draft,
    this.quote,
    this.project,
    this.sample = false,
  });
  final SteelStore store;
  final List<RecordRow> projects, catalog;
  final RecordRow? draft, quote;
  final int? project;
  final bool sample;

  @override
  State<QuoteEditor> createState() => _QuoteEditorState();
}

enum _EditorStep { door, costs, review }

class _QuoteEditorState extends State<QuoteEditor> {
  late RecordRow form;
  late String savedInputs;
  int activePanel = 0;
  final panelDimensionVersions = <RecordRow, int>{};
  bool exitPending = false;
  final invalidFocus = FocusNode();
  late List<RecordRow> catalog = widget.catalog;
  RecordRow? preview;
  String? error;
  bool busy = false;
  int generation = 0;
  _EditorStep step = _EditorStep.door;
  (RecordRow, String)? invalidField;
  String? fieldError;
  final firstInvalidField = GlobalKey();
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    invalidFocus.dispose();
    super.dispose();
  }

  String? errorFor(RecordRow row, String key) =>
      invalidField == (row, key) ? fieldError : null;

  void showFieldError(
    RecordRow row,
    String key,
    String message,
    _EditorStep location,
  ) {
    FocusScope.of(context).unfocus();
    setState(() {
      step = location;
      error = null;
      final panel = panels.indexWhere(
        (panel) =>
            identical(panel, row) ||
            identical(panel['adjust'], row) ||
            identical(panel['cuts'], row) ||
            identical(panel['cutCounts'], row),
      );
      if (panel >= 0) activePanel = panel;
      if (extras.any((extra) => identical(extra, row))) {
        error = message;
        final assigned = row['panel'] as int? ?? 0;
        activePanel = assigned > 0 && assigned <= panels.length
            ? assigned - 1
            : 0;
      }
      invalidField = (row, key);
      if (panels.any(
            (panel) =>
                identical(panel['adjust'], row) ||
                identical(panel['cuts'], row) ||
                identical(panel['cutCounts'], row),
          ) ||
          key == 'slats')
        error = message;
      fieldError = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target =
          firstInvalidField.currentContext ??
          (extras.any((extra) => identical(extra, row))
              ? GlobalObjectKey(row).currentContext
              : null);
      if (target != null) {
        Scrollable.ensureVisible(target, alignment: .15);
        if (firstInvalidField.currentContext != null)
          invalidFocus.requestFocus();
      }
    });
  }

  void changeStep(_EditorStep next) {
    FocusScope.of(context).unfocus();
    setState(() {
      step = next;
      error = null;
      invalidField = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  List<RecordRow> get panels => rows(form['panels']);
  List<RecordRow> get extras => rows(form['extras']);

  @override
  void initState() {
    super.initState();
    final quote = widget.quote;
    final existing = quote ?? widget.draft;
    form = existing == null
        ? newDraft(widget.project ?? widget.projects.first['id'] as int)
        : decode(existing['inputs']);
    for (final panel in panels) {
      // Earlier editors could retain a dormant manual selection after a matrix match.
      if (!panel.containsKey('cuts')) {
        if (automaticSpring(panel) != null) panel['spring'] = '';
        panel['cuts'] = <String, Object?>{};
      }
      panel.putIfAbsent('cutCounts', () => <String, Object?>{});
    }
    for (final extra in extras) {
      extra.putIfAbsent('panel', () => 0);
    }
    if (quote != null) {
      final retained =
          (decode(quote['cost'])['total'] as int) - (quote['current'] as int);
      form['discount'] = (retained / 100).toStringAsFixed(2);
    }
    savedInputs = jsonEncode(form);
  }

  Future<bool> confirmDiscard() async {
    if (jsonEncode(form) == savedInputs) return true;
    return await showAppMessage(
          context,
          title: 'Discard unsaved changes?',
          message: 'Your unsaved changes will be lost.',
          tone: AppModalTone.destructive,
          action: 'Discard changes',
          cancel: 'Keep editing',
        ) ??
        false;
  }

  Future<void> leaveEditor() async {
    if (busy || exitPending) return;
    exitPending = true;
    final discard = await confirmDiscard();
    if (mounted && discard) Navigator.pop(context);
    exitPending = false;
  }

  Widget field(
    RecordRow row,
    String key,
    String label, {
    bool numeric = true,
    bool compact = true,
    VoidCallback? changed,
  }) => Padding(
    key: ValueKey((row, key, panelDimensionVersions[row] ?? 0)),
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorFor(row, key) != null)
          SizedBox(key: firstInvalidField, height: 1),
        TextFormField(
          style: compact ? const TextStyle(fontSize: 14) : null,
          focusNode: invalidField == (row, key) ? invalidFocus : null,
          initialValue: input(row, key),
          decoration: controlDecoration(
            label: label,
            error: errorFor(row, key),
          ),
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          onChanged: (value) {
            row[key] = value;
            if (errorFor(row, key) != null) setState(() => fieldError = null);
            changed?.call();
          },
        ),
      ],
    ),
  );

  Widget menu<T extends Object>(
    RecordRow row,
    String key,
    String label,
    Map<T, String> values, {
    bool compact = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorFor(row, key) != null)
          SizedBox(key: firstInvalidField, height: 1),
        select<T>(
          label,
          row[key] as T,
          values,
          (value) => setState(() {
            row[key] = value;
            if (errorFor(row, key) != null) fieldError = null;
          }),
          errorText: errorFor(row, key),
          focusNode: invalidField == (row, key) ? invalidFocus : null,
          compact: compact,
        ),
      ],
    ),
  );

  (String, int)? automaticSpring(RecordRow row) {
    try {
      return lookupSpring(
        scaled(input(row, 'height'), 3, 100, 100000, 'height'),
        scaled(input(row, 'width'), 3, 100, 100000, 'width'),
      );
    } on RuleError {
      return null;
    }
  }

  Widget panel(RecordRow row, int index) {
    final automatic = automaticSpring(row);
    final selectedSpring = resolveSpring(row, automatic);
    final outside = index == 0 || index == panels.length - 1;
    final cost = liveMaterialCost();
    final subtotal = cost == null
        ? null
        : (cost['panelWeights'] as List)[index] as int;
    final palette = SteelPalette.of(context);
    return card(
      Column(
        key: ObjectKey(row),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.view_column_outlined, size: 20, color: palette.focus),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Panel ${index + 1}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Subtotal ',
                        style: TextStyle(color: palette.secondary),
                      ),
                      TextSpan(
                        text: subtotal == null ? '—' : peso(subtotal),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.inset,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Measurements',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                panelFieldPair(
                  field(
                    row,
                    'width',
                    'Width (m)',
                    compact: true,
                    changed: () => panelDimensionChanged(index, 'width'),
                  ),
                  field(
                    row,
                    'height',
                    'Height (m)',
                    compact: true,
                    changed: () => panelDimensionChanged(index, 'height'),
                  ),
                ),
                const Divider(height: 20),
                const Text(
                  'Slat specifications',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                panelFieldPair(
                  menu(row, 'thickness', 'Thickness (mm)', const {
                    '0.4': '0.4',
                    '0.5': '0.5',
                  }, compact: true),
                  menu(row, 'color', 'Color', const {
                    'Silver': 'Silver',
                    'Blue': 'Blue',
                    'Beige': 'Beige',
                  }, compact: true),
                ),
                Text(
                  '${form['plate'] == 13 ? 8 : 9} cover slats',
                  style: TextStyle(color: palette.secondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Material takeoff',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: busy || !catalog.any(availableExtra)
                    ? null
                    : () => addExtra(panel: index + 1),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add material'),
              ),
            ],
          ),
          if ((row['adjust'] as RecordRow).values.contains('omit') ||
              (form['shared'] as RecordRow).values.contains('omit'))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: ValueKey('restore-materials-$index'),
                onPressed: busy ? null : () => restoreTakeoffMaterials(row),
                child: const Text('Restore materials'),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            color: palette.total,
            child: const Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'Material',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Qty',
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Subtotal',
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(width: appControlHeight),
              ],
            ),
          ),
          if (cost == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Complete panel measurements and material selections to calculate subtotals.',
                style: TextStyle(fontSize: 12, color: palette.secondary),
              ),
            ),
          for (final entry in partNames.entries)
            if (outside || !['GUIDE', 'SIDE-PLATE'].contains(entry.key))
              panelMaterial(
                row,
                index,
                entry.key,
                entry.value,
                selectedSpring?.$1,
                cost,
              ),
          if ((row['adjust'] as RecordRow)['SPRING'] == 'omit')
            springSelection(row),
          for (final (extraIndex, extra) in extras.indexed)
            if ((extra['panel'] as int? ?? 0) == index + 1 ||
                (extra['panel'] as int? ?? 0) <= 0 ||
                (extra['panel'] as int? ?? 0) > panels.length)
              extraInputs(extra, extraIndex, cost: cost),
          if (panels.length > 1) sharedMaterials(),
        ],
      ),
    );
  }

  int? dimensionValue(RecordRow row, String key) {
    try {
      return scaled(input(row, key), 3, 100, 100000, key);
    } on RuleError {
      return null;
    }
  }

  void writePanelDimension(RecordRow panel, String key, int millimetres) {
    if (dimensionValue(panel, key) == millimetres) return;
    panel[key] = quantity(millimetres);
    panelDimensionVersions[panel] = (panelDimensionVersions[panel] ?? 0) + 1;
  }

  String? fitPanelWidths(int? editedIndex) {
    final opening = dimensionValue(form, 'openingWidth');
    if (opening == null) return null;
    if (opening < panels.length * 100) {
      return 'The opening must allow at least 0.1 m of width per panel.';
    }
    var remaining = opening;
    if (editedIndex != null) {
      final edited = dimensionValue(panels[editedIndex], 'width');
      if (edited == null) return null;
      remaining -= edited;
      if (panels.length == 1) {
        return remaining == 0
            ? null
            : 'Panel width must match the fixed opening width of ${quantity(opening)} m.';
      }
      if (remaining < (panels.length - 1) * 100) {
        return 'Leave at least 0.1 m for every other panel. This panel can be at most ${quantity(opening - (panels.length - 1) * 100)} m wide.';
      }
      if (panels.length > 2) {
        final widths = panels
            .map((panel) => dimensionValue(panel, 'width'))
            .toList();
        if (widths.any((width) => width == null)) return null;
        final total = widths.nonNulls.fold<int>(0, (sum, width) => sum + width);
        return total == opening
            ? null
            : 'Combined panel width is ${quantity(total)} m; the fixed opening is ${quantity(opening)} m. Adjust the independent panel widths.';
      }
    }
    final targets = [
      for (var index = 0; index < panels.length; index++)
        if (index != editedIndex) panels[index],
    ];
    // Full panel widths fit the opening; Costing applies slat clearance once.
    final share = remaining ~/ targets.length;
    final remainder = remaining % targets.length;
    for (var index = 0; index < targets.length; index++) {
      writePanelDimension(
        targets[index],
        'width',
        share + (index < remainder ? 1 : 0),
      );
    }
    return null;
  }

  String? fitPanelHeights(int? editedIndex) {
    final opening = dimensionValue(form, 'openingHeight');
    if (opening == null) return null;
    if (editedIndex != null) {
      final edited = dimensionValue(panels[editedIndex], 'height');
      if (edited == null) return null;
      if (edited > opening || (panels.length == 1 && edited != opening)) {
        return panels.length == 1
            ? 'Panel height must match the fixed opening height of ${quantity(opening)} m.'
            : 'Panel height cannot exceed the fixed opening height of ${quantity(opening)} m.';
      }
      return panels.any((panel) => dimensionValue(panel, 'height') == opening)
          ? null
          : 'The tallest panel must match the fixed opening height of ${quantity(opening)} m.';
    }
    for (var index = 0; index < panels.length; index++) {
      if (index == editedIndex) continue;
      final height = dimensionValue(panels[index], 'height');
      if (height == null || height > opening)
        writePanelDimension(panels[index], 'height', opening);
    }
    if (!panels.any((panel) => dimensionValue(panel, 'height') == opening)) {
      final remaining = [
        for (var index = 0; index < panels.length; index++)
          if (index != editedIndex) panels[index],
      ];
      if (remaining.isNotEmpty)
        writePanelDimension(remaining.first, 'height', opening);
    }
    return null;
  }

  String? fitPanels({int? editedIndex, String? dimension}) {
    final widthError = dimension == 'height'
        ? null
        : fitPanelWidths(editedIndex);
    final heightError = dimension == 'width'
        ? null
        : fitPanelHeights(editedIndex);
    return widthError ?? heightError;
  }

  void panelDimensionChanged(int index, String dimension) => setState(() {
    error = fitPanels(editedIndex: index, dimension: dimension);
  });

  void openingDimensionChanged(String dimension) => setState(() {
    error = fitPanels(dimension: dimension);
  });

  void changePanelCount(int value) => setState(() {
    // Keep added materials when their former panel is removed, including cuts
    // which require an explicit panel assignment rather than a shared one.
    for (final extra in extras) {
      if ((extra['panel'] as int? ?? 0) > value) extra['panel'] = value;
    }
    form['panels'] = [
      ...panels.take(value),
      for (var index = panels.length; index < value; index++) newPanel(),
    ];
    if (value != 1) form.remove('harborBenchmark');
    if (activePanel >= value) activePanel = value - 1;
    (form['shared'] as RecordRow).removeWhere(
      (key, _) => (int.tryParse(key.split('-').last) ?? 0) >= value,
    );
    panelDimensionVersions.removeWhere(
      (panel, _) => !panels.any((current) => identical(current, panel)),
    );
    error = fitPanels();
  });

  Widget panelFieldPair(Widget first, Widget second) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: first),
        const SizedBox(width: 8),
        Expanded(child: second),
      ],
    ),
  );

  RecordRow? liveMaterialCost({bool materialsOnly = true}) {
    final sizes = panels.map(panelDimensions).toList();
    if (sizes.any((size) => size == null)) return null;
    final live = copy(form);
    live.addAll({
      if (materialsOnly) ...{
        'labor': '0',
        'expenses': '0',
        'markup': '0',
        'discount': '0',
      },
    });
    try {
      if (panels.length == 1) {
        for (final (key, value) in [
          ('openingWidth', sizes.single!.$1),
          ('openingHeight', sizes.single!.$2),
        ]) {
          if (input(live, key).trim().isNotEmpty)
            validateOpening(live, key, value);
        }
      }
      return const Costing().calculate(
        live,
        catalog,
        fullWidthCurtain:
            widget.sample &&
            form['harborBenchmark'] == true &&
            panels.length == 1 &&
            widget.projects.any(
              (project) =>
                  project['id'] == form['project'] &&
                  project['name'] == harborCrumbProject,
            ),
      );
    } on RuleError {
      return null;
    }
  }

  Future<void> removeTakeoffMaterial(
    RecordRow values,
    String key,
    String label,
  ) async {
    if (busy) return;
    final confirmed = await showAppMessage(
      context,
      title: 'Remove material?',
      message: 'Remove $label from this draft? Automatic totals will update.',
      tone: AppModalTone.destructive,
      action: 'Remove',
      cancel: 'Cancel',
    );
    if (confirmed == true && mounted)
      setState(() {
        values[key] = 'omit';
        error = null;
      });
  }

  Future<void> restoreTakeoffMaterials(RecordRow panel) async {
    final confirmed = await showAppMessage(
      context,
      title: 'Restore materials?',
      message: 'Restore removed standard and shared materials using automatic quantities. Other saved adjustments remain unchanged.',
      tone: AppModalTone.confirmation,
      action: 'Restore',
      cancel: 'Cancel',
    );
    if (confirmed == true && mounted)
      setState(() {
        (panel['adjust'] as RecordRow).removeWhere(
          (_, value) => value == 'omit',
        );
        (form['shared'] as RecordRow).removeWhere(
          (_, value) => value == 'omit',
        );
        error = null;
      });
  }

  Future<void> editTakeoffQuantity(
    RecordRow panel,
    String key,
    String label,
    String initial,
  ) async {
    if (busy) return;
    final stock = key == 'BARREL-PIPE-S20' || key == 'BARS-SQUARE-05';
    if (key == 'COVER' ||
        key == 'SPRING' ||
        key == 'ROLLER' ||
        (stock && panels.length > 1))
      return;
    final quantity = await entryDialog<String>(
      context,
      'Edit $label',
      [
        FieldSpec(
          key == 'CURTAIN'
              ? 'Slat count'
              : stock
              ? 'Required cut pieces'
              : key == 'BOTTOM'
              ? 'Quantity (ft)'
              : 'Quantity',
          initial: initial == '—' ? '' : initial,
          numeric: true,
        ),
      ],
      (values) async {
        final value = values.single.trim();
        if (key == 'CURTAIN') {
          final count = int.tryParse(value);
          if (count == null || count < 1 || count > 200000)
            throw const RuleError('Enter 1–200,000 whole slats.');
        } else if (key == 'BOTTOM') {
          scaled(value, 1, 1, 100000, 'bottom-bar quantity in feet');
        } else {
          wholeCount(value, label);
        }
        return value;
      },
      header: const Text(
        'Apply this quantity to the current draft. Totals update automatically.',
      ),
      action: 'Apply',
    );
    if (quantity != null && mounted)
      setState(() {
        final values = panel['adjust'] as RecordRow;
        if (key == 'CURTAIN') {
          panel['slats'] = quantity;
          values.remove(key);
        } else if (stock) {
          (panel['cutCounts'] as RecordRow)[key] = quantity;
          values.remove(key);
        } else {
          values[key] = quantity;
        }
        error = null;
      });
  }

  Widget springSelection(RecordRow panel) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      menu(panel, 'spring', 'Spring selection', {
        '': 'Automatic (spring matrix)',
        for (final entry in springs.entries)
          entry.key: '${entry.key} · ${entry.value}',
      }),
      if (input(panel, 'spring').isNotEmpty)
        menu(panel, 'springCount', 'Manual spring quantity', const {
          1: '1 spring',
          2: '2 springs',
        }),
    ],
  );

  Widget panelMaterial(
    RecordRow panel,
    int index,
    String key,
    String label,
    String? springCode,
    RecordRow? cost,
  ) {
    final values = panel['adjust'] as RecordRow;
    if (values[key] == 'omit') return const SizedBox.shrink();
    final stock = key == 'BARREL-PIPE-S20' || key == 'BARS-SQUARE-05';
    final line = cost == null
        ? null
        : rows(cost['lines']).where((line) {
            if (line['extra'] == true ||
                (line['panel'] != index + 1 && !(stock && line['panel'] == 0)))
              return false;
            final code = input(line, 'code');
            return switch (key) {
              'CURTAIN' => input(line, 'name').startsWith('Slats —'),
              'COVER' => input(line, 'name').startsWith('Cover slats —'),
              'GUIDE' => code.startsWith('GUIDE-'),
              'SIDE-PLATE' => code.startsWith('SIDE-PLATE-'),
              'SPRING' => code == 'SPRING-$springCode',
              _ => code == key,
            };
          }).firstOrNull;
    final height = dimensionValue(panel, 'height');
    final count = key == 'CURTAIN'
        ? (input(panel, 'slats').isNotEmpty
              ? input(panel, 'slats')
              : height == null
              ? '—'
              : '${(height + 61) ~/ 62}')
        : key == 'COVER'
        ? '${form['plate'] == 13 ? 8 : 9}'
        : stock
        ? (input(panel['cutCounts'] as RecordRow, key).isNotEmpty
              ? input(panel['cutCounts'] as RecordRow, key)
              : key == 'BARREL-PIPE-S20'
              ? '1'
              : '2')
        : input(values, key).isNotEmpty
        ? input(values, key)
        : line == null
        ? '—'
        : quantity(line['qty'] as int);
    final readOnly =
        key == 'COVER' ||
        key == 'SPRING' ||
        key == 'ROLLER' ||
        (stock && panels.length > 1);
    final specification = switch (key) {
      'CURTAIN' ||
      'COVER' => "${panel['thickness']} mm · ${panel['color']} · slats",
      'SIDE-PLATE' => "${form['plate']} in",
      'SPRING' => springs[springCode] ?? 'Select a spring for these dimensions',
      'BARREL-PIPE-S20' ||
      'BARS-SQUARE-05' => 'Cut pieces at panel width · pooled 6 m stock',
      _ => line == null ? '' : input(line, 'unit'),
    };
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (specification.isNotEmpty)
                  Text(
                    specification,
                    style: TextStyle(
                      fontSize: 12,
                      color: SteelPalette.of(context).secondary,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: readOnly
                ? Text(
                    count,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 12),
                  )
                : TextButton(
                    key: ValueKey('edit-$index-$key'),
                    onPressed: busy
                        ? null
                        : () => editTakeoffQuantity(panel, key, label, count),
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerRight,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(24, appControlHeight),
                    ),
                    child: Text(
                      count,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              stock && panels.length > 1
                  ? 'Shared'
                  : line == null
                  ? '—'
                  : peso(line['total'] as int),
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            key: ValueKey('remove-$index-$key'),
            tooltip: 'Remove $label',
            icon: const Icon(Icons.close, size: 18),
            onPressed: busy
                ? null
                : () => removeTakeoffMaterial(values, key, label),
          ),
        ],
      ),
    );
    final legacyCut = input(panel['cuts'] as RecordRow, key).isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (key == 'SPRING') springSelection(panel),
        if (stock && legacyCut)
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    final confirmed = await showAppMessage(
                      context,
                      title: 'Use panel width?',
                      message: 'Clear the saved custom cut length and use this panel’s width.',
                      tone: AppModalTone.confirmation,
                      action: 'Use panel width',
                      cancel: 'Cancel',
                    );
                    if (confirmed == true && mounted)
                      setState(() => (panel['cuts'] as RecordRow).remove(key));
                  },
            child: const Text('Use panel width for saved cuts'),
          ),
        const Divider(height: 1),
      ],
    );
  }

  Widget adjustment(
    RecordRow values,
    String key,
    String label, {
    bool live = false,
    String? quantityLabel,
  }) {
    if (values[key] == 'omit') return const SizedBox.shrink();
    final initial = input(values, key).isEmpty
        ? RegExp(r'-\d+$').hasMatch(key)
              ? '1'
              : '${panels.length - 1}'
        : input(values, key);
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  final saved = await entryDialog<String>(
                    context,
                    'Edit $label',
                    [FieldSpec('Quantity', initial: initial, numeric: true)],
                    (entries) async {
                      wholeCount(entries.single.trim(), label);
                      return entries.single.trim();
                    },
                    action: 'Apply',
                  );
                  if (saved != null && mounted)
                    setState(() => values[key] = saved);
                },
          child: Text(initial),
        ),
        IconButton(
          tooltip: 'Remove $label',
          icon: const Icon(Icons.close, size: 18),
          onPressed: busy
              ? null
              : () => removeTakeoffMaterial(values, key, label),
        ),
      ],
    );
  }

  Future<void> addExtra({int panel = 0}) async {
    if (!catalog.any(availableExtra)) {
      notify(context, 'No additional materials are available.');
      return;
    }
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .80,
          child: _ExtraPicker(catalog, sample: widget.sample),
        ),
      ),
    );
    if (chosen != null && mounted) {
      final extra = <String, Object?>{
        'code': chosen,
        'qty': '1',
        'panel': panel,
      };
      setState(() => extras.add(extra));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = GlobalObjectKey(extra).currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            alignment: .15,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    }
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
    } catch (failure) {
      if (mounted) {
        if (failure is RuleError &&
            failure.message == 'Discount cannot exceed the calculated total.') {
          showFieldError(form, 'discount', failure.message, _EditorStep.costs);
        } else {
          setState(() => error = failureMessage(failure));
          if (scroll.hasClients) scroll.jumpTo(0);
        }
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool validDoor() {
    var combinedWidth = 0;
    var tallest = 0;
    for (final (index, row) in panels.indexed) {
      final dimensions = <int>[];
      for (final key in ['height', 'width']) {
        try {
          dimensions.add(scaled(input(row, key), 3, 100, 100000, key));
        } on RuleError catch (failure) {
          showFieldError(row, key, failure.message, _EditorStep.door);
          return false;
        }
      }
      combinedWidth += dimensions[1];
      if (dimensions[0] > tallest) tallest = dimensions[0];
      if (combinedWidth > 100000) {
        showFieldError(
          row,
          'width',
          'Combined panel width cannot exceed 100 metres.',
          _EditorStep.door,
        );
        return false;
      }
      final adjustments = row['adjust'] as RecordRow;
      for (final code in ['BARREL-PIPE-S20', 'BARS-SQUARE-05']) {
        if (adjustments[code] == 'omit') continue;
        final cuts = row['cuts'] as RecordRow;
        final counts = row['cutCounts'] as RecordRow;
        for (final values in [cuts, counts]) {
          final raw = input(values, code).trim();
          if (raw.isEmpty) continue;
          try {
            if (identical(values, cuts)) {
              throw const RuleError(standardCutWidthError);
            } else {
              wholeCount(raw, '${partNames[code]} cuts');
            }
          } on RuleError catch (failure) {
            showFieldError(values, code, failure.message, _EditorStep.door);
            return false;
          }
        }
      }
      if (lookupSpring(dimensions[0], dimensions[1]) == null &&
          !springs.containsKey(input(row, 'spring')) &&
          (adjustments['SPRING'] != 'omit' ||
              adjustments['ROLLER'] != 'omit')) {
        showFieldError(
          row,
          'spring',
          'Choose a spring and quantity for panel ${index + 1}.',
          _EditorStep.door,
        );
        return false;
      }
      final slats = input(row, 'slats').trim();
      if (slats.isNotEmpty) {
        final count = int.tryParse(slats);
        if (count == null || count < 1 || count > 200000) {
          showFieldError(
            row,
            'slats',
            'Enter a whole slat count from 1 to 200,000.',
            _EditorStep.door,
          );
          return false;
        }
      }
    }
    for (final (key, value) in [
      ('openingWidth', combinedWidth),
      ('openingHeight', tallest),
    ]) {
      if (panels.length == 1 && input(form, key).trim().isEmpty) continue;
      try {
        validateOpening(form, key, value);
      } on RuleError catch (failure) {
        showFieldError(form, key, failure.message, _EditorStep.door);
        return false;
      }
    }
    return true;
  }

  void openCosts() {
    if (validDoor()) changeStep(_EditorStep.costs);
  }

  Future<void> review() async {
    if (!validDoor()) return;
    for (final key in ['labor', 'expenses', 'markup', 'discount']) {
      try {
        if (key == 'markup') {
          scaled(input(form, key), 2, 0, 10000, 'markup percentage');
        } else {
          cents(input(form, key), key);
        }
      } on RuleError catch (failure) {
        showFieldError(form, key, failure.message, _EditorStep.costs);
        return;
      }
    }
    for (final extra in extras) {
      final panel = extra['panel'] as int? ?? 0;
      if (panel < 0 || panel > panels.length) {
        showFieldError(
          extra,
          'panel',
          'Choose an existing panel.',
          _EditorStep.door,
        );
        return;
      }
      final material = catalog
          .where((row) => row['code'] == extra['code'])
          .firstOrNull;
      final stock = material == null ? null : stockLength(material);
      final cut = input(extra, 'cutLength').trim();
      try {
        if (stock != null) validateStockMaterial(material!, stock);
        if (stock == null) {
          scaled(input(extra, 'qty'), 3, 1, 10000000, 'extra quantity');
        } else {
          wholeCount(input(extra, 'qty').trim(), 'stock pieces or cuts');
        }
      } on RuleError catch (failure) {
        showFieldError(extra, 'qty', failure.message, _EditorStep.door);
        return;
      }
      if (cut.isNotEmpty) {
        try {
          extraCutLength(extra, stock);
        } on RuleError catch (failure) {
          showFieldError(
            extra,
            failure.message == stockCutPanelError ? 'panel' : 'cutLength',
            failure.message,
            _EditorStep.door,
          );
          return;
        }
      }
    }
    await run(() async {
      final reviewedInputs = copy(form);
      final (cost, materials) = await widget.store.previewQuotation(
        reviewedInputs,
      );
      if (mounted) {
        setState(() {
          form = reviewedInputs;
          preview = cost;
          catalog = materials;
        });
        changeStep(_EditorStep.review);
      }
    });
  }

  Future<void> saveDraft() => run(() async {
    await widget.store.saveDraft(form, loaded: widget.draft);
    if (mounted) Navigator.pop(context, 0);
  });

  Future<void> saveQuote() async {
    final edit = widget.quote;
    final quote = preview!;
    final id = await entryDialog<int>(
      context,
      edit == null ? 'Save quotation' : 'Save revision',
      edit == null ? const [] : const [FieldSpec('Revision reason')],
      (values) => widget.store.saveQuotation(
        form,
        quote,
        editing: edit,
        reason: values.firstOrNull ?? '',
        fromDraft: widget.draft,
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            edit == null
                ? 'Save this quotation and its calculated estimate.'
                : 'Save the updated estimate as a new revision.',
          ),
          const SizedBox(height: 8),
          Text(
            'Quotation total  ${peso(quote['quoted'] as int)}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
      action: 'Save',
    );
    if (id != null && mounted) Navigator.pop(context, id);
  }

  Future<void> compare() =>
      showDraftHistory(context, widget.store, widget.draft!['id'] as int);

  int get quotationCustomer =>
      widget.projects.firstWhere(
            (project) => project['id'] == form['project'],
          )['customer_id']
          as int;

  Future<void> chooseProject(int value) async {
    if (value == form['project']) return;
    final discard = await confirmDiscard();
    if (!mounted) return;
    setState(() {
      if (discard) {
        form = newDraft(value);
        savedInputs = jsonEncode(form);
        activePanel = 0;
      }
      generation++;
      error = null;
      invalidField = null;
    });
  }

  List<Widget> doorSetup(bool editing) => [
    if (widget.draft == null && !editing) ...[
      select<int>(
        'Customer',
        quotationCustomer,
        {
          for (final project in widget.projects)
            project['customer_id'] as int: input(project, 'customer'),
        },
        (customer) => chooseProject(
          widget.projects.firstWhere(
                (project) => project['customer_id'] == customer,
              )['id']
              as int,
        ),
      ),
      const SizedBox(height: 8),
    ],
    if (widget.draft == null && !editing)
      select<int>('Project', form['project'] as int, {
        for (final row in widget.projects)
          if (row['customer_id'] == quotationCustomer)
            row['id'] as int: input(row, 'name'),
      }, chooseProject),
    const SizedBox(height: 8),
    if (!editing)
      field(form, 'name', 'Record title (optional)', numeric: false),
    panelFieldPair(
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: select<int>('Number of panels', panels.length, {
          for (var i = 1; i <= 5; i++) i: i == 1 ? '1 panel' : '$i panels',
        }, changePanelCount),
      ),
      menu(form, 'plate', 'Side plates', const {13: '13 in', 14: '14 in'}),
    ),
    const SizedBox(height: 10),
    if (widget.sample &&
        panels.length == 1 &&
        widget.projects.any(
          (row) =>
              row['id'] == form['project'] && row['name'] == harborCrumbProject,
        ))
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Use the Harbor Crumb benchmark'),
        subtitle: const Text(
          'Use full-width curtain slats for the original sample test.',
        ),
        value: form['harborBenchmark'] == true,
        onChanged: (value) => setState(() => form['harborBenchmark'] = value),
      ),
    openingFields(),
    if (panels.length > 1) ...[panelTabs(), const SizedBox(height: 8)],
    panel(panels[activePanel], activePanel),
  ];

  (int, int)? panelDimensions(RecordRow row) {
    try {
      return (
        scaled(input(row, 'width'), 3, 100, 100000, 'width'),
        scaled(input(row, 'height'), 3, 100, 100000, 'height'),
      );
    } on RuleError {
      return null;
    }
  }

  Widget openingFields() {
    final sizes = panels.map(panelDimensions).toList();
    final complete = sizes.every((size) => size != null);
    var total = 0;
    var tallest = 0;
    if (complete) {
      for (final size in sizes.nonNulls) {
        total += size.$1;
        if (size.$2 > tallest) tallest = size.$2;
      }
    }
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Measured opening',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            complete
                ? 'Panel totals · ${quantity(total)} m wide × ${quantity(tallest)} m high'
                : 'Panel totals appear after you enter every panel size.',
          ),
          const SizedBox(height: 8),
          panelFieldPair(
            field(
              form,
              'openingWidth',
              'Opening width (m)',
              changed: () => openingDimensionChanged('width'),
            ),
            field(
              form,
              'openingHeight',
              'Opening height (m)',
              changed: () => openingDimensionChanged('height'),
            ),
          ),
          Text(
            'Opening measurements stay fixed. Remaining panels adjust to fit; slat clearances are applied during costing.',
            style: TextStyle(
              fontSize: 12,
              color: SteelPalette.of(context).secondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget panelTabs() => LayoutBuilder(
    builder: (context, constraints) {
      final palette = SteelPalette.of(context);
      final minWidth = MediaQuery.textScalerOf(context).scale(96);
      final width = (constraints.maxWidth / panels.length)
          .clamp(minWidth, double.infinity)
          .toDouble();
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.border, width: 2)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var index = 0; index < panels.length; index++)
                SizedBox(
                  width: width,
                  child: Semantics(
                    selected: activePanel == index,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: activePanel == index
                                ? palette.focus
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: TextButton(
                        key: ValueKey('panel-tab-$index'),
                        style: TextButton.styleFrom(
                          foregroundColor: activePanel == index
                              ? palette.focus
                              : palette.secondary,
                          shape: const RoundedRectangleBorder(),
                        ),
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          setState(() => activePanel = index);
                        },
                        child: Text('Panel ${index + 1}'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget sharedMaterials() {
    final shared = form['shared'] as RecordRow;
    const parts = [
      ('CENTER-GUIDE', 'Center guide'),
      ('CENTER-PLATE', 'Center plate'),
      ('FOOTBOLT', 'Footbolt'),
    ];
    return card(
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('Shared center materials'),
        subtitle: Text('${panels.length - 1} connections'),
        children: [
          for (final (code, name) in parts)
            adjustment(
              shared,
              code,
              name,
              quantityLabel: '$name total (optional)',
            ),
          if (shared.keys.any(
            (key) => int.tryParse(key.split('-').last) != null,
          ))
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Saved connection adjustments'),
              subtitle: const Text(
                'A shared total takes precedence for that material.',
              ),
              children: [
                for (var i = 1; i < panels.length; i++) ...[
                  Text('Panels $i–${i + 1}'),
                  for (final (code, name) in parts)
                    adjustment(shared, '$code-$i', name),
                ],
              ],
            ),
        ],
      ),
    );
  }

  List<Widget> costInputs() {
    final cost = liveMaterialCost(materialsOnly: false);
    return [
      heading(context, 'Costs and markup'),
      card(
        Column(
          children: [
            field(form, 'labor', 'Labor (₱)', changed: () => setState(() {})),
            field(
              form,
              'expenses',
              'Transportation / other expenses (₱)',
              changed: () => setState(() {}),
            ),
            field(
              form,
              'markup',
              'Material markup (%)',
              changed: () => setState(() {}),
            ),
            field(
              form,
              'discount',
              'Quotation discount (₱)',
              changed: () => setState(() {}),
            ),
          ],
        ),
      ),
      if (cost != null)
        card(
          CostSummary(
            cost,
            sample: widget.sample,
            compact: true,
            showBreakdown: false,
          ),
        ),
    ];
  }

  Future<void> editExtraMaterial(RecordRow extra) async {
    if (busy) return;
    final material = catalog
        .where((row) => row['code'] == extra['code'])
        .firstOrNull;
    final stock = material == null ? null : stockLength(material);
    var assigned = extra['panel'] as int? ?? 0;
    final hasCutField = stock != null || input(extra, 'cutLength').isNotEmpty;
    final saved = await entryDialog<RecordRow>(
      context,
      'Edit added material',
      [
        FieldSpec(
          'Quantity / cut pieces',
          initial: input(extra, 'qty'),
          numeric: true,
        ),
        if (hasCutField)
          FieldSpec(
            'Cut length (m, blank for whole pieces)',
            initial: input(extra, 'cutLength'),
            numeric: true,
          ),
      ],
      (values) async {
        final candidate = copy(extra)
          ..addAll({'qty': values[0].trim(), 'panel': assigned});
        final qty = scaled(values[0], 3, 1, 10000000, 'extra quantity');
        if (stock != null && qty % 1000 != 0)
          throw const RuleError('Enter a whole number of stock or cut pieces.');
        if (assigned < 0 || assigned > panels.length)
          throw const RuleError('Choose an existing panel.');
        if (hasCutField) candidate['cutLength'] = values[1].trim();
        if (input(candidate, 'cutLength').isNotEmpty)
          extraCutLength(candidate, stock);
        return candidate;
      },
      header: StatefulBuilder(
        builder: (_, change) => select<int>('Apply to', assigned, {
          0: 'Shared across the quotation',
          for (var i = 1; i <= panels.length; i++) i: 'Panel $i',
          if (assigned < 0 || assigned > panels.length)
            assigned: 'Unavailable panel $assigned',
        }, (value) => change(() => assigned = value)),
      ),
      action: 'Apply',
    );
    if (saved != null && mounted && extras.any((row) => identical(row, extra)))
      setState(() {
        extra
          ..clear()
          ..addAll(saved);
        error = null;
      });
  }

  Widget extraInputs(RecordRow extra, int index, {RecordRow? cost}) {
    final material = catalog
        .where((row) => row['code'] == extra['code'])
        .firstOrNull;
    final assigned = extra['panel'] as int? ?? 0;
    final line = cost == null
        ? null
        : rows(cost['lines'])
              .where(
                (line) =>
                    line['extra'] == true &&
                    line['code'] == extra['code'] &&
                    line['panel'] == assigned,
              )
              .firstOrNull;
    final name = input(material ?? extra, material == null ? 'code' : 'name');
    return KeyedSubtree(
      key: GlobalObjectKey(extra),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Added material · ${assigned == 0 ? 'Shared' : 'Panel $assigned'}${input(extra, 'cutLength').isEmpty ? '' : ' · ${extra['cutLength']} m cuts'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: TextButton(
                    key: ValueKey('edit-extra-$index'),
                    onPressed: busy ? null : () => editExtraMaterial(extra),
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerRight,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(24, appControlHeight),
                    ),
                    child: Text(
                      input(extra, 'qty'),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    assigned == 0 || input(extra, 'cutLength').isNotEmpty
                        ? 'Shared'
                        : line == null
                        ? '—'
                        : peso(line['total'] as int),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove added material',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: busy
                      ? null
                      : () async {
                          final confirmed = await showAppMessage(
                            context,
                            title: 'Remove material?',
                            message: 'Remove $name from this draft?',
                            tone: AppModalTone.destructive,
                            action: 'Remove',
                            cancel: 'Cancel',
                          );
                          if (confirmed == true && mounted)
                            setState(() => extras.remove(extra));
                        },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ),
    );
  }

  Widget workflowStepper() {
    final palette = SteelPalette.of(context);
    const labels = ['Door setup', 'Costs', 'Review'];
    Widget node(int index) {
      final completed = index < step.index;
      final active = index == step.index;
      return Semantics(
        label:
            '${labels[index]}, ${completed
                ? 'completed'
                : active
                ? 'current step'
                : 'upcoming'}',
        selected: active,
        child: Container(
          width: 34,
          height: 34,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? palette.selected : Colors.transparent,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: completed || active ? SteelPalette.action : palette.total,
            ),
            child: Center(
              child: completed
                  ? const Icon(Icons.check, size: 17, color: Colors.white)
                  : Text(
                      '${index + 1}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: active ? Colors.white : palette.secondary,
                      ),
                    ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.inset,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (var index = 0; index < labels.length; index++) ...[
                if (index > 0)
                  Expanded(
                    child: Container(
                      height: 2,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      color: step.index >= index
                          ? SteelPalette.action
                          : palette.border,
                    ),
                  ),
                node(index),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < labels.length; index++)
                Expanded(
                  child: Text(
                    labels[index],
                    textAlign: index == 0
                        ? TextAlign.start
                        : index == 1
                        ? TextAlign.center
                        : TextAlign.end,
                    style: TextStyle(
                      fontSize: 12,
                      color: index <= step.index
                          ? palette.amberInk
                          : palette.secondary,
                      fontWeight: index == step.index
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget stepActions(bool editing) => Wrap(
    spacing: 8,
    runSpacing: 8,
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (step != _EditorStep.door)
        OutlinedButton(
          onPressed: busy
              ? null
              : () => changeStep(
                  step == _EditorStep.costs
                      ? _EditorStep.door
                      : _EditorStep.costs,
                ),
          child: const Text('Back'),
        ),
      if (!editing && step != _EditorStep.review)
        OutlinedButton(
          onPressed: busy ? null : saveDraft,
          child: const Text('Save draft'),
        ),
      FilledButton(
        onPressed: busy
            ? null
            : switch (step) {
                _EditorStep.door => openCosts,
                _EditorStep.costs => review,
                _EditorStep.review => saveQuote,
              },
        child: Text(
          busy
              ? 'Working…'
              : switch (step) {
                  _EditorStep.door => 'Continue to Costs',
                  _EditorStep.costs => 'Review quotation',
                  _EditorStep.review =>
                    editing ? 'Save revision' : 'Save quotation',
                },
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final editing = widget.quote != null;
    final project = widget.projects.firstWhere(
      (row) => row['id'] == form['project'],
    );
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final palette = SteelPalette.of(context);
    return PopScope<int>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveEditor();
      },
      child: Scaffold(
        appBar: steelAppBar(
          context,
          editing
              ? 'Revise quotation'
              : widget.draft != null
              ? 'Edit draft'
              : 'New Quotation',
          actions: [
            if (widget.draft != null)
              IconButton(
                onPressed: busy ? null : compare,
                tooltip: 'Draft version history',
                icon: const Icon(Icons.history_outlined),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          bottom: keyboardOpen,
          child: SingleChildScrollView(
            controller: scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            child: Column(
              key: ValueKey((generation, step)),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                workflowStepper(),
                if (error case final message?) ...[
                  const SizedBox(height: 8),
                  card(
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: TextStyle(color: palette.error),
                      ),
                    ),
                  ),
                ],
                heading(context, input(project, 'name')),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    "${input(project, 'customer')} · ${widget.sample ? 'Sample workspace' : 'Work records'}",
                    style: TextStyle(color: palette.secondary),
                  ),
                ),
                ...switch (step) {
                  _EditorStep.door => doorSetup(editing),
                  _EditorStep.costs => costInputs(),
                  _EditorStep.review => [
                    const SizedBox(height: 8),
                    card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final measurement
                              in preview!['measurements'] as List)
                            Text(measurement as String),
                          if (preview!['fullWidthCurtain'] == true)
                            const Text(
                              'Harbor Crumb sample uses the full curtain width.',
                            ),
                        ],
                      ),
                    ),
                    card(CostSummary(preview!, sample: widget.sample)),
                  ],
                },
                if (keyboardOpen) stepActions(editing),
              ],
            ),
          ),
        ),
        bottomNavigationBar: keyboardOpen
            ? null
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.panel,
                  border: Border(top: BorderSide(color: palette.border)),
                  boxShadow: [
                    BoxShadow(
                      color: palette.shadow,
                      blurRadius: 14,
                      offset: const Offset(0, -3),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: stepActions(editing),
                ),
              ),
      ),
    );
  }
}

Future<void> showDraftHistory(
  BuildContext context,
  SteelStore store,
  int draftId,
) async {
  try {
    final entries = await store.draftHistory(draftId);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AppModal(
        title: 'Draft version history',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < entries.length; i++)
              ListTile(
                title: Text('Version ${entries[i]['number']}'),
                subtitle: Text(input(entries[i], 'created')),
                onTap: () {
                  final version = decode(entries[i]['inputs']);
                  final current = decode(entries.first['inputs']);
                  showDialog<void>(
                    context: context,
                    builder: (context) => AppModal(
                      title: 'Current vs. version ${entries[i]['number']}',
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Current saved draft'),
                          ..._describeDraft(current),
                          const Divider(),
                          const Text('Selected version'),
                          ..._describeDraft(version),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } catch (failure) {
    if (context.mounted)
      notify(context, failureMessage(failure), tone: AppModalTone.error);
  }
}

Iterable<Widget> _describeDraft(RecordRow draft) sync* {
  for (final (index, panel) in rows(draft['panels']).indexed) {
    yield Text(
      'Panel ${index + 1} · ${panel['width']} m wide × ${panel['height']} m high · ${panel['thickness']} mm ${panel['color']}',
    );
    yield Text(
      'Slat count: ${input(panel, 'slats').isEmpty ? 'automatic' : panel['slats']} · Spring: ${input(panel, 'spring').isEmpty ? 'automatic' : panel['spring']}',
    );
    for (final item in (panel['adjust'] as RecordRow).entries) {
      yield Text('${partNames[item.key]}: ${item.value}');
    }
    for (final item in ((panel['cuts'] as RecordRow?) ?? {}).entries) {
      if (item.value != '') {
        yield Text('${partNames[item.key]} cut · ${item.value} m');
      }
    }
  }
  yield Text(
    'Side plates: ${draft['plate']} in · Labor: ${draft['labor']} · Expenses: ${draft['expenses']} · Markup: ${draft['markup']}% · Discount: ${draft['discount']}',
  );
  for (final item in rows(draft['extras'])) {
    final panel = item['panel'] as int? ?? 0;
    final cut = input(item, 'cutLength');
    yield Text(
      "${panel == 0 ? 'Shared' : 'Panel $panel'} · ${item['code']} × ${item['qty']}"
      "${cut.isEmpty ? '' : ' · $cut m cuts'}",
    );
  }
  for (final item in (draft['shared'] as RecordRow).entries) {
    yield Text('${item.key}: ${item.value}');
  }
}

bool availableExtra(RecordRow row) {
  final stock = stockLength(row);
  return row['code'] != 'LOCK' && (stock == null || supportsStock(row, stock));
}

class _ExtraPicker extends StatefulWidget {
  const _ExtraPicker(this.catalog, {required this.sample});
  final bool sample;
  final List<RecordRow> catalog;
  @override
  State<_ExtraPicker> createState() => _ExtraPickerState();
}

class _ExtraPickerState extends State<_ExtraPicker> {
  String search = '';
  Iterable<RecordRow> get matching => widget.catalog.where((row) {
    return availableExtra(row) &&
        '${row['name']} ${row['code']}'.toLowerCase().contains(search);
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          CollapsibleSearch(
            label: 'Search materials',
            onChanged: (value) =>
                setState(() => search = value.toLowerCase().trim()),
          ),
          Expanded(
            child: ListView(
              children: [
                if (matching.isEmpty)
                  const ListTile(title: Text('No matching materials.')),
                for (final row in matching)
                  ListTile(
                    title: Text(input(row, 'name')),
                    subtitle: Text(
                      row['price'] == null
                          ? 'Price required · per ${row['unit']}'
                          : '${peso(row['price'] as int)} / ${row['unit']}',
                    ),
                    onTap: () => Navigator.pop(context, row['code']),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
