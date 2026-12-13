import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'editor.dart';
import 'quotation.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

void main() => runApp(const JossSteelApp());

class JossSteelApp extends StatefulWidget {
  const JossSteelApp({
    super.key,
    this.open = SteelStore.open,
    this.seedStarterData = true,
  });
  final Future<SteelStore> Function({bool sample}) open;
  final bool seedStarterData;

  @override
  State<JossSteelApp> createState() => _JossSteelAppState();
}

class _JossSteelAppState extends State<JossSteelApp> {
  SteelStore? primary;
  bool loading = true;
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
      primary ??= await widget.open(sample: false);
      if (widget.seedStarterData) {
        await primary!.ensureStarterRecords();
        await primary!.ensureStarterQuotations();
      }
      final value = await primary!.setting('theme');
      theme =
          ThemeMode.values.where((mode) => mode.name == value).firstOrNull ??
          ThemeMode.system;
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
                          ],
                        ),
                      ),
              ),
            ),
          )
        : Workspace(store: primary!, theme: theme, onTheme: setTheme),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.store,
    required this.theme,
    required this.onTheme,
  });
  final SteelStore store;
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
  final searchController = TextEditingController();
  late Future<void> loading;
  bool recordsReady = false;
  bool addExpanded = false;
  final expandedRecordSections = <String>{};
  String dashboardFilter = 'All';
  String? materialCategory;
  int? customerFilter;
  SteelStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    loading = reload();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    setState(() => recordsReady = false);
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
      if (!customers.any((row) => row['id'] == customerFilter)) {
        customerFilter = null;
      }
      materials = data[2];
      quotes = data[3];
      drafts = data[4];
      convertedDrafts = data[5];
      recordsReady = true;
    });
  }

  void go(int value, {int? project}) {
    FocusScope.of(context).unfocus();
    setState(() {
      tab = value;
      addExpanded = false;
      search = '';
      searchController.clear();
      expandedRecordSections.clear();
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
          sample: false,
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
    if (added != null && mounted) {
      if (row == null) {
        FocusScope.of(context).unfocus();
        setState(() {
          customerFilter = null;
          search = '';
          searchController.clear();
        });
      }
      await reload();
    }
  }

  Future<void> material([RecordRow? row]) async {
    final existing = row != null;
    final needsVerification = existing && row['temporary'] == 1;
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
    if (result == true && mounted) {
      if (!existing) {
        FocusScope.of(context).unfocus();
        setState(() {
          materialCategory = null;
          search = '';
          searchController.clear();
        });
      }
      await reload();
    }
  }

  bool get hasFloatingAdd => tab == 0 || tab == 2 || tab == 3;
  Widget addRecordButton({
    required bool projectAction,
    bool collapseMenu = false,
  }) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 52),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    onPressed: !recordsReady || (projectAction && customers.isEmpty)
        ? null
        : () {
            if (collapseMenu) setState(() => addExpanded = false);
            if (projectAction) {
              project();
            } else {
              customer();
            }
          },
    child: Row(
      children: [
        Icon(
          projectAction
              ? Icons.create_new_folder_outlined
              : Icons.person_add_alt,
          size: 20,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(projectAction ? 'Add project' : 'Add customer')),
      ],
    ),
  );

  Widget floatingAdd() {
    final palette = SteelPalette.of(context);
    if (tab != 3 && addExpanded) {
      return AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.bottomRight,
        child: Material(
          color: palette.panel,
          elevation: 6,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 220,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Add new',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => addExpanded = false),
                        tooltip: 'Close add menu',
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  addRecordButton(projectAction: false, collapseMenu: true),
                  const SizedBox(height: 12),
                  addRecordButton(projectAction: true, collapseMenu: true),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return FloatingActionButton(
      heroTag: null,
      onPressed: tab == 3
          ? (recordsReady ? () => material() : null)
          : () => setState(() => addExpanded = true),
      tooltip: tab == 3 ? 'Add material' : 'Add customer or project',
      backgroundColor: tab != 3 || recordsReady
          ? SteelPalette.action
          : palette.disabledFill,
      foregroundColor: tab != 3 || recordsReady
          ? Colors.white
          : palette.disabledInk,
      elevation: tab != 3 || recordsReady ? 6 : 0,
      shape: const CircleBorder(),
      child: const Icon(Icons.add),
    );
  }

  Widget searchField() {
    final palette = SteelPalette.of(context);
    final field = TextField(
      key: ValueKey('search-$tab'),
      controller: searchController,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14),
      onChanged: (value) => setState(() {
        search = value;
        expandedRecordSections.clear();
      }),
      decoration: InputDecoration(
        hintText: switch (tab) {
          0 => 'Search records, quotes, projects…',
          1 => 'Search projects',
          2 => 'Search quotations',
          _ => 'Search materials, codes, specs…',
        },
        isDense: true,
        constraints: const BoxConstraints(minHeight: 48),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        prefixIcon: const Icon(Icons.search, size: 20),
        prefixIconConstraints: const BoxConstraints(minWidth: 44),
        suffixIcon: search.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() {
                  searchController.clear();
                  search = '';
                  expandedRecordSections.clear();
                }),
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.focus, width: 2),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: field),
            if (tab == 1 || tab == 2) ...[
              const SizedBox(width: 8),
              projectSearchFilter(),
            ],
          ],
        ),
      ),
    );
  }

  Widget projectSearchFilter() => PopupMenuButton<int>(
    tooltip: tab == 1 ? 'Filter by customer' : 'Filter by project',
    enabled: tab == 1 ? customers.isNotEmpty : projects.isNotEmpty,
    icon: const Icon(Icons.filter_list),
    style: IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      maximumSize: const Size(48, double.infinity),
      padding: EdgeInsets.zero,
      backgroundColor: SteelPalette.of(context).panel,
      foregroundColor: SteelPalette.of(context).secondary,
      disabledBackgroundColor: SteelPalette.of(context).disabledFill,
      disabledForegroundColor: SteelPalette.of(context).disabledInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: SteelPalette.of(context).border),
    ),
    onSelected: (value) => setState(() {
      if (tab == 1) {
        customerFilter = value == 0 ? null : value;
      } else {
        projectFilter = value == 0 ? null : value;
      }
      expandedRecordSections.clear();
    }),
    itemBuilder: (_) => [
      CheckedPopupMenuItem(
        value: 0,
        checked: (tab == 1 ? customerFilter : projectFilter) == null,
        child: Text(tab == 1 ? 'All customers' : 'All projects'),
      ),
      for (final row in tab == 1 ? customers : projects)
        CheckedPopupMenuItem(
          value: row['id'] as int,
          checked: (tab == 1 ? customerFilter : projectFilter) == row['id'],
          child: Text(input(row, 'name')),
        ),
    ],
  );

  bool pendingQuote(RecordRow row) => input(row, 'status') != 'Approved';

  List<Widget> dashboard() {
    final searching = search.trim().isNotEmpty;
    final approved = quotes
        .where((row) => input(row, 'status') == 'Approved')
        .length;
    final pending = quotes.where(pendingQuote).length;
    final showDrafts = dashboardFilter == 'Drafts';
    final matchingQuotes = quotes
        .where(
          (row) =>
              matches(row, [
                'name',
                'project_name',
                'customer',
                'status',
                'number',
              ]) &&
              (dashboardFilter == 'All' ||
                  (dashboardFilter == 'Approved' &&
                      input(row, 'status') == 'Approved') ||
                  (dashboardFilter == 'Pending' && pendingQuote(row))),
        )
        .toList();
    final matchingDrafts = drafts
        .where((row) => matches(row, ['name', 'project_name']))
        .toList();
    final matchingProjects = projects.where(
      (row) => matches(row, ['name', 'customer', 'company', 'address']),
    );
    final count = showDrafts ? matchingDrafts.length : matchingQuotes.length;
    return [
      dashboardSummary(),
      searchField(),
      const SizedBox(height: 6),
      LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            for (final (value, label) in [
              ('All', 'All'),
              ('Approved', 'Approved ($approved)'),
              ('Pending', 'Pending ($pending)'),
              ('Drafts', 'Drafts (${drafts.length})'),
            ])
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: value == 'Drafts' ? 0 : 4),
                  child: Tooltip(
                    message: label,
                    child: ChoiceChip(
                      label: SizedBox(
                        width: double.infinity,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            constraints.maxWidth >= 360 ? label : value,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      visualDensity: VisualDensity.compact,
                      selected: dashboardFilter == value,
                      showCheckmark: false,
                      selectedColor: SteelPalette.action,
                      backgroundColor: SteelPalette.of(context).panel,
                      labelStyle: TextStyle(
                        color: dashboardFilter == value
                            ? Colors.white
                            : SteelPalette.of(context).secondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: dashboardFilter == value
                              ? SteelPalette.action
                              : SteelPalette.of(context).border,
                        ),
                      ),
                      onSelected: (_) =>
                          setState(() => dashboardFilter = value),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: heading(
              context,
              showDrafts
                  ? (searching ? 'Matching drafts' : 'Recent drafts')
                  : (searching ? 'Matching quotations' : 'Recent quotations'),
            ),
          ),
          if (count > 0)
            TextButton(onPressed: () => go(2), child: const Text('See all')),
        ],
      ),
      if (count == 0)
        card(
          Text(
            searching
                ? 'No records match your search.'
                : showDrafts
                ? 'No unfinished drafts.'
                : 'No quotations in this view.',
          ),
        ),
      if (showDrafts)
        ...matchingDrafts
            .take(5)
            .map(
              (row) => RecordCard(
                icon: Icons.edit_note_outlined,
                title: input(row, 'name'),
                subtitle: input(row, 'project_name'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => edit(draft: row),
              ),
            )
      else
        ...matchingQuotes.take(5).map(quoteTile),
      if (searching && !showDrafts) ...[
        heading(context, 'Matching projects'),
        if (matchingProjects.isEmpty)
          card(const Text('No projects match your search.')),
        ...matchingProjects.map(projectTile),
      ],
    ];
  }

  Widget dashboardSummary() {
    final approved = quotes
        .where((row) => input(row, 'status') == 'Approved')
        .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(252);
          final tiles = [
            dashboardMetric(
              'Projects',
              projects.length,
              Icons.folder_outlined,
              () => go(1),
              '${customers.length} customers',
              compact: compact,
            ),
            dashboardMetric(
              'Quotations',
              quotes.length,
              Icons.description_outlined,
              () => go(2),
              '$approved approved',
              compact: compact,
            ),
            dashboardMetric(
              'Drafts',
              drafts.length,
              Icons.edit_note_outlined,
              () => setState(() => dashboardFilter = 'Drafts'),
              drafts.isEmpty ? 'No drafts' : 'Unfinished',
              compact: compact,
            ),
          ];
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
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
    );
  }

  Widget dashboardMetric(
    String label,
    int count,
    IconData icon,
    VoidCallback onTap,
    String note, {
    required bool compact,
  }) {
    final palette = SteelPalette.of(context);
    final warm = label == 'Drafts';
    final color = warm ? palette.amberInk : palette.ink;
    final title = Text(
      label,
      style: TextStyle(
        fontSize: 12,
        color: palette.secondary,
        fontWeight: FontWeight.w600,
      ),
    );
    final value = Text(
      '$count',
      style: TextStyle(
        color: color,
        fontSize: 28,
        height: 1.1,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Material(
      color: warm ? palette.selected : palette.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: warm ? palette.warmBorder : palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: compact
              ? Row(
                  children: [
                    Icon(icon, size: 20, color: color),
                    const SizedBox(width: 10),
                    Expanded(child: title),
                    const SizedBox(width: 10),
                    value,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: 4),
                        Icon(icon, size: 17, color: color),
                      ],
                    ),
                    const SizedBox(height: 10),
                    value,
                    const SizedBox(height: 8),
                    Text(
                      note,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: warm ? palette.amberInk : palette.secondary,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  String quotationUpdated(RecordRow row) {
    final parsed = DateTime.tryParse(input(row, 'updated'))?.toLocal();
    if (parsed == null) return '';
    final today = DateTime.now();
    if (parsed.year == today.year &&
        parsed.month == today.month &&
        parsed.day == today.day) {
      return 'Updated today';
    }
    return 'Updated ${dateLabel(input(row, 'updated'))}';
  }

  Widget quoteTile(RecordRow row, {Future<void> Function()? onRefresh}) {
    final theme = Theme.of(context);
    final palette = SteelPalette.of(context);
    final subtitle = [
      input(row, 'customer'),
      quotationUpdated(row),
    ].where((value) => value.isNotEmpty).join(' · ');
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () async {
          await openQuote(row);
          await onRefresh?.call();
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 30,
                    height: 32,
                    decoration: BoxDecoration(
                      color: palette.total,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.description_outlined,
                      size: 18,
                      color: palette.totalInk,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          input(row, 'name'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            height: 1.3,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Quotation actions',
                    padding: EdgeInsets.zero,
                    onSelected: (action) async {
                      if (action == 'revise') {
                        await edit(quote: row);
                      } else {
                        await openQuote(row);
                      }
                      await onRefresh?.call();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'open',
                        child: Text('Open quotation'),
                      ),
                      PopupMenuItem(
                        value: 'revise',
                        child: Text('Revise estimate'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              QuotationStatusRow(
                revision: row['revision'] as int,
                status: input(row, 'status'),
                amount: row['current'] as int,
                statusControl: QuotationStatusButton(
                  key: ValueKey('quote-status-${row['id']}'),
                  store: store,
                  quote: row,
                  onChanged: () async {
                    await reload();
                    await onRefresh?.call();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  RecordRow? latestProjectQuotation(Object? projectId) =>
      quotes.where((quote) => quote['project_id'] == projectId).firstOrNull;

  Widget projectTile(RecordRow row, {bool selected = false}) {
    final activity = projectActivity(row['id']);
    final quotation = latestProjectQuotation(row['id']);
    return ProjectDetailsCard(
      project: row,
      selected: selected,
      activity: activity == null ? null : dateLabel(activity),
      quotation: quotation,
      onQuotationTap: quotation == null ? null : () => openQuote(quotation),
      actions: selected
          ? null
          : PopupMenuButton<String>(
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
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'new', child: Text('New Quotation')),
                const PopupMenuItem(value: 'edit', child: Text('Edit project')),
                PopupMenuItem(
                  value: 'records',
                  enabled: projectActivity(row['id']) != null,
                  child: const Text('Load project records'),
                ),
              ],
            ),
      onTap: selected ? null : () => go(2, project: row['id'] as int),
    );
  }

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

  List<Widget> projectPage() {
    final visible = projects
        .where(
          (row) =>
              (customerFilter == null ||
                  row['customer_id'] == customerFilter) &&
              matches(row, [
                'name',
                'customer',
                'company',
                'address',
                'phone',
                'email',
              ]),
        )
        .toList();
    return [
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 12.0;
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final width = constraints.maxWidth >= 340 * textScale
              ? (constraints.maxWidth - gap) / 2
              : constraints.maxWidth;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              SizedBox(
                width: width,
                child: addRecordButton(projectAction: false),
              ),
              SizedBox(
                width: width,
                child: addRecordButton(projectAction: true),
              ),
            ],
          );
        },
      ),
      heading(context, 'Project records'),
      ...visible.map(projectTile),
      if (projects.isNotEmpty && visible.isEmpty)
        card(const Text('No matching projects.')),
      if (projects.isEmpty)
        Text(
          customers.isEmpty
              ? 'No projects yet. Add a customer to enable Add project.'
              : 'No projects yet. Create one to start a quotation.',
        ),
      heading(context, 'Customers'),
      if (customers.isEmpty)
        card(
          const Text(
            'No customers yet. Add a customer using the button above.',
          ),
        ),
      ...customers
          .where(
            (row) =>
                (customerFilter == null || row['id'] == customerFilter) &&
                matches(row, ['name', 'email', 'phone']),
          )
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
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit customer'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    enabled: !projects.any(
                      (project) => project['customer_id'] == row['id'],
                    ),
                    child: const Text('Delete customer'),
                  ),
                ],
              ),
            ),
          ),
    ];
  }

  Future<void> viewAllQuotationRecords({required bool saved}) async {
    final selectedProject = projectFilter;
    final query = search.trim().toLowerCase();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (pageContext, change) {
            final items = (saved ? quotes : drafts)
                .where(
                  (row) =>
                      (selectedProject == null ||
                          row['project_id'] == selectedProject) &&
                      (saved
                              ? [
                                  'name',
                                  'project_name',
                                  'customer',
                                  'status',
                                  'number',
                                ]
                              : ['name', 'project_name'])
                          .any(
                            (key) =>
                                input(row, key).toLowerCase().contains(query),
                          ),
                )
                .toList();
            Future<void> refreshPage() async {
              if (pageContext.mounted) change(() {});
            }

            return Scaffold(
              appBar: steelAppBar(
                pageContext,
                saved ? 'Saved quotations' : 'Drafts',
              ),
              body: items.isEmpty
                  ? Center(
                      child: Text(
                        saved
                            ? 'No matching quotations.'
                            : 'No matching drafts.',
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      itemBuilder: (_, index) {
                        final row = items[index];
                        if (saved)
                          return quoteTile(row, onRefresh: refreshPage);
                        return RecordCard(
                          icon: Icons.edit_note_outlined,
                          title: input(row, 'name'),
                          subtitle:
                              '${row['project_name']} · Version ${row['version']}',
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await edit(draft: row);
                            await refreshPage();
                          },
                        );
                      },
                    ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> recordSection({
    required String title,
    required Iterable<RecordRow> records,
    required String emptyMessage,
    required Widget Function(RecordRow) tile,
    bool fixedHeight = false,
  }) {
    final items = records.toList();
    if (fixedHeight) {
      final palette = SteelPalette.of(context);
      return [
        Row(
          children: [
            Expanded(child: heading(context, title)),
            TextButton(
              onPressed: items.isEmpty
                  ? null
                  : () => viewAllQuotationRecords(
                      saved: title == 'Saved quotations',
                    ),
              child: Text('View All (${items.length})'),
            ),
          ],
        ),
        Container(
          decoration: BoxDecoration(
            color: palette.inset,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(emptyMessage),
                  ),
                )
              : ContentSizedRecordList(
                  listKey: PageStorageKey<Object>((
                    'content-record-section',
                    title,
                    projectFilter,
                    search,
                  )),
                  itemCount: items.length,
                  itemBuilder: (_, index) => tile(items[index]),
                ),
        ),
      ];
    }
    final expanded = expandedRecordSections.contains(title);
    final displayed = expanded ? items : items.take(5).toList();
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: heading(context, title)),
          if (items.length > 5)
            TextButton(
              onPressed: () => setState(() {
                if (expanded) {
                  expandedRecordSections.remove(title);
                } else {
                  expandedRecordSections.add(title);
                }
              }),
              child: Text(
                expanded ? 'Show less' : 'View all (${items.length})',
              ),
            ),
        ],
      ),
      if (items.isEmpty)
        card(Text(emptyMessage))
      else if (displayed.length <= 2)
        ...displayed.map(tile)
      else
        SizedBox(
          height: (MediaQuery.sizeOf(context).height * .45).clamp(240.0, 400.0),
          child: ListView.builder(
            key: PageStorageKey<Object>((
              'record-section',
              title,
              projectFilter,
              search,
              expanded,
            )),
            primary: false,
            padding: EdgeInsets.zero,
            itemCount: displayed.length,
            itemBuilder: (_, index) => tile(displayed[index]),
          ),
        ),
    ];
  }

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
      if (selected != null) projectTile(selected, selected: true),
      ...recordSection(
        title: 'Saved quotations',
        fixedHeight: true,
        records: visibleQuotes,
        emptyMessage: 'No matching quotations.',
        tile: quoteTile,
      ),
      ...recordSection(
        title: 'Drafts',
        fixedHeight: true,
        records: visibleDrafts,
        emptyMessage: 'No matching drafts.',
        tile: (row) => RecordCard(
          icon: Icons.edit_note_outlined,
          title: input(row, 'name'),
          subtitle: '${row['project_name']} · Version ${row['version']}',
          maxTitleLines: 2,
          maxSubtitleLines: 2,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => edit(draft: row),
        ),
      ),
      if (archived.isNotEmpty)
        ...recordSection(
          title: 'Converted draft history',
          records: archived,
          emptyMessage: 'No converted drafts.',
          tile: (row) => RecordCard(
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
        ),
    ];
  }

  Widget catalogPrice(RecordRow row) {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    final unit = switch (input(row, 'unit')) {
      'pc' => 'piece',
      'm' => 'metre',
      'ft' => 'foot',
      final value => value,
    };
    final stock = stockLength(row);
    final basis = stock != null && input(row, 'unit') == 'pc'
        ? 'per ${quantity(stock)} m piece'
        : 'per $unit';
    return LayoutBuilder(
      builder: (context, constraints) {
        final price = row['price'] == null
            ? Text(
                'Not set',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: palette.error,
                ),
              )
            : Amount(
                row['price'] as int,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  height: 1.2,
                  color: palette.totalInk,
                  fontWeight: FontWeight.w800,
                ),
              );
        final description = Text(
          basis,
          style: theme.textTheme.bodyMedium?.copyWith(color: palette.secondary),
        );
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(220)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [description, const SizedBox(height: 6), price],
          );
        }
        return Row(
          children: [
            Expanded(child: description),
            const SizedBox(width: 12),
            Flexible(
              child: Align(alignment: Alignment.centerRight, child: price),
            ),
          ],
        );
      },
    );
  }

  IconData materialIcon(String category) => switch (category) {
    'BARREL' => Icons.plumbing,
    'BARS' || 'GUIDE' => Icons.straighten,
    'SLATS' => Icons.view_week_outlined,
    'PLATES' => Icons.layers_outlined,
    'WHEELS' => Icons.circle_outlined,
    'SPRING' => Icons.settings_outlined,
    _ => Icons.inventory_2_outlined,
  };

  String materialCategoryLabel(String category) => switch (category) {
    'BARREL' => 'Barrel',
    'BARS' => 'Bars',
    'GUIDE' => 'Guides',
    'SLATS' => 'Slats',
    'PLATES' => 'Plates',
    'SPRING' => 'Springs',
    'WHEELS' => 'Wheels',
    'HARDWARE' => 'Hardware',
    _ => category,
  };

  Widget catalogItem(RecordRow row) {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    final stock = stockLength(row);
    return Card(
      key: ValueKey('material-${row['code']}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => material(row),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 32,
                decoration: BoxDecoration(
                  color: palette.total,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  materialIcon(input(row, 'category')),
                  size: 18,
                  color: palette.totalInk,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            input(row, 'name'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Edit material price',
                          child: Icon(
                            Icons.edit_outlined,
                            size: 20,
                            color: palette.focus,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.total,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            input(row, 'code'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.totalInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (stock != null)
                          Text(
                            'Stock length: ${quantity(stock)} m',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.secondary,
                            ),
                          ),
                      ],
                    ),
                    if (stock != null && !supportsStock(row, stock)) ...[
                      const SizedBox(height: 8),
                      const RecordLabel(
                        'Unsupported stock',
                        tone: LabelTone.warning,
                      ),
                    ],
                    const SizedBox(height: 8),
                    catalogPrice(row),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> catalog() {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    final categories =
        materials.map((row) => input(row, 'category')).toSet().toList()..sort();
    final matching = materials
        .where((row) => matches(row, ['name', 'code', 'category', 'unit']))
        .toList();
    final counts = <String, int>{};
    final grouped = <String, List<RecordRow>>{};
    for (final row in matching) {
      final category = input(row, 'category');
      counts[category] = (counts[category] ?? 0) + 1;
      if (materialCategory == null || materialCategory == category) {
        (grouped[category] ??= []).add(row);
      }
    }
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: Semantics(
          header: true,
          child: Text('Material catalog', style: theme.textTheme.headlineSmall),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final category in <String?>[null, ...categories])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(
                    category == null
                        ? 'All (${matching.length})'
                        : '${materialCategoryLabel(category)} (${counts[category] ?? 0})',
                  ),
                  selected: materialCategory == category,
                  showCheckmark: false,
                  selectedColor: SteelPalette.action,
                  backgroundColor: palette.panel,
                  labelStyle: TextStyle(
                    color: materialCategory == category
                        ? Colors.white
                        : palette.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: materialCategory == category
                          ? SteelPalette.action
                          : palette.border,
                    ),
                  ),
                  onSelected: (_) =>
                      setState(() => materialCategory = category),
                ),
              ),
          ],
        ),
      ),
      if (grouped.isEmpty) ...[
        const SizedBox(height: 12),
        card(const Text('No matching materials.')),
      ],
      for (final group in grouped.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Semantics(
            header: true,
            child: Row(
              children: [
                Text(
                  group.key,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.secondary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .8,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(child: Divider()),
                const SizedBox(width: 10),
                Text(
                  '${group.value.length} ${group.value.length == 1 ? 'item' : 'items'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.secondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        ...group.value.map(catalogItem),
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
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: steelAppBar(context, pages[tab]),
    floatingActionButton:
        hasFloatingAdd &&
            recordsReady &&
            MediaQuery.viewInsetsOf(context).bottom == 0
        ? floatingAdd()
        : null,
    floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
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
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              hasFloatingAdd ? (addExpanded && tab != 3 ? 240 : 96) : 16,
            ),
            children: [
              if (tab != 0 && tab != 4) searchField(),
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
    bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: SteelPalette.of(context).navigationGradient,
              border: Border(
                top: BorderSide(
                  color: SteelPalette.of(context).navigationBorder,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    for (var index = 0; index < pages.length; index++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Container(
                            height: 2,
                            decoration: BoxDecoration(
                              color: tab == index
                                  ? SteelPalette.navigationAccent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                NavigationBar(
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
                      NavigationDestination(
                        icon: Icon(item.$1),
                        label: item.$2,
                      ),
                  ],
                ),
              ],
            ),
          ),
  );
}
