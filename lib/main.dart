import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'editor.dart';
import 'quotation.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

void main() => runApp(const JossSteelApp());

class JossSteelApp extends StatefulWidget {
  const JossSteelApp({super.key, this.open = SteelStore.open});
  final Future<SteelStore> Function({bool sample}) open;

  @override
  State<JossSteelApp> createState() => _JossSteelAppState();
}

class _JossSteelAppState extends State<JossSteelApp> {
  SteelStore? primary, sample;
  bool useSample = false, loading = true;
  Object? error;
  ThemeMode theme = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (useSample) {
        sample ??= await widget.open(sample: true);
      } else {
        primary ??= await widget.open(sample: false);
        final value = await primary!.setting('theme');
        theme =
            ThemeMode.values.where((mode) => mode.name == value).firstOrNull ??
            ThemeMode.system;
      }
    } catch (failure) {
      error = failure;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> setTheme(ThemeMode value) async {
    await primary!.setSetting('theme', value.name);
    if (mounted) setState(() => theme = value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Joss Steel',
    debugShowCheckedModeBanner: false,
    theme: steelTheme(Brightness.light),
    darkTheme: steelTheme(Brightness.dark),
    themeMode: theme,
    home: loading || error != null
        ? Scaffold(
            appBar: AppBar(title: const Text('Joss Steel')),
            body: Builder(
              builder: (context) => Center(
                child: loading
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'The local database could not open.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: load,
                              child: const Text('Reload database'),
                            ),
                            if (useSample)
                              TextButton(
                                onPressed: () {
                                  useSample = false;
                                  load();
                                },
                                child: const Text('Return to work records'),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          )
        : Workspace(
            key: ValueKey(useSample),
            store: (useSample ? sample : primary)!,
            sample: useSample,
            onSwitch: () {
              useSample = !useSample;
              load();
            },
            theme: theme,
            onTheme: setTheme,
          ),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.store,
    required this.sample,
    required this.onSwitch,
    required this.theme,
    required this.onTheme,
  });
  final SteelStore store;
  final bool sample;
  final VoidCallback onSwitch;
  final ThemeMode theme;
  final Future<void> Function(ThemeMode) onTheme;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  static const pages = [
    'Dashboard',
    'Projects',
    'Quotations',
    'Materials',
    'Settings',
  ];
  List<RecordRow> projects = [],
      customers = [],
      materials = [],
      quotes = [],
      drafts = [],
      convertedDrafts = [];
  int tab = 0;
  int? projectFilter;
  String search = '';
  int searchGeneration = 0;
  late Future<void> loading;
  SteelStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    loading = reload();
  }

  Future<void> reload() async {
    final data = await Future.wait([
      store.projects(),
      store.customers(),
      store.materials(),
      store.quotations(),
      store.drafts(),
      store.drafts(converted: true),
    ]);
    if (!mounted) return;
    setState(() {
      projects = data[0];
      customers = data[1];
      materials = data[2];
      quotes = data[3];
      drafts = data[4];
      convertedDrafts = data[5];
    });
  }

  void go(int value, {int? project}) {
    FocusScope.of(context).unfocus();
    setState(() {
      tab = value;
      search = '';
      searchGeneration++;
      projectFilter = project;
    });
  }

  bool matches(RecordRow row, List<String> columns) => columns.any(
    (key) =>
        input(row, key).toLowerCase().contains(search.trim().toLowerCase()),
  );

  Future<void> edit({RecordRow? draft, RecordRow? quote, int? project}) async {
    if (projects.isEmpty) {
      go(1);
      notify(context, 'Add a customer and project to start a quotation.');
      return;
    }
    final destination = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => QuoteEditor(
          store: store,
          projects: projects,
          catalog: materials,
          draft: draft,
          sample: widget.sample,
          quote: quote,
          project: project ?? projectFilter,
        ),
      ),
    );
    if (!mounted) return;
    await reload();
    if (!mounted || destination == null) return;
    go(2);
    if (destination > 0) {
      await openQuote(quotes.firstWhere((row) => row['id'] == destination));
    }
  }

  Future<void> openQuote(RecordRow quote) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuoteDetails(
          store: store,
          id: quote['id'] as int,
          projects: projects,
          sample: widget.sample,
        ),
      ),
    );
    if (mounted) await reload();
  }

  Future<void> customer([RecordRow? row]) async {
    final previous = row ?? const <String, Object?>{};
    final saved = await entryDialog<bool>(
      context,
      row == null ? 'Add customer' : 'Edit customer',
      [
        FieldSpec('Customer name', initial: input(previous, 'name')),
        FieldSpec(
          'Phone',
          phone: true,
          initial: input(previous, 'phone'),
          validate: customerPhoneError,
        ),
        FieldSpec(
          'Email (optional)',
          email: true,
          initial: input(previous, 'email'),
        ),
      ],
      (values) async {
        final name = values[0];
        final phone = values[1];
        final email = values[2];
        if (row == null) {
          await store.addCustomer(name, email, phone);
        } else {
          await store.updateCustomer(row, name, email, phone);
        }
        return true;
      },
    );
    if (saved == true && mounted) await reload();
  }

  Future<void> removeCustomer(RecordRow row) async {
    final deleted = await entryDialog<bool>(
      context,
      'Delete customer',
      const [],
      (_) async {
        await store.deleteCustomer(row);
        return true;
      },
      header: Text(
        'Delete ${row['name']}? Customers linked to projects are protected.',
      ),
      action: 'Delete customer',
    );
    if (deleted == true && mounted) await reload();
  }

  Future<void> project([RecordRow? row]) async {
    if (customers.isEmpty) {
      notify(context, 'Add a customer first.');
      return;
    }
    final previous = row ?? const <String, Object?>{};
    var customer = row?['customer_id'] as int? ?? customers.first['id'] as int;
    final added = await entryDialog<int>(
      context,
      row == null ? 'Add project' : 'Edit project',
      [
        FieldSpec('Project name', initial: input(previous, 'name')),
        FieldSpec('Company (optional)', initial: input(previous, 'company')),
        FieldSpec('Address (optional)', initial: input(previous, 'address')),
      ],
      (values) async {
        if (row == null) {
          return store.addProject(customer, values[0], values[1], values[2]);
        }
        await store.updateProject(row, values[0], values[1], values[2]);
        return row['id'] as int;
      },
      header: row != null
          ? Text(input(row, 'customer'))
          : StatefulBuilder(
              builder: (_, change) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: select<int>('Customer', customer, {
                  for (final row in customers)
                    row['id'] as int: input(row, 'name'),
                }, (id) => change(() => customer = id)),
              ),
            ),
    );
    if (added != null && mounted) await reload();
  }

  Future<void> material([RecordRow? row]) async {
    final existing = row != null;
    final needsVerification =
        existing && !widget.sample && row['temporary'] == 1;
    final result = await entryDialog<bool>(
      context,
      needsVerification
          ? 'Confirm work price'
          : existing
          ? 'Update price'
          : 'Add material',
      existing
          ? [
              FieldSpec(
                'Unit price (₱)',
                initial: needsVerification || row['price'] == null
                    ? ''
                    : ((row['price'] as int) / 100).toStringAsFixed(2),
                numeric: true,
                validate: needsVerification
                    ? (value) => value.trim().isEmpty
                          ? 'Enter the approved unit price.'
                          : null
                    : null,
              ),
            ]
          : const [
              FieldSpec('Category code'),
              FieldSpec('Material name'),
              FieldSpec('Unit'),
              FieldSpec('Unit price (₱)', numeric: true),
              FieldSpec('Stock length in metres (optional)', numeric: true),
            ],
      (values) async {
        if (existing) {
          await store.setPrice(input(row, 'code'), values[0]);
        } else {
          await store.addMaterial(
            values[0],
            values[1],
            values[2],
            values[3],
            stockLengthMetres: values[4],
          );
        }
        return true;
      },
      header: Text(
        needsVerification
            ? 'Enter the workshop-approved unit price for ${input(row, 'name')}.'
            : existing
            ? input(row, 'name')
            : 'For 6 m stock, use pc as the unit and enter the price of one full stock piece.',
      ),
      action: needsVerification ? 'Confirm price' : 'Save',
    );
    if (result == true && mounted) await reload();
  }

  Widget? addActions() => switch (tab) {
    0 || 2 => FloatingActionButton(
      heroTag: null,
      onPressed: edit,
      tooltip: 'New Quotation',
      child: const Icon(Icons.add),
    ),
    1 => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton(
          heroTag: null,
          onPressed: customer,
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
          tooltip: 'Add customer',
          child: const Icon(Icons.person_add_alt),
        ),
        SizedBox(
          height: 28,
          child: VerticalDivider(
            width: 16,
            thickness: 1,
            color: SteelPalette.of(context).controlBorder,
          ),
        ),
        FloatingActionButton(
          heroTag: null,
          onPressed: project,
          tooltip: 'Add project',
          child: const Icon(Icons.create_new_folder_outlined),
        ),
      ],
    ),
    3 => FloatingActionButton(
      heroTag: null,
      onPressed: material,
      tooltip: 'Add material',
      child: const Icon(Icons.add),
    ),
    _ => null,
  };

  Widget searchField() => Padding(
    padding: EdgeInsets.only(bottom: tab == 2 ? 16 : 8),
    child: CollapsibleSearch(
      key: ValueKey(searchGeneration),
      label: 'Search ${tab == 0 ? 'records' : pages[tab].toLowerCase()}',
      onChanged: (value) => setState(() => search = value),
      leading: workspaceLabel(),
    ),
  );

  List<Widget> dashboard() {
    final searching = search.trim().isNotEmpty;
    final matchingQuotes = quotes.where(
      (row) => matches(row, [
        'name',
        'project_name',
        'customer',
        'status',
        'number',
      ]),
    );
    final matchingProjects = projects.where(
      (row) => matches(row, ['name', 'customer', 'company', 'address']),
    );
    return [
      dashboardSummary(),
      heading(context, searching ? 'Matching quotations' : 'Recent quotations'),
      if (matchingQuotes.isEmpty)
        card(
          Text(
            searching
                ? 'No quotations match your search.'
                : 'Saved quotations will appear here.',
          ),
        ),
      ...matchingQuotes.take(searching ? 30 : 5).map(quoteTile),
      if (searching) ...[
        heading(context, 'Matching projects'),
        if (matchingProjects.isEmpty)
          card(const Text('No projects match your search.')),
        ...matchingProjects.map(projectTile),
      ],
    ];
  }

  Widget workspaceLabel() => RecordLabel(
    widget.sample ? 'Sample workspace' : 'Work records',
    icon: widget.sample ? Icons.science_outlined : Icons.work_outline,
    tone: widget.sample ? LabelTone.warning : LabelTone.steel,
  );

  Widget dashboardSummary() {
    final palette = SteelPalette.of(context);
    final metrics = [
      ('Projects', projects.length, Icons.folder_outlined, 1),
      ('Quotations', quotes.length, Icons.description_outlined, 2),
      ('Drafts', drafts.length, Icons.edit_note_outlined, 2),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: palette.summaryGradient,
        border: Border.all(color: palette.steelBorder),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(252);
              final tiles = [
                for (final (label, count, icon, page) in metrics)
                  dashboardMetric(label, count, icon, page, compact: compact),
              ];
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: tiles,
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [for (final tile in tiles) Expanded(child: tile)],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget dashboardMetric(
    String label,
    int count,
    IconData icon,
    int page, {
    required bool compact,
  }) {
    final palette = SteelPalette.of(context);
    final warm = label == 'Drafts';
    final color = warm ? palette.amberInk : palette.totalInk;
    final title = Text(
      label,
      style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600),
    );
    final value = Text(
      '$count',
      style: TextStyle(
        color: color,
        fontSize: 24,
        height: 1.1,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final glyph = Icon(icon, size: 18, color: color);
    return Material(
      color: warm ? palette.selected : palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: warm ? palette.warmBorder : palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => go(page),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: compact
                ? Row(
                    children: [
                      glyph,
                      const SizedBox(width: 8),
                      Expanded(child: title),
                      const SizedBox(width: 8),
                      value,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      glyph,
                      const SizedBox(height: 6),
                      value,
                      const SizedBox(height: 3),
                      title,
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget quoteTile(RecordRow row) => RecordCard(
    icon: Icons.description_outlined,
    title: input(row, 'name'),
    subtitle: input(row, 'customer'),
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            RecordLabel.status(input(row, 'status')),
            RecordLabel('R${row['revision']}'),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: AmountTag(row['current'] as int),
        ),
      ],
    ),
    onTap: () => openQuote(row),
  );

  Widget projectTile(RecordRow row) => RecordCard(
    icon: Icons.folder_outlined,
    title: input(row, 'name'),
    subtitle: input(row, 'customer'),
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (projectActivity(row['id']) case final activity?)
          Text('Last activity · ${dateLabel(activity)}'),
        projectContact(row),
      ],
    ),
    trailing: PopupMenuButton<String>(
      tooltip: 'Project actions',
      onSelected: (action) {
        final id = row['id'] as int;
        if (action == 'new') {
          edit(project: id);
        } else if (action == 'edit') {
          project(row);
        } else {
          go(2, project: id);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'new', child: Text('New Quotation')),
        PopupMenuItem(value: 'edit', child: Text('Edit project')),
        PopupMenuItem(value: 'records', child: Text('Load project records')),
      ],
    ),
    onTap: () => go(2, project: row['id'] as int),
  );

  String? projectActivity(Object? projectId) {
    String? latest;
    for (final record in [...quotes, ...drafts, ...convertedDrafts]) {
      if (record['project_id'] != projectId) continue;
      final date = input(record, 'updated');
      if (date.isNotEmpty && (latest == null || date.compareTo(latest) > 0)) {
        latest = date;
      }
    }
    return latest;
  }

  Widget projectContact(RecordRow row) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final key in ['company', 'address', 'email', 'phone'])
        if (input(row, key).isNotEmpty)
          Text(
            input(row, key),
            style: TextStyle(color: SteelPalette.of(context).secondary),
          ),
    ],
  );

  List<Widget> projectPage() => [
    heading(context, 'Project records'),
    ...projects
        .where(
          (row) => matches(row, ['name', 'customer', 'company', 'address']),
        )
        .map(projectTile),
    if (projects.isEmpty) card(const Text('No projects yet.')),
    heading(context, 'Customers'),
    if (customers.isEmpty)
      card(
        const Text('No customers yet. Tap the add customer icon to add one.'),
      ),
    ...customers
        .where((row) => matches(row, ['name', 'email', 'phone']))
        .map(
          (row) => RecordCard(
            icon: Icons.person_outline,
            title: input(row, 'name'),
            subtitle: ['email', 'phone']
                .map((key) => input(row, key))
                .where((value) => value.isNotEmpty)
                .join(' · '),
            trailing: PopupMenuButton<String>(
              tooltip: 'Customer actions',
              onSelected: (action) {
                if (action == 'edit') {
                  customer(row);
                } else {
                  removeCustomer(row);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit customer')),
                PopupMenuItem(value: 'delete', child: Text('Delete customer')),
              ],
            ),
          ),
        ),
  ];

  List<Widget> records() {
    final visibleDrafts = drafts.where(
      (row) =>
          (projectFilter == null || row['project_id'] == projectFilter) &&
          matches(row, ['name', 'project_name']),
    );
    final archived = convertedDrafts
        .where(
          (row) =>
              (projectFilter == null || row['project_id'] == projectFilter) &&
              matches(row, ['name', 'project_name']),
        )
        .toList();
    final visibleQuotes = quotes.where(
      (row) =>
          (projectFilter == null || row['project_id'] == projectFilter) &&
          matches(row, [
            'name',
            'project_name',
            'customer',
            'status',
            'number',
          ]),
    );
    final selected = projects
        .where((row) => row['id'] == projectFilter)
        .firstOrNull;
    return [
      if (selected != null)
        RecordCard(
          selected: true,
          icon: Icons.folder_open_outlined,
          title: input(selected, 'name'),
          subtitle: input(selected, 'customer'),
          details: projectContact(selected),
        ),
      select<int>('Filter by project', projectFilter ?? 0, {
        0: 'All projects',
        for (final row in projects) row['id'] as int: input(row, 'name'),
      }, (value) => setState(() => projectFilter = value == 0 ? null : value)),
      heading(context, 'Drafts'),
      if (visibleDrafts.isEmpty) card(const Text('No matching drafts.')),
      ...visibleDrafts.map(
        (row) => RecordCard(
          icon: Icons.edit_note_outlined,
          title: input(row, 'name'),
          subtitle: '${row['project_name']} · Version ${row['version']}',
          trailing: const Icon(Icons.chevron_right),
          onTap: () => edit(draft: row),
        ),
      ),
      heading(context, 'Saved quotations'),
      if (visibleQuotes.isEmpty) card(const Text('No matching quotations.')),
      ...visibleQuotes.map(quoteTile),
      if (archived.isNotEmpty) ...[
        heading(context, 'Converted draft history'),
        for (final row in archived)
          RecordCard(
            icon: Icons.history,
            title: input(row, 'name'),
            subtitle: "${row['project_name']} · Read-only history",
            onTap: () => showDraftHistory(context, store, row['id'] as int),
            trailing: IconButton(
              tooltip: 'Open issued quotation',
              icon: const Icon(Icons.description_outlined),
              onPressed: () => openQuote(
                quotes.firstWhere(
                  (quote) => quote['id'] == row['converted_quote_id'],
                ),
              ),
            ),
          ),
      ],
    ];
  }

  List<Widget> catalog() {
    final grouped = <String, List<RecordRow>>{};
    for (final row in materials) {
      if (matches(row, ['name', 'code', 'category', 'unit'])) {
        (grouped[input(row, 'category')] ??= []).add(row);
      }
    }
    return [
      heading(context, 'Material catalog'),
      if (grouped.isEmpty) card(const Text('No matching materials.')),
      for (final group in grouped.entries) ...[
        heading(context, group.key),
        for (final row in group.value)
          RecordCard(
            icon: Icons.inventory_2_outlined,
            title: input(row, 'name'),
            subtitle: '${row['code']} · per ${row['unit']}',
            details: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stockLength(row) case final length?) ...[
                  Text('${quantity(length)} m per stock piece'),
                  if (!supportsStock(row, length))
                    const RecordLabel(
                      'Unsupported stock',
                      tone: LabelTone.warning,
                    ),
                ],
                if (row['price'] == null)
                  const RecordLabel('Missing price', tone: LabelTone.warning)
                else ...[
                  if (row['temporary'] == 1)
                    RecordLabel(
                      widget.sample ? 'Sample price' : 'Unverified price',
                      tone: LabelTone.warning,
                    )
                  else if (!widget.sample)
                    const RecordLabel(
                      'Confirmed price',
                      tone: LabelTone.success,
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: AmountTag(row['price'] as int),
                  ),
                ],
              ],
            ),
            onTap: () => material(row),
          ),
      ],
    ];
  }

  List<Widget> settings() => [
    heading(context, 'Appearance'),
    select<ThemeMode>(
      'Theme',
      widget.theme,
      const {
        ThemeMode.system: 'System',
        ThemeMode.light: 'Light',
        ThemeMode.dark: 'Dark',
      },
      (value) async {
        try {
          await widget.onTheme(value);
        } catch (_) {
          if (mounted) notify(context, 'The theme setting could not be saved.');
        }
      },
    ),
    heading(context, 'Operations'),
    ListTile(
      leading: const Icon(Icons.storage_outlined),
      title: const Text('Reload database'),
      onTap: () => setState(() => loading = reload()),
    ),
    heading(context, 'Sample and testing'),
    card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.sample ? 'Sample workspace' : 'Work records',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text(
            'The sample workspace uses fictional prices and keeps records separately from Work records.',
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: confirmWorkspaceSwitch,
            child: Text(
              widget.sample
                  ? 'Return to work records'
                  : 'Open sample workspace',
            ),
          ),
        ],
      ),
    ),
  ];

  Future<void> confirmWorkspaceSwitch() async {
    final label = widget.sample
        ? 'Return to work records'
        : 'Open sample workspace';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: const Text(
          'The two workspaces keep separate records and prices.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Switch workspace'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) widget.onSwitch();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: loading,
    builder: (context, snapshot) {
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      final ready =
          snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError;
      final actions = ready && !keyboardOpen ? addActions() : null;
      return Scaffold(
        appBar: steelAppBar(context, pages[tab]),
        floatingActionButton: actions,
        body: workspaceBody(snapshot, actions != null),
        bottomNavigationBar: keyboardOpen ? null : workspaceNavigation(),
      );
    },
  );

  Widget workspaceBody(AsyncSnapshot<void> snapshot, bool hasAddActions) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: FilledButton(
          onPressed: () => setState(() => loading = reload()),
          child: const Text('Retry loading workspace'),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        key: PageStorageKey(tab),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(16, 16, 16, hasAddActions ? 88 : 16),
        children: [
          if (tab != 4)
            searchField()
          else ...[
            Align(alignment: Alignment.centerLeft, child: workspaceLabel()),
            const SizedBox(height: 10),
          ],
          ...switch (tab) {
            0 => dashboard(),
            1 => projectPage(),
            2 => records(),
            3 => catalog(),
            _ => settings(),
          },
        ],
      ),
    );
  }

  Widget workspaceNavigation() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: SteelPalette.of(context).navigationGradient,
      border: Border(
        top: BorderSide(color: SteelPalette.of(context).navigationBorder),
      ),
    ),
    child: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: go,
      destinations: [
        for (final item in [
          (Icons.dashboard_outlined, 'Dashboard'),
          (Icons.folder_outlined, 'Projects'),
          (Icons.description_outlined, 'Quotes'),
          (Icons.inventory_2_outlined, 'Materials'),
          (Icons.settings_outlined, 'Settings'),
        ])
          NavigationDestination(icon: Icon(item.$1), label: item.$2),
      ],
    ),
  );
}
