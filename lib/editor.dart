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
            identical(panel['cuts'], row) ||
            identical(panel['cutCounts'], row),
      );
      if (panel >= 0) activePanel = panel;
      invalidField = (row, key);
      fieldError = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = firstInvalidField.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, alignment: .15);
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
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard unsaved changes?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard changes'),
              ),
            ],
          ),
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

  Set<String> get unverified =>
      preview == null ? {} : widget.store.unverifiedWorkPrices(preview!);

  Widget field(
    RecordRow row,
    String key,
    String label, {
    bool numeric = true,
    VoidCallback? changed,
  }) => Padding(
    key: ValueKey((row, key)),
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (errorFor(row, key) != null)
          SizedBox(key: firstInvalidField, height: 1),
        TextFormField(
          focusNode: invalidField == (row, key) ? invalidFocus : null,
          initialValue: input(row, key),
          decoration: InputDecoration(
            labelText: label,
            errorText: errorFor(row, key),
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
    Map<T, String> values,
  ) => Padding(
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
    return card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Panel ${index + 1}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final fields = [
                field(
                  row,
                  'height',
                  'Height (m)',
                  changed: () => setState(() {}),
                ),
                field(
                  row,
                  'width',
                  'Width (m)',
                  changed: () => setState(() {}),
                ),
              ];
              if (constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(224)) {
                return Column(children: fields);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: fields[0]),
                  const SizedBox(width: 8),
                  Expanded(child: fields[1]),
                ],
              );
            },
          ),
          menu(row, 'thickness', 'Slat thickness', const {
            '0.4': '0.4 mm',
            '0.5': '0.5 mm',
          }),
          menu(row, 'color', 'Slat color', const {
            'Silver': 'Silver',
            'Blue': 'Blue',
            'Beige': 'Beige',
          }),
          field(row, 'slats', 'Slat count override (optional)'),
          if (automatic != null && input(row, 'spring').isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RecordLabel(
                'Automatic spring ${automatic.$1} × ${automatic.$2} · ${springs[automatic.$1]}',
              ),
            )
          else if (selectedSpring == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: input(row, 'height').isEmpty || input(row, 'width').isEmpty
                  ? const Text(
                      'Enter dimensions to check automatic spring selection.',
                    )
                  : const RecordLabel(
                      'Select a spring manually for dimensions outside the matrix.',
                      tone: LabelTone.warning,
                    ),
            ),
          menu(row, 'spring', 'Spring selection', {
            '': 'Automatic (spring matrix)',
            for (final entry in springs.entries)
              entry.key: '${entry.key} · ${entry.value}',
          }),
          if (input(row, 'spring').isNotEmpty)
            menu(row, 'springCount', 'Manual spring quantity', const {
              1: '1 spring',
              2: '2 springs',
            }),
          heading(context, 'Panel ${index + 1} materials'),
          for (final entry in partNames.entries)
            if (outside || !['GUIDE', 'SIDE-PLATE'].contains(entry.key))
              panelMaterial(row, entry.key, entry.value, selectedSpring?.$1),
        ],
      ),
    );
  }

  Widget panelMaterial(
    RecordRow panel,
    String key,
    String label,
    String? springCode,
  ) {
    final values = panel['adjust'] as RecordRow;
    final value = input(values, key);
    final spring = springs[springCode];
    final cuts = panel['cuts'] as RecordRow;
    final counts = panel['cutCounts'] as RecordRow;
    final isStock = key == 'BARREL-PIPE-S20' || key == 'BARS-SQUARE-05';
    final specification = switch (key) {
      'CURTAIN' || 'COVER' => "${panel['thickness']} mm · ${panel['color']}",
      'SIDE-PLATE' => "${form['plate']} in",
      'SPRING' => spring,
      'BARREL-PIPE-S20' || 'BARS-SQUARE-05' =>
        '${input(counts, key).isEmpty ? (key == 'BARREL-PIPE-S20' ? '1' : '2') : counts[key]} required · panel width per cut',
      _ => null,
    };
    final status = switch (value) {
      'omit' => 'Omitted',
      '' when key == 'SPRING' && spring == null => 'Spring selection pending',
      '' => 'Included · automatic quantity',
      _ => 'Included · quantity override: $value',
    };
    final invalidCut =
        invalidField == (cuts, key) || invalidField == (counts, key);
    return ExpansionTile(
      key: ValueKey((key, invalidCut)),
      initiallyExpanded: invalidCut,
      tilePadding: EdgeInsets.zero,
      title: Text(label, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(
        specification == null || value == 'omit'
            ? status
            : '$specification\n$status',
      ),
      children: [
        if (isStock && value != 'omit' && input(cuts, key).trim().isNotEmpty)
          field(
            cuts,
            key,
            'Previous cut length (clear to use panel width)',
            changed: () => setState(() {}),
          ),
        if (isStock) ...[
          if (value != 'omit')
            field(
              counts,
              key,
              'Required cut count (optional)',
              changed: () => setState(() {}),
            ),
          if (value.isNotEmpty && value != 'omit')
            field(
              values,
              key,
              'Previous reserved stock pieces',
              changed: () => setState(() {}),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                if (value == 'omit') {
                  values.remove(key);
                } else {
                  values[key] = 'omit';
                }
              }),
              icon: Icon(
                value == 'omit'
                    ? Icons.add_circle_outline
                    : Icons.remove_circle_outline,
              ),
              label: Text(value == 'omit' ? 'Include $label' : 'Omit $label'),
            ),
          ),
        ] else
          adjustment(values, key, label, live: true),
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
    final omit = values[key] == 'omit';
    return Row(
      children: [
        Expanded(
          child: omit
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('$label omitted'),
                )
              : field(
                  values,
                  key,
                  quantityLabel ?? '$label quantity (auto if blank)',
                  changed: live ? () => setState(() {}) : null,
                ),
        ),
        IconButton(
          tooltip: omit ? 'Include $label' : 'Omit $label',
          onPressed: () => setState(() {
            if (omit) {
              values.remove(key);
            } else {
              values[key] = 'omit';
            }
          }),
          icon: Icon(
            omit ? Icons.add_circle_outline : Icons.remove_circle_outline,
          ),
        ),
      ],
    );
  }

  Future<void> addExtra() async {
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
      final extra = <String, Object?>{'code': chosen, 'qty': '1', 'panel': 0};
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
    if (panels.length > 1) {
      for (final (key, value) in [
        ('openingWidth', combinedWidth),
        ('openingHeight', tallest),
      ]) {
        try {
          validateOpening(form, key, value);
        } on RuleError catch (failure) {
          showFieldError(form, key, failure.message, _EditorStep.door);
          return false;
        }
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
          _EditorStep.costs,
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
        showFieldError(extra, 'qty', failure.message, _EditorStep.costs);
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
            _EditorStep.costs,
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
      header: Text('Quotation total  ${peso(quote['quoted'] as int)}'),
      action: 'Confirm save',
    );
    if (id != null && mounted) Navigator.pop(context, id);
  }

  Future<void> compare() =>
      showDraftHistory(context, widget.store, widget.draft!['id'] as int);

  List<Widget> doorSetup(bool editing) => [
    if (widget.draft == null && !editing)
      select<int>(
        'Project',
        form['project'] as int,
        {
          for (final row in widget.projects)
            row['id'] as int: '${row['name']} · ${row['customer']}',
        },
        (value) async {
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
        },
      ),
    const SizedBox(height: 8),
    if (!editing)
      field(form, 'name', 'Record title (optional)', numeric: false),
    select<int>(
      'Number of panels',
      panels.length,
      {for (var i = 1; i <= 5; i++) i: i == 1 ? '1 panel' : '$i panels'},
      (value) => setState(() {
        form['panels'] = [
          ...panels.take(value),
          for (var i = panels.length; i < value; i++) newPanel(),
        ];
        if (value != 1) form.remove('harborBenchmark');
        if (activePanel >= value) activePanel = value - 1;
        (form['shared'] as RecordRow).removeWhere(
          (key, _) => (int.tryParse(key.split('-').last) ?? 0) >= value,
        );
      }),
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
    menu(form, 'plate', 'Side plates', const {
      13: '13 in · 8 cover slats',
      14: '14 in · 9 cover slats',
    }),
    if (panels.length == 1)
      panel(panels.single, 0)
    else ...[
      openingFields(),
      for (final (i, row) in panels.indexed) ...[
        panelSummary(row, i),
        if (i == activePanel) panel(row, i),
      ],
    ],
    if (panels.length > 1) sharedMaterials(),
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
          field(form, 'openingWidth', 'Opening width (m)'),
          field(form, 'openingHeight', 'Opening height (m)'),
        ],
      ),
    );
  }

  Widget panelSummary(RecordRow row, int index) {
    final dimensions = panelDimensions(row);
    final active = index == activePanel;
    return RecordCard(
      selected: active,
      icon: active
          ? Icons.edit_outlined
          : dimensions == null
          ? Icons.view_column_outlined
          : Icons.check_circle_outline,
      title: 'Panel ${index + 1}${active ? ' · Editing' : ''}',
      subtitle: dimensions == null
          ? 'Measurements incomplete'
          : '${quantity(dimensions.$1)} m wide × ${quantity(dimensions.$2)} m high',
      trailing: Icon(active ? Icons.expand_less : Icons.expand_more),
      onTap: () => setState(() => activePanel = index),
    );
  }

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

  List<Widget> costInputs() => [
    heading(context, 'Requested extras'),
    for (final (index, extra) in extras.indexed) extraInputs(extra, index),
    heading(context, 'Costs and markup'),
    card(
      Column(
        children: [
          field(form, 'labor', 'Labor (₱)'),
          field(form, 'expenses', 'Transportation / other expenses (₱)'),
          field(form, 'markup', 'Material markup (%)'),
          field(form, 'discount', 'Quotation discount (₱)'),
        ],
      ),
    ),
  ];

  Widget extraInputs(RecordRow extra, int index) {
    final material = catalog
        .where((item) => item['code'] == extra['code'])
        .firstOrNull;
    final length = material == null ? null : stockLength(material);
    final assigned = extra['panel'] as int? ?? 0;
    final cut = input(extra, 'cutLength').trim();
    return KeyedSubtree(
      key: GlobalObjectKey(extra),
      child: card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    input(
                      material ?? extra,
                      material == null ? 'code' : 'name',
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove extra',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => extras.removeAt(index)),
                ),
              ],
            ),
            menu<int>(extra, 'panel', 'Apply to', {
              if (cut.isEmpty || assigned == 0)
                0: cut.isEmpty
                    ? 'Shared across the quotation'
                    : 'Choose a panel',
              for (var i = 1; i <= panels.length; i++) i: 'Panel $i',
              if (assigned < 0 || assigned > panels.length)
                assigned: 'Unavailable panel $assigned',
            }),
            field(
              extra,
              'qty',
              length == null
                  ? 'Quantity'
                  : input(extra, 'cutLength').trim().isEmpty
                  ? 'Whole pieces to purchase'
                  : 'Required cut count',
            ),
            if (length != null || cut.isNotEmpty)
              field(
                extra,
                'cutLength',
                'Cut length (m, optional)',
                changed: () => setState(() {}),
              ),
          ],
        ),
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
        TextButton(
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
        onPressed: busy || (step == _EditorStep.review && unverified.isNotEmpty)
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
    final showAddExtra = step == _EditorStep.costs && !keyboardOpen;
    final palette = SteelPalette.of(context);
    return PopScope<int>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveEditor();
      },
      child: Scaffold(
        floatingActionButton: showAddExtra
            ? FloatingActionButton.extended(
                heroTag: null,
                onPressed: busy || !catalog.any(availableExtra)
                    ? null
                    : addExtra,
                backgroundColor: busy || !catalog.any(availableExtra)
                    ? palette.disabledFill
                    : null,
                foregroundColor: busy || !catalog.any(availableExtra)
                    ? palette.disabledInk
                    : null,
                elevation: busy || !catalog.any(availableExtra) ? 0 : 6,
                icon: const Icon(Icons.add),
                label: const Text('Add extra material'),
              )
            : null,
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
            padding: EdgeInsets.fromLTRB(16, 16, 16, showAddExtra ? 88 : 16),
            child: Column(
              key: ValueKey((generation, step)),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: palette.summaryGradient,
                    border: Border.all(color: palette.steelBorder),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (index, label) in [
                          'Door setup',
                          'Costs',
                          'Review',
                        ].indexed)
                          Semantics(
                            selected: step.index == index,
                            child: RecordLabel(
                              label,
                              icon: index < step.index ? Icons.check : null,
                              tone: step.index == index
                                  ? LabelTone.warning
                                  : index < step.index
                                  ? LabelTone.steel
                                  : LabelTone.neutral,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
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
                    if (unverified.isNotEmpty)
                      card(
                        RecordLabel(
                          'Confirm prices in Materials before issuing · ${unverified.join(', ')}',
                          tone: LabelTone.warning,
                        ),
                      ),
                    if (unverified.isEmpty &&
                        rows(preview!['lines'])
                            .any((row) => row['temporary'] == true))
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: RecordLabel(
                          'Includes fictional sample prices',
                          tone: LabelTone.warning,
                        ),
                      ),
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
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Draft version history'),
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
                    builder: (context) => AlertDialog(
                      scrollable: true,
                      title: Text(
                        'Current vs. version ${entries[i]['number']}',
                      ),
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
    if (context.mounted) notify(context, failureMessage(failure));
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
                          : '${peso(row['price'] as int)} / ${row['unit']}'
                                '${row['temporary'] == 1 ? (widget.sample ? ' · Sample price' : ' · Unverified price') : ''}',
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
