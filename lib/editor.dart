import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'store.dart';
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
  });
  final SteelStore store;
  final List<RecordRow> projects, catalog;
  final RecordRow? draft, quote;
  final int? project;

  @override
  State<QuoteEditor> createState() => _QuoteEditorState();
}

class _QuoteEditorState extends State<QuoteEditor> {
  late RecordRow form;
  late List<RecordRow> catalog = widget.catalog;
  RecordRow? preview;
  String? error;
  bool busy = false;
  int generation = 0;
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
    if (quote != null) {
      final retained =
          (decode(quote['cost'])['total'] as int) - (quote['current'] as int);
      form['discount'] = (retained / 100).toStringAsFixed(2);
    }
  }

  Widget field(
    RecordRow row,
    String key,
    String label, {
    bool numeric = true,
    VoidCallback? changed,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: input(row, key),
      decoration: InputDecoration(labelText: label),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      onChanged: (value) {
        row[key] = value;
        changed?.call();
      },
    ),
  );

  Widget menu<T extends Object>(
    RecordRow row,
    String key,
    String label,
    Map<T, String> values,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: select<T>(
      label,
      row[key] as T,
      values,
      (value) => setState(() => row[key] = value),
    ),
  );

  Widget panel(RecordRow row, int index) {
    (String, int)? automatic;
    try {
      automatic = lookupSpring(
        scaled(input(row, 'height'), 3, 100, 100000, 'height'),
        scaled(input(row, 'width'), 3, 100, 100000, 'width'),
      );
    } on RuleError {
      /* Dimensions are validated when the estimate is reviewed. */
    }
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
          Row(
            children: [
              Expanded(
                child: field(
                  row,
                  'height',
                  'Height (m)',
                  changed: () => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: field(
                  row,
                  'width',
                  'Width (m)',
                  changed: () => setState(() {}),
                ),
              ),
            ],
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
          if (automatic != null)
            Text(
              'Automatic spring ${automatic.$1} × ${automatic.$2} · ${springs[automatic.$1]}',
            )
          else ...[
            if (input(row, 'height').isNotEmpty &&
                input(row, 'width').isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'For dimensions outside the matrix, choose a spring manually.',
                ),
              ),
            menu(row, 'spring', 'Manual spring specification', {
              '': 'Select a spring',
              for (final entry in springs.entries)
                entry.key: '${entry.key} · ${entry.value}',
            }),
            if (input(row, 'spring').isNotEmpty)
              menu(row, 'springCount', 'Manual spring quantity', const {
                1: '1 spring',
                2: '2 springs',
              }),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Adjust standard materials'),
            children: [
              for (final entry in partNames.entries)
                if (outside || !['GUIDE', 'SIDE-PLATE'].contains(entry.key))
                  adjustment(
                    row['adjust'] as RecordRow,
                    entry.key,
                    entry.value,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  Widget adjustment(RecordRow values, String key, String label) {
    final omit = values[key] == 'omit';
    return Row(
      children: [
        Expanded(
          child: omit
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text('$label omitted'),
                )
              : field(values, key, '$label quantity (auto if blank)'),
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
    final available = catalog
        .where((row) => !extras.any((extra) => extra['code'] == row['code']))
        .toList();
    if (available.isEmpty) {
      notify(context, 'No additional materials are available.');
      return;
    }
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .80,
        child: _ExtraPicker(available),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => extras.add({'code': chosen, 'qty': '1'}));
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
      if (mounted) setState(() => error = failureMessage(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review() => run(() async {
    final reviewedInputs = copy(form);
    final materials = await widget.store.materials();
    final cost = const Costing().calculate(reviewedInputs, materials);
    if (mounted) {
      setState(() {
        form = reviewedInputs;
        preview = cost;
        catalog = materials;
      });
    }
  });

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

  Future<void> compare() async {
    try {
      final entries = await widget.store.draftHistory(
        widget.draft!['id'] as int,
      );
      if (!mounted) return;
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
                            ...describe(current),
                            const Divider(),
                            const Text('Selected version'),
                            ...describe(version),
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
      if (mounted) notify(context, failureMessage(failure));
    }
  }

  Iterable<Widget> describe(RecordRow draft) sync* {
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
    }
    yield Text(
      'Side plates: ${draft['plate']} in · Labor: ${draft['labor']} · Expenses: ${draft['expenses']} · Markup: ${draft['markup']}% · Discount: ${draft['discount']}',
    );
    for (final item in rows(draft['extras'])) {
      yield Text('Extra ${item['code']} × ${item['qty']}');
    }
    for (final item in (draft['shared'] as RecordRow).entries) {
      yield Text('${item.key}: ${item.value}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cost = preview;
    final editing = widget.quote != null;
    final title = cost != null
        ? 'Review quotation'
        : editing
        ? 'Revise quotation'
        : widget.draft != null
        ? 'Edit draft'
        : 'New Quotation';
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget.draft != null)
            IconButton(
              onPressed: compare,
              tooltip: 'Draft version history',
              icon: const Icon(Icons.history),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          key: ValueKey((generation, cost != null)),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
          children: [
            if (error != null)
              card(
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (cost != null) ...[
              if (rows(cost['lines']).any((row) => row['temporary'] == true))
                card(
                  const Text('This estimate includes fictional sample prices.'),
                ),
              card(CostSummary(cost)),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() {
                      preview = null;
                      error = null;
                    }),
                    child: const Text('Back to costing'),
                  ),
                  FilledButton(
                    onPressed: saveQuote,
                    child: Text(editing ? 'Save revision' : 'Save quotation'),
                  ),
                ],
              ),
            ] else ...[
              card(
                const Text(
                  'Provisional costing rules · Manual roll-up doors only',
                ),
              ),
              if (widget.draft == null && !editing)
                select<int>(
                  'Project',
                  form['project'] as int,
                  {
                    for (final row in widget.projects)
                      row['id'] as int: '${row['name']} · ${row['customer']}',
                  },
                  (value) => setState(() {
                    form = newDraft(value);
                    generation++;
                    error = null;
                  }),
                )
              else
                card(
                  Text(
                    'Project · ${widget.projects.firstWhere((row) => row['id'] == form['project'])['name']}',
                  ),
                ),
              heading(context, 'Door configuration'),
              if (!editing)
                field(form, 'name', 'Record title (optional)', numeric: false),
              select<int>(
                'Number of panels',
                panels.length,
                const {1: '1 panel', 2: '2 panels', 3: '3 panels'},
                (value) => setState(() {
                  form['panels'] = [
                    ...panels.take(value),
                    for (var i = panels.length; i < value; i++) newPanel(),
                  ];
                  (form['shared'] as RecordRow).removeWhere(
                    (key, _) => int.parse(key.split('-').last) >= value,
                  );
                }),
              ),
              const SizedBox(height: 10),
              menu(form, 'plate', 'Side plates', const {
                13: '13 in · 8 cover slats',
                14: '14 in · 9 cover slats',
              }),
              for (final (i, row) in panels.indexed) panel(row, i),
              if (panels.length > 1)
                card(
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Shared center materials'),
                    children: [
                      for (var i = 1; i < panels.length; i++) ...[
                        Text('Panels $i–${i + 1}'),
                        for (final item in [
                          ('CENTER-GUIDE', 'Center guide'),
                          ('CENTER-PLATE', 'Center plate'),
                          ('FOOTBOLT', 'Footbolt'),
                        ])
                          adjustment(
                            form['shared'] as RecordRow,
                            '${item.$1}-$i',
                            item.$2,
                          ),
                      ],
                    ],
                  ),
                ),
              heading(context, 'Requested extras'),
              for (final (index, extra) in extras.indexed)
                Row(
                  key: ValueKey(extra['code']),
                  children: [
                    Expanded(
                      child: field(
                        extra,
                        'qty',
                        '${catalog.firstWhere((item) => item['code'] == extra['code'])['name']} quantity',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove extra',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => extras.removeAt(index)),
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: addExtra,
                  icon: const Icon(Icons.add),
                  label: const Text('Add extra material'),
                ),
              ),
              heading(context, 'Costs and markup'),
              field(form, 'labor', 'Labor (₱)'),
              field(form, 'expenses', 'Transportation / other expenses (₱)'),
              field(form, 'markup', 'Material markup (%)'),
              field(form, 'discount', 'Quotation discount (₱)'),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (!editing)
                    OutlinedButton(
                      onPressed: busy ? null : saveDraft,
                      child: const Text('Save draft'),
                    ),
                  FilledButton(
                    onPressed: busy ? null : review,
                    child: Text(busy ? 'Working…' : 'Review / Save'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExtraPicker extends StatefulWidget {
  const _ExtraPicker(this.catalog);
  final List<RecordRow> catalog;
  @override
  State<_ExtraPicker> createState() => _ExtraPickerState();
}

class _ExtraPickerState extends State<_ExtraPicker> {
  String search = '';
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search materials',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => search = value.toLowerCase().trim()),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final row in widget.catalog)
                  if ('${row['name']} ${row['code']}'.toLowerCase().contains(
                    search,
                  ))
                    ListTile(
                      title: Text(input(row, 'name')),
                      subtitle: Text(
                        row['price'] == null
                            ? 'Price required'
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
