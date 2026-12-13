import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'costing.dart';
import 'editor.dart';
import 'quotation.dart';
import 'store.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

void main() => runApp(const JossSteelApp());

class JossSteelApp extends StatefulWidget {
  const JossSteelApp({
    super.key,
    this.open = SteelStore.open,
    this.seedStarterData = false,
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
      convertedDrafts = [],
      savedRecordRows = [];
  int tab = 0;
  int? projectFilter;
  int? quotationCustomerFilter;
  String search = '';
  final searchesByTab = <int, String>{};
  (String, int, int)? selectedQuotationRecord;
  final searchController = TextEditingController();
  final materialPriceController = TextEditingController();
  final materialPriceFormKey = GlobalKey();
  String? materialPriceCode;
  String? materialPriceError;
  bool savingMaterialPrice = false;
  late Future<void> loading;
  bool recordsReady = false;
  bool addExpanded = false;
  final expandedRecordSections = <String>{};
  String dashboardFilter = 'All';
  String? materialCategory;
  int? customerFilter;
  int? selectedProjectId;
  SteelStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    loading = reload();
  }

  @override
  void dispose() {
    searchController.dispose();
    materialPriceController.dispose();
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
      store.savedRecords(),
    ]);
    if (!mounted) return;
    setState(() {
      projects = data[0];
      customers = data[1];
      if (!projects.any((row) => row['id'] == selectedProjectId)) {
        selectedProjectId = null;
      }
      if (!customers.any((row) => row['id'] == customerFilter)) {
        customerFilter = null;
      }
      materials = data[2];
      if (materialPriceCode != null &&
          !materials.any((row) => row['code'] == materialPriceCode)) {
        materialPriceCode = null;
        materialPriceController.clear();
      }
      quotes = data[3];
      drafts = data[4];
      convertedDrafts = data[5];
      savedRecordRows = data[6];
      if (!projects.any((row) => row['id'] == projectFilter))
        projectFilter = null;
      if (!customers.any((row) => row['id'] == quotationCustomerFilter))
        quotationCustomerFilter = null;
      recordsReady = true;
    });
  }

  void go(int value, {int? project}) {
    FocusScope.of(context).unfocus();
    setState(() {
      searchesByTab[tab] = search;
      tab = value;
      addExpanded = false;
      search = searchesByTab[value] ?? '';
      searchController.text = search;
      expandedRecordSections.clear();
      if (value == 2 && project != null) {
        projectFilter = project;
        quotationCustomerFilter =
            projects
                    .where((row) => row['id'] == project)
                    .firstOrNull?['customer_id']
                as int?;
      }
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
          project: project ?? (tab == 2 ? projectFilter : null),
        ),
      ),
    );
    if (!mounted) return;
    await reload();
    if (!mounted || destination == null) return;
    go(2);
    if (destination == 0)
      notify(context, 'Draft saved.', tone: AppModalTone.success);
    if (destination > 0) {
      notify(
        context,
        quote == null ? 'Quotation saved.' : 'Revision saved.',
        tone: AppModalTone.success,
      );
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
    if (saved == true && mounted) {
      if (row == null) setState(() => customerFilter = null);
      await reload();
    }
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
      tone: AppModalTone.destructive,
    );
    if (deleted == true && mounted) {
      await reload();
      if (mounted)
        notify(context, 'Customer deleted.', tone: AppModalTone.success);
    }
  }

  Future<void> project([RecordRow? row]) async {
    if (customers.isEmpty) {
      notify(context, 'Add a customer first.');
      return;
    }
    final previous = row ?? const <String, Object?>{};
    var customer =
        row?['customer_id'] as int? ??
        customerFilter ??
        customers.first['id'] as int;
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
          selectedProjectId = added;
          search = '';
          searchController.clear();
        });
      }
      await reload();
    }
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
          : [
              FieldSpec(
                'Category',
                initial: categories.first,
                choices: {
                  for (final code in {
                    ...categories,
                    ...materials.map((m) => input(m, 'category')),
                  })
                    code: materialCategoryLabel(code),
                },
              ),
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
        row != null ? input(row, 'name') : 'For 6 m stock, use pc as the unit and enter the price of one full stock piece.',
      ),
      action: 'Save',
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

  bool get hasFloatingAdd => false;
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
    if (tab == 2) {
      return FloatingActionButton(
        heroTag: null,
        tooltip: 'New Quotation',
        onPressed: recordsReady ? () => edit() : null,
        child: const Icon(Icons.add),
      );
    }
    if (tab == 0 && addExpanded) {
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
    final field = TextField(
      key: ValueKey('search-$tab'),
      controller: searchController,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14),
      onChanged: (value) => setState(() {
        search = value;
        expandedRecordSections.clear();
      }),
      decoration: controlDecoration(
        hint: switch (tab) {
          0 => 'Search records…',
          1 => 'Search projects',
          2 => 'Search quotations',
          _ => 'Name or code',
        },
        prefixIcon: const Icon(Icons.search, size: 20),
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
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SizedBox(height: controlHeight(context), child: field),
            ),
            if (tab == 2) ...[const SizedBox(width: 8), projectSearchFilter()],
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
      minimumSize: appControlMinSize,
      maximumSize: const Size(appControlHeight, double.infinity),
      padding: EdgeInsets.zero,
      backgroundColor: SteelPalette.of(context).panel,
      foregroundColor: SteelPalette.of(context).secondary,
      disabledBackgroundColor: SteelPalette.of(context).disabledFill,
      disabledForegroundColor: SteelPalette.of(context).disabledInk,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(appControlRadius),
      ),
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
                  dashboardFilter == input(row, 'status') ||
                  (dashboardFilter == 'Pending' && pendingQuote(row))),
        )
        .toList();
    final matchingDrafts = drafts
        .where((row) => matches(row, ['name', 'project_name']))
        .toList();
    final count = showDrafts ? matchingDrafts.length : matchingQuotes.length;
    return [
      dashboardSummary(),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: Text(
              showDrafts ? 'Drafts' : 'Quotations',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          FilledButton(
            onPressed: recordsReady ? () => edit() : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            child: const Text('+ New quotation'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final filter = Tooltip(
            message: dashboardFilter == 'All'
                ? 'All statuses'
                : dashboardFilter,
            child: select<String>(
              'Status',
              dashboardFilter,
              {
                'All': 'All statuses',
                for (final status in statuses) status: status,
                'Pending': 'Pending',
                'Drafts': 'Drafts',
              },
              (value) => setState(() => dashboardFilter = value),
              compact: true,
              showLabel: false,
            ),
          );
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(280)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [searchField(), filter, const SizedBox(height: 8)],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: searchField()),
                const SizedBox(width: 8),
                SizedBox(
                  width: (constraints.maxWidth * .4)
                      .clamp(136.0, 200.0)
                      .toDouble(),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: filter,
                  ),
                ),
              ],
            ),
          );
        },
      ),
      Card(
        elevation: 0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (count == 0)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  search.trim().isNotEmpty
                      ? 'No records match your search.'
                      : showDrafts
                      ? 'No unfinished drafts.'
                      : 'No quotations in this view.',
                ),
              ),
            if (showDrafts)
              for (final row in matchingDrafts.take(5))
                RecordCard(
                  icon: Icons.edit_note_outlined,
                  title: input(row, 'name'),
                  subtitle: input(row, 'project_name'),
                  onTap: () => edit(draft: row),
                  trailing: const Icon(Icons.chevron_right),
                )
            else
              for (final row in matchingQuotes.take(5))
                dashboardQuotationRow(row),
            TextButton(
              onPressed: count == 0
                  ? null
                  : () => viewAllQuotationRecords(
                      saved: !showDrafts,
                      statusFilter: dashboardFilter,
                      dashboardRows: true,
                    ),
              child: Text(
                showDrafts ? 'View all drafts' : 'View all quotations',
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget dashboardSummary() {
    final unquoted = projects
        .where(
          (project) =>
              !quotes.any((quote) => quote['project_id'] == project['id']),
        )
        .length;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: dashboardMetric('Projects', projects.length, () => go(1)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: dashboardMetric('Quotations', quotes.length, () => go(2)),
          ),
          const SizedBox(width: 8),
          Expanded(child: dashboardMetric('Unquoted', unquoted, null)),
        ],
      ),
    );
  }

  Widget dashboardMetric(String label, int count, VoidCallback? onTap) {
    final palette = SteelPalette.of(context);
    return Material(
      color: palette.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: palette.secondary),
              ),
              const SizedBox(height: 6),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget dashboardQuotationRow(
    RecordRow row, {
    Future<void> Function()? onRefresh,
  }) {
    final palette = SteelPalette.of(context);
    final created = DateTime.tryParse(input(row, 'original_date'));
    final quotationDate = DateTime.tryParse(
      input(row, 'quotation_date').isEmpty
          ? input(row, 'original_date')
          : input(row, 'quotation_date'),
    )?.toLocal();
    final control =
        'Q-${created?.year ?? quotationDate?.year ?? '----'}-${input(row, 'id').padLeft(3, '0')}';
    final projectName = input(row, 'project_name').trim().isEmpty
        ? input(row, 'name')
        : input(row, 'project_name');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: palette.panel,
          child: InkWell(
            key: ValueKey('dashboard-quote-${row['id']}'),
            onTap: () async {
              await openQuote(row);
              await onRefresh?.call();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          control,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          quotationDate == null
                              ? '—'
                              : DateFormat('MMM d, y').format(quotationDate),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Tooltip(
                    message: projectName,
                    child: Text(
                      projectName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          input(row, 'customer'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: QuotationStatusButton(
                            key: ValueKey('dashboard-status-${row['id']}'),
                            store: store,
                            quote: row,
                            onChanged: () async {
                              await reload();
                              await onRefresh?.call();
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Divider(height: 1, color: palette.border),
        ),
      ],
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
                        Tooltip(
                          message: input(row, 'name'),
                          child: Text(
                            input(row, 'name'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              height: 1.3,
                              fontSize: 14,
                            ),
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
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 2),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              QuotationStatusRow(
                compact: true,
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
      onNewQuotation: () => edit(project: row['id'] as int),
      onViewQuotations: selected && tab == 1
          ? () => go(2, project: row['id'] as int)
          : null,
      actions: selected
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Project actions',
              onSelected: (action) {
                final id = row['id'] as int;
                if (action == 'edit') {
                  project(row);
                } else {
                  go(2, project: id);
                }
              },
              itemBuilder: (_) => [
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

  bool projectIsVisible(RecordRow row) =>
      (customerFilter == null || row['customer_id'] == customerFilter) &&
      matches(row, [
        'name',
        'customer',
        'company',
        'address',
        'phone',
        'email',
      ]);

  RecordRow? get selectedProjectRecord => projects
      .where((row) => row['id'] == selectedProjectId && projectIsVisible(row))
      .firstOrNull;

  Future<void> showProjectDetails(RecordRow row) async {
    final quotation = latestProjectQuotation(row['id']);
    final activity = projectActivity(row['id']);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      builder: (sheetContext) => ProjectInformationSheet(
        project: row,
        quotation: quotation,
        activity: activity == null ? null : dateLabel(activity),
        onClose: () => Navigator.pop(sheetContext),
        onEdit: () {
          Navigator.pop(sheetContext);
          project(row);
        },
        onQuotationTap: quotation == null
            ? null
            : () {
                Navigator.pop(sheetContext);
                openQuote(quotation);
              },
        onViewQuotations: () {
          Navigator.pop(sheetContext);
          go(2, project: row['id'] as int);
        },
        onNewQuotation: () {
          Navigator.pop(sheetContext);
          edit(project: row['id'] as int);
        },
      ),
    );
  }

  List<Widget> projectPage() {
    final visible = projects.where(projectIsVisible).toList();
    final selectedCustomer = customers
        .where((row) => row['id'] == customerFilter)
        .firstOrNull;
    final palette = SteelPalette.of(context);
    final headingStyle = Theme.of(context).textTheme.titleMedium;
    return [
      card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: 'Customer actions',
                    enabled: selectedCustomer != null,
                    padding: EdgeInsets.zero,
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          Icon(
                            Icons.person_outline,
                            size: 18,
                            color: palette.focus,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Customer',
                              style: headingStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    onSelected: (action) {
                      if (selectedCustomer == null) return;
                      if (action == 'edit') {
                        customer(selectedCustomer);
                      } else {
                        removeCustomer(selectedCustomer);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit customer'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        enabled:
                            selectedCustomer != null &&
                            !projects.any(
                              (row) =>
                                  row['customer_id'] == selectedCustomer['id'],
                            ),
                        child: const Text('Delete customer'),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => customer(),
                  child: const Text('+ Add customer'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            select<int>(
              'Customer',
              customerFilter ?? 0,
              {
                0: 'All customers',
                for (final row in customers)
                  row['id'] as int: input(row, 'name'),
              },
              (id) => setState(() {
                customerFilter = id == 0 ? null : id;
                selectedProjectId = null;
              }),
              compact: true,
              showLabel: false,
            ),
          ],
        ),
      ),
      card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.folder_outlined, size: 18, color: palette.focus),
                const SizedBox(width: 8),
                Expanded(child: Text('Project records', style: headingStyle)),
                TextButton(
                  onPressed: customers.isEmpty ? null : () => project(),
                  child: const Text('+ Add project'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            searchField(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: palette.total,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Project',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'Customer',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 20,
                  horizontal: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      projects.isEmpty
                          ? (customers.isEmpty
                                ? 'Add a customer, then create a project.'
                                : 'No projects yet. Select Add project to create one.')
                          : 'No projects match the selected customer and search.',
                    ),
                    if (projects.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(() {
                          customerFilter = null;
                          selectedProjectId = null;
                          search = '';
                          searchController.clear();
                        }),
                        child: const Text('Show all projects'),
                      ),
                  ],
                ),
              ),
            for (final row in visible) ...[
              Semantics(
                selected: row['id'] == selectedProjectId,
                button: true,
                child: Material(
                  color: row['id'] == selectedProjectId
                      ? palette.selected
                      : Colors.transparent,
                  child: InkWell(
                    key: ValueKey('project-row-${row['id']}'),
                    onTap: () =>
                        setState(() => selectedProjectId = row['id'] as int),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 64),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Text(
                                input(row, 'name').trim().isEmpty
                                    ? 'Untitled project'
                                    : input(row, 'name'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      input(row, 'customer'),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.secondary,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 32,
                                    child: IconButton(
                                      padding: EdgeInsets.zero,
                                      tooltip: 'Project details',
                                      icon: const Icon(
                                        Icons.info_outline,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        setState(
                                          () => selectedProjectId =
                                              row['id'] as int,
                                        );
                                        showProjectDetails(row);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
            ],
          ],
        ),
      ),
    ];
  }

  Widget projectActions() {
    final selectedId = selectedProjectRecord?['id'] as int?;
    final enabled = recordsReady && selectedId != null;
    return DecoratedBox(
      decoration: BoxDecoration(color: SteelPalette.of(context).panel),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final quotations = OutlinedButton(
              onPressed: enabled ? () => go(2, project: selectedId) : null,
              child: const Text('Quotations'),
            );
            final create = FilledButton(
              onPressed: enabled ? () => edit(project: selectedId) : null,
              child: const Text('+ New quotation'),
            );
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(300)) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [quotations, const SizedBox(height: 8), create],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: quotations),
                  const SizedBox(width: 8),
                  Expanded(child: create),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> viewAllQuotationRecords({
    required bool saved,
    String statusFilter = 'All',
    bool dashboardRows = false,
  }) async {
    final selectedProject = dashboardRows ? null : projectFilter;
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
                      (!saved ||
                          statusFilter == 'All' ||
                          statusFilter == input(row, 'status') ||
                          (statusFilter == 'Approved' &&
                              input(row, 'status') == 'Approved') ||
                          (statusFilter == 'Pending' && pendingQuote(row))) &&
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
                        if (saved) {
                          return dashboardRows
                              ? dashboardQuotationRow(
                                  row,
                                  onRefresh: refreshPage,
                                )
                              : quoteTile(row, onRefresh: refreshPage);
                        }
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

  List<RecordRow> filteredSavedRecords({int? customerId, int? projectId}) {
    final projectIds = projects
        .where((row) => customerId == null || row['customer_id'] == customerId)
        .map((row) => row['id'])
        .toSet();
    return savedRecordRows
        .where(
          (row) =>
              projectIds.contains(row['project_id']) &&
              (projectId == null || row['project_id'] == projectId),
        )
        .toList();
  }

  Future<void> openSavedRecord(RecordRow record) async {
    final kind = input(record, 'kind');
    final id = record['record_id'] as int;
    if (kind == 'saved') {
      final quote = quotes.where((row) => row['id'] == id).firstOrNull;
      if (quote != null)
        await openQuote(quote);
      else
        notify(context, 'This quotation is unavailable. Reload the records.');
    } else if (kind == 'draft') {
      final draft = drafts.where((row) => row['id'] == id).firstOrNull;
      if (draft != null) await edit(draft: draft);
    } else if (kind == 'previous_draft') {
      await showDraftHistory(context, store, id);
    } else {
      try {
        final estimate = await store.estimate(record['estimate_id'] as int);
        if (!mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (context) => Scaffold(
              appBar: steelAppBar(
                context,
                'Saved estimate · R${record['version']}',
              ),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  card(
                    CostSummary(
                      decode(estimate['cost']),
                      quotedAmount: record['amount'] as int,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } catch (failure) {
        if (mounted)
          notify(context, failureMessage(failure), tone: AppModalTone.error);
      }
    }
  }

  Widget savedRecordRow(RecordRow row, {Future<void> Function()? onRefresh}) {
    final palette = SteelPalette.of(context);
    final kind = input(row, 'kind');
    final version = row['version'] as int;
    final versionLabel = switch (kind) {
      'saved' => '${version == 0 ? 'Original' : 'R$version'} · Saved',
      'previous' => '${version == 0 ? 'Original' : 'R$version'} · Previous',
      'draft' => 'V$version · Draft',
      _ => 'V$version · Previous draft',
    };
    final updated = DateTime.tryParse(input(row, 'quotation_date'))?.toLocal();
    final recordKey = (kind, row['record_id'] as int, version);
    final selected = selectedQuotationRecord == recordKey;
    return Material(
      color: selected ? palette.selected : palette.panel,
      child: InkWell(
        key: ValueKey('saved-record-$kind-${row['record_id']}-$version'),
        onTap: () async {
          setState(() => selectedQuotationRecord = recordKey);
          await openSavedRecord(row);
          await onRefresh?.call();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 108),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      input(row, 'name'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 3,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        row['amount'] == null
                            ? '—'
                            : peso(row['amount'] as int),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                versionLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: kind == 'saved' ? palette.amberInk : palette.secondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 13,
                    color: palette.secondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      updated == null
                          ? '—'
                          : DateFormat('MMM d, y · h:mm a').format(updated),
                      style: TextStyle(fontSize: 12, color: palette.secondary),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: palette.secondary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> viewAllSavedRecords() async {
    final customer = quotationCustomerFilter;
    final project = projectFilter;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (pageContext, change) {
            final rows = filteredSavedRecords(
              customerId: customer,
              projectId: project,
            );
            return Scaffold(
              appBar: steelAppBar(pageContext, 'Saved records'),
              body: rows.isEmpty
                  ? const Center(child: Text('No saved records.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: rows.length,
                      itemBuilder: (_, index) => savedRecordRow(
                        rows[index],
                        onRefresh: () async {
                          if (pageContext.mounted) change(() {});
                        },
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> records() {
    final palette = SteelPalette.of(context);
    final availableProjects = projects
        .where(
          (row) =>
              quotationCustomerFilter == null ||
              row['customer_id'] == quotationCustomerFilter,
        )
        .toList();
    final rows = filteredSavedRecords(
      customerId: quotationCustomerFilter,
      projectId: projectFilter,
    );
    final canCreate = recordsReady && availableProjects.isNotEmpty;
    final customer = select<int>(
      'Customer',
      quotationCustomerFilter ?? 0,
      {
        0: 'All customers',
        for (final row in customers) row['id'] as int: input(row, 'name'),
        for (final row in projects)
          if (!customers.any(
            (customer) => customer['id'] == row['customer_id'],
          ))
            row['customer_id'] as int: input(row, 'customer'),
      },
      (id) => setState(() {
        quotationCustomerFilter = id == 0 ? null : id;
        projectFilter = id == 0
            ? null
            : projects
                      .where((row) => row['customer_id'] == id)
                      .firstOrNull?['id']
                  as int?;
      }),
      compact: true,
      showLabel: false,
    );
    final project = select<int>(
      'Project',
      availableProjects.any((row) => row['id'] == projectFilter)
          ? projectFilter!
          : 0,
      {
        0: availableProjects.isEmpty ? 'No projects' : 'All projects',
        for (final row in availableProjects)
          row['id'] as int: input(row, 'name'),
      },
      (id) => setState(() => projectFilter = id == 0 ? null : id),
      compact: true,
      showLabel: false,
      enabled: availableProjects.isNotEmpty,
    );
    Widget labeled(String text, Widget field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text, style: TextStyle(fontSize: 12, color: palette.secondary)),
        const SizedBox(height: 4),
        field,
      ],
    );
    return [
      card(
        LayoutBuilder(
          builder: (context, constraints) {
            final customerField = labeled('Customer', customer);
            final projectField = labeled('Project', project);
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(280)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  customerField,
                  const SizedBox(height: 8),
                  projectField,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: customerField),
                const SizedBox(width: 8),
                Expanded(child: projectField),
              ],
            );
          },
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              'Saved records',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          FilledButton(
            onPressed: canCreate
                ? () => edit(
                    project:
                        projectFilter ?? availableProjects.first['id'] as int,
                  )
                : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            child: const Text('+ New quotation'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Card(
        elevation: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              color: palette.total,
              child: const Row(
                children: [
                  Expanded(
                    child: Text(
                      'Quotation / Version',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  Text('Amount', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  availableProjects.isEmpty
                      ? 'No projects for this customer. Add a project from Projects.'
                      : 'No saved records for this selection.',
                ),
              )
            else
              ContentSizedRecordList(
                listKey: PageStorageKey<Object>((
                  'saved-records',
                  quotationCustomerFilter,
                  projectFilter,
                )),
                itemCount: rows.length,
                itemBuilder: (_, index) => savedRecordRow(rows[index]),
              ),
          ],
        ),
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              '${rows.length} / ${rows.length} records',
              style: TextStyle(fontSize: 12, color: palette.secondary),
            ),
          ),
          TextButton(
            onPressed: rows.isEmpty ? null : viewAllSavedRecords,
            child: const Text('View All'),
          ),
        ],
      ),
    ];
  }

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

  void chooseMaterialPrice(String code, {bool reveal = false}) {
    final selected = materials.where((row) => row['code'] == code).firstOrNull;
    setState(() {
      materialPriceCode = selected == null ? null : code;
      materialPriceError = null;
      materialPriceController.text = selected?['price'] == null
          ? ''
          : ((selected!['price'] as int) / 100).toStringAsFixed(2);
    });
    if (reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = materialPriceFormKey.currentContext;
        if (target != null)
          Scrollable.ensureVisible(
            target,
            alignment: 0,
            duration: const Duration(milliseconds: 180),
          );
      });
    }
  }

  Future<void> saveMaterialPrice() async {
    final code = materialPriceCode;
    if (savingMaterialPrice || code == null) return;
    final value = materialPriceController.text;
    setState(() {
      savingMaterialPrice = true;
      materialPriceError = null;
    });
    try {
      await store.setPrice(code, value);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      await reload();
      if (mounted)
        notify(context, 'Material price saved.', tone: AppModalTone.success);
    } catch (failure) {
      if (mounted) {
        if (failure is RuleError) {
          setState(() => materialPriceError = failure.message);
        } else {
          notify(context, failureMessage(failure), tone: AppModalTone.error);
        }
      }
    } finally {
      if (mounted) setState(() => savingMaterialPrice = false);
    }
  }

  Widget updateMaterialPrice(List<RecordRow> sorted) {
    final palette = SteelPalette.of(context);
    final enabled = recordsReady && !savingMaterialPrice;
    final labelStyle = TextStyle(fontSize: 12, color: palette.secondary);
    Widget labeled(String label, Widget field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: labelStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        field,
      ],
    );
    final picker = labeled(
      'Material',
      select<String>(
        'Material',
        materialPriceCode ?? '',
        {
          '': 'Select material',
          for (final row in sorted) input(row, 'code'): input(row, 'name'),
        },
        (code) => chooseMaterialPrice(code),
        compact: true,
        showLabel: false,
        enabled: enabled && sorted.isNotEmpty,
      ),
    );
    final price = labeled(
      'Unit price',
      SizedBox(
        key: const ValueKey('material-price-control'),
        height: controlHeight(context),
        child: TextField(
          key: const ValueKey('material-unit-price'),
          controller: materialPriceController,
          enabled: enabled && materialPriceCode != null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 14),
          onChanged: (_) {
            if (materialPriceError != null)
              setState(() => materialPriceError = null);
          },
          onSubmitted: (_) {
            if (enabled && materialPriceCode != null) saveMaterialPrice();
          },
          decoration: controlDecoration(prefixText: '₱ ', hint: '0.00'),
        ),
      ),
    );
    final save = SizedBox(
      width: 64 * (MediaQuery.textScalerOf(context).scale(14) / 14),
      child: labeled(
        ' ',
        FilledButton(
          key: const ValueKey('save-material-price'),
          onPressed: enabled && materialPriceCode != null
              ? saveMaterialPrice
              : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            fixedSize: Size.fromHeight(controlHeight(context)),
          ),
          child: Text(savingMaterialPrice ? '…' : 'Save'),
        ),
      ),
    );
    return KeyedSubtree(
      key: materialPriceFormKey,
      child: card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.bar_chart_outlined, size: 18, color: palette.focus),
                const SizedBox(width: 8),
                Text(
                  'Update price',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(280)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      picker,
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: price),
                          const SizedBox(width: 8),
                          save,
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: picker),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: price),
                    const SizedBox(width: 8),
                    save,
                  ],
                );
              },
            ),
            if (materialPriceError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  materialPriceError!,
                  style: TextStyle(color: palette.error, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> catalog() {
    final palette = SteelPalette.of(context);
    final sorted = List<RecordRow>.of(materials)
      ..sort(
        (a, b) => input(
          a,
          'name',
        ).toLowerCase().compareTo(input(b, 'name').toLowerCase()),
      );
    final categoryCodes =
        sorted.map((row) => input(row, 'category')).toSet().toList()..sort();
    final visible = sorted
        .where(
          (row) =>
              (materialCategory == null ||
                  row['category'] == materialCategory) &&
              matches(row, ['name', 'code', 'category', 'unit']),
        )
        .toList();
    final tableStyle = TextStyle(fontSize: 12, color: palette.secondary);
    return [
      updateMaterialPrice(sorted),
      Row(
        children: [
          Expanded(
            child: Text(
              'Material catalog',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          FilledButton(
            onPressed: recordsReady ? () => material() : null,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            child: const Text('+ Add material'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final categories = select<String>(
            'Category',
            materialCategory ?? '',
            {
              '': 'All categories',
              for (final code in categoryCodes)
                code: materialCategoryLabel(code),
            },
            (code) =>
                setState(() => materialCategory = code.isEmpty ? null : code),
            compact: true,
            showLabel: false,
          );
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(300)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [searchField(), categories, const SizedBox(height: 8)],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: searchField()),
                const SizedBox(width: 8),
                SizedBox(
                  width: (constraints.maxWidth * .4)
                      .clamp(148.0, 200.0)
                      .toDouble(),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: categories,
                  ),
                ),
              ],
            ),
          );
        },
      ),
      Card(
        elevation: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              color: palette.total,
              child: Row(
                children: [
                  Expanded(flex: 5, child: Text('Material', style: tableStyle)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Unit',
                      textAlign: TextAlign.center,
                      style: tableStyle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Unit price',
                      textAlign: TextAlign.end,
                      style: tableStyle,
                    ),
                  ),
                ],
              ),
            ),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No matching materials.'),
              ),
            for (final (index, row) in visible.indexed) ...[
              if (index > 0) const Divider(height: 1),
              Material(
                color: row['code'] == materialPriceCode
                    ? palette.selected
                    : Colors.transparent,
                child: InkWell(
                  key: ValueKey('material-${row['code']}'),
                  onTap: savingMaterialPrice
                      ? null
                      : () => chooseMaterialPrice(
                          input(row, 'code'),
                          reveal: true,
                        ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 76),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Tooltip(
                                  message:
                                      '${row['name']}${stockLength(row) == null ? '' : ' · Stock length: ${quantity(stockLength(row)!)} m'}',
                                  child: Text(
                                    input(row, 'name'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  input(row, 'code'),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: palette.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              input(row, 'unit'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.secondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: Text(
                              row['price'] == null
                                  ? '—'
                                  : peso(row['price'] as int),
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          '${visible.length} / ${materials.length} materials',
          style: tableStyle,
        ),
      ),
    ];
  }

  List<Widget> settings() => [
    SettingsContent(
      store: store,
      theme: widget.theme,
      onTheme: widget.onTheme,
      onRefresh: reload,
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
                if (tab == 1) projectActions(),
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
