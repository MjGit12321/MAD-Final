import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'editor.dart';
import 'quotation.dart';
import 'store.dart';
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

  ThemeData style(bool dark) {
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xffa85a00),
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: dark ? const Color(0xffffb454) : const Color(0xffa85a00),
          onPrimary: dark ? const Color(0xff231304) : Colors.white,
          surface: Color(dark ? 0xff1d2530 : 0xffffffff),
          onSurface: Color(dark ? 0xffe8edf4 : 0xff1c2d42),
          onSurfaceVariant: Color(dark ? 0xffc0cddd : 0xff40536b),
          outline: Color(dark ? 0xff71859d : 0xff627890),
          secondaryContainer: Color(dark ? 0xff40301e : 0xfff9ebd9),
          onSecondaryContainer: Color(dark ? 0xffffd094 : 0xff75410b),
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: Color(dark ? 0xff13191f : 0xffedf1f5),
      appBarTheme: AppBarTheme(
        backgroundColor: Color(dark ? 0xff10151c : 0xff172230),
        foregroundColor: const Color(0xfff0f4fa),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colors.surface,
        margin: const EdgeInsets.only(bottom: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outline.withValues(alpha: .30)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Joss Steel',
    debugShowCheckedModeBanner: false,
    theme: style(false),
    darkTheme: style(true),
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
      drafts = [];
  int tab = 0;
  int? projectFilter;
  String search = '';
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
    ]);
    if (!mounted) return;
    setState(() {
      projects = data[0];
      customers = data[1];
      materials = data[2];
      quotes = data[3];
      drafts = data[4];
    });
  }

  void go(int value, {int? project}) => setState(() {
    tab = value;
    search = '';
    projectFilter = project;
  });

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
        FieldSpec('Email', email: true, initial: input(previous, 'email')),
        FieldSpec('Phone', phone: true, initial: input(previous, 'phone')),
      ],
      (values) async {
        if (row == null) {
          await store.addCustomer(values[0], values[1], values[2]);
        } else {
          await store.updateCustomer(row, values[0], values[1], values[2]);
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

  Future<void> project() async {
    if (customers.isEmpty) {
      notify(context, 'Add a customer first.');
      return;
    }
    var customer = customers.first['id'] as int;
    final added = await entryDialog<int>(
      context,
      'Add project',
      const [
        FieldSpec('Project name'),
        FieldSpec('Company (optional)'),
        FieldSpec('Address (optional)'),
      ],
      (values) => store.addProject(customer, values[0], values[1], values[2]),
      header: StatefulBuilder(
        builder: (_, change) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: select<int>('Customer', customer, {
            for (final row in customers) row['id'] as int: input(row, 'name'),
          }, (id) => change(() => customer = id)),
        ),
      ),
    );
    if (added != null && mounted) await reload();
  }

  Future<void> material([RecordRow? row]) async {
    final existing = row != null;
    final result = await entryDialog<bool>(
      context,
      existing ? 'Update price' : 'Add material',
      existing
          ? [
              FieldSpec(
                'Unit price (₱)',
                initial: row['price'] == null
                    ? ''
                    : ((row['price'] as int) / 100).toStringAsFixed(2),
                numeric: true,
              ),
            ]
          : const [
              FieldSpec('Category code'),
              FieldSpec('Material name'),
              FieldSpec('Unit'),
              FieldSpec('Unit price (₱)', numeric: true),
            ],
      (values) async {
        if (existing) {
          await store.setPrice(input(row, 'code'), values[0]);
        } else {
          await store.addMaterial(values[0], values[1], values[2], values[3]);
        }
        return true;
      },
      header: Text(
        existing ? input(row, 'name') : 'Examples: ${categories.join(', ')}',
      ),
    );
    if (result == true && mounted) await reload();
  }

  List<Widget> dashboard() => [
    card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Material costing and quotations',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Prepare a manual roll-up door estimate and track customer feedback.',
          ),
        ],
      ),
    ),
    Row(
      children: [
        for (final metric in [
          ('Projects', projects.length, 1),
          ('Quotations', quotes.length, 2),
          ('Drafts', drafts.length, 2),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Card(
                child: InkWell(
                  onTap: () => go(metric.$3),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        Text(
                          '${metric.$2}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(metric.$1),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    heading(
      context,
      search.isEmpty ? 'Recent quotations' : 'Matching quotations',
    ),
    ...quotes
        .where(
          (row) => matches(row, [
            'name',
            'project_name',
            'customer',
            'status',
            'number',
          ]),
        )
        .take(search.isEmpty ? 5 : 30)
        .map(quoteTile),
    if (search.isNotEmpty) ...[
      heading(context, 'Matching projects'),
      ...projects
          .where(
            (row) => matches(row, ['name', 'customer', 'company', 'address']),
          )
          .map(projectTile),
    ],
    if (quotes.isEmpty) const Text('Saved quotations will appear here.'),
  ];

  Widget quoteTile(RecordRow row) => Card(
    child: ListTile(
      leading: const Icon(Icons.description_outlined),
      title: Text(input(row, 'name')),
      subtitle: Text(
        '${input(row, 'customer')} · ${row['status']} · R${row['revision']}',
      ),
      trailing: Text(peso(row['current'] as int)),
      onTap: () => openQuote(row),
    ),
  );

  Widget projectTile(RecordRow row) => Card(
    child: ListTile(
      leading: const Icon(Icons.folder_outlined),
      title: Text(input(row, 'name')),
      subtitle: Text(
        [
          row['customer'],
          row['company'],
          row['address'],
        ].where((value) => value != '').join(' · '),
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (action) {
          final id = row['id'] as int;
          if (action == 'new') {
            edit(project: id);
          } else {
            go(2, project: id);
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'new', child: Text('New Quotation')),
          PopupMenuItem(value: 'records', child: Text('Load project records')),
        ],
      ),
      onTap: () => go(2, project: row['id'] as int),
    ),
  );

  List<Widget> projectPage() => [
    Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: project,
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('Add project'),
        ),
        OutlinedButton.icon(
          onPressed: customer,
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Add customer'),
        ),
      ],
    ),
    heading(context, 'Project records'),
    ...projects
        .where(
          (row) => matches(row, ['name', 'customer', 'company', 'address']),
        )
        .map(projectTile),
    if (projects.isEmpty) const Text('Add a customer, then create a project.'),
    heading(context, 'Customers'),
    ...customers
        .where((row) => matches(row, ['name', 'email', 'phone']))
        .map(
          (row) => Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(input(row, 'name')),
              onTap: () => customer(row),
              trailing: PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'edit') {
                    customer(row);
                  } else {
                    removeCustomer(row);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit customer')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete customer'),
                  ),
                ],
              ),
              subtitle: Text(
                [
                  row['email'],
                  row['phone'],
                ].where((value) => value != '').join(' · '),
              ),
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
    return [
      select<int>('Project', projectFilter ?? 0, {
        0: 'All projects',
        for (final row in projects) row['id'] as int: input(row, 'name'),
      }, (value) => setState(() => projectFilter = value == 0 ? null : value)),
      heading(context, 'Drafts'),
      if (visibleDrafts.isEmpty) const Text('No matching drafts.'),
      ...visibleDrafts.map(
        (row) => Card(
          child: ListTile(
            leading: const Icon(Icons.edit_note),
            title: Text(input(row, 'name')),
            subtitle: Text(
              '${row['project_name']} · Version ${row['version']}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => edit(draft: row),
          ),
        ),
      ),
      heading(context, 'Saved quotations'),
      if (visibleQuotes.isEmpty) const Text('No matching quotations.'),
      ...visibleQuotes.map(quoteTile),
    ];
  }

  List<Widget> catalog() => [
    Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.icon(
        onPressed: material,
        icon: const Icon(Icons.add),
        label: const Text('Add material'),
      ),
    ),
    heading(context, 'Material catalog'),
    ...materials
        .where((row) => matches(row, ['name', 'code', 'category', 'unit']))
        .map(
          (row) => Card(
            child: ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(input(row, 'name')),
              subtitle: Text(
                '${row['code']} · per ${row['unit']}${row['temporary'] == 1 ? ' · Sample price' : ''}',
              ),
              trailing: Text(
                row['price'] == null ? 'Set price' : peso(row['price'] as int),
              ),
              onTap: () => material(row),
            ),
          ),
        ),
  ];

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
    heading(context, 'Workspace'),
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
            'Sample prices and records are fictional. Each workspace is stored separately on this device.',
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: widget.onSwitch,
            child: Text(
              widget.sample
                  ? 'Return to work records'
                  : 'Open sample workspace',
            ),
          ),
        ],
      ),
    ),
    ListTile(
      leading: const Icon(Icons.storage_outlined),
      title: const Text('Reload database'),
      onTap: () {
        setState(() => loading = reload());
      },
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Joss Steel'),
          Text(
            widget.sample ? '${pages[tab]} · Sample workspace' : pages[tab],
            style: const TextStyle(fontSize: 12, color: Color(0xfff0f4fa)),
          ),
        ],
      ),
    ),
    body: FutureBuilder<void>(
      future: loading,
      builder: (context, snapshot) {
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
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 105),
            children: [
              if (tab != 4)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextField(
                    key: ValueKey('search-$tab'),
                    onChanged: (value) => setState(() => search = value),
                    decoration: InputDecoration(
                      labelText:
                          'Search ${tab == 0 ? 'records' : pages[tab].toLowerCase()}',
                      prefixIcon: const Icon(Icons.search),
                    ),
                  ),
                ),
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
      },
    ),
    floatingActionButton: tab == 4
        ? null
        : FloatingActionButton.extended(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('New Quotation'),
          ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: go,
      destinations: [
        for (final item in [
          (Icons.dashboard_outlined, 'Home'),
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
