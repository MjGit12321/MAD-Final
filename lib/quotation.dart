import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:printing/printing.dart';

import 'costing.dart';
import 'editor.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class QuoteDetails extends StatefulWidget {
  const QuoteDetails({
    super.key,
    required this.store,
    required this.id,
    required this.projects,
    required this.sample,
  });
  final SteelStore store;
  final int id;
  final List<RecordRow> projects;
  final bool sample;

  @override
  State<QuoteDetails> createState() => _QuoteDetailsState();
}

class _QuoteDetailsState extends State<QuoteDetails> {
  late Future<(RecordRow, List<RecordRow>)> data = load();
  SteelStore get store => widget.store;
  bool documentBusy = false;

  Future<(RecordRow, List<RecordRow>)> load() async {
    final quote = (await store.quotations()).firstWhere(
      (row) => row['id'] == widget.id,
    );
    return (quote, await store.history(widget.id));
  }

  void refresh() => setState(() => data = load());

  Future<void> viewVersion(int estimateId, int revision, int amount) async {
    try {
      final estimate = await store.estimate(estimateId);
      final cost = decode(estimate['cost']);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: steelAppBar(context, 'Saved estimate · R$revision'),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final size in cost['measurements'] as List)
                        Text(size as String),
                    ],
                  ),
                ),
                card(
                  CostSummary(
                    cost,
                    quotedAmount: amount,
                    sample: widget.sample,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (failure) {
      if (mounted) notify(context, failureMessage(failure));
    }
  }

  Future<void> discount(RecordRow quote) async {
    final details = await entryDialog<(String, String, int)>(
      context,
      'Customer discount',
      const [
        FieldSpec('Discount (₱)', numeric: true),
        FieldSpec('Revision reason'),
      ],
      (values) async => (
        values[0],
        values[1],
        store.previewDiscount(quote, values[0], values[1]),
      ),
      action: 'Preview discount',
      header: Text('Current total  ${peso(quote['current'] as int)}'),
    );
    if (details == null || !mounted) return;
    final saved = await entryDialog<bool>(
      context,
      'Confirm discount',
      const [],
      (_) async {
        await store.discount(quote, details.$1, details.$2);
        return true;
      },
      header: Text(
        '${peso(quote['current'] as int)} → ${peso(details.$3)}\n${details.$2}',
      ),
      action: 'Save discount',
    );
    if (saved == true && mounted) {
      refresh();
      notify(context, 'Discount revision saved.');
    }
  }

  Future<void> feedback(RecordRow quote) async {
    final current = input(quote, 'status');
    var selection = current == revisedStatus ? statuses.first : current;
    final saved = await entryDialog<bool>(
      context,
      'Record customer feedback',
      [FieldSpec('Remarks (optional)', initial: input(quote, 'remarks'))],
      (values) async {
        await store.feedback(quote, selection, values[0]);
        return true;
      },
      header: StatefulBuilder(
        builder: (_, change) => select('Status', selection, {
          for (final status in statuses)
            if (status != revisedStatus) status: status,
        }, (value) => change(() => selection = value)),
      ),
    );
    if (saved == true && mounted) refresh();
  }

  Future<void> revise(RecordRow quote) async {
    try {
      final catalog = await store.materials();
      if (!mounted) return;
      final saved = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => QuoteEditor(
            store: store,
            projects: widget.projects,
            catalog: catalog,
            quote: quote,
            sample: widget.sample,
          ),
        ),
      );
      if (saved != null && mounted) refresh();
    } catch (failure) {
      if (mounted) notify(context, failureMessage(failure));
    }
  }

  Future<(Uint8List, String, bool)> pdfDocument(
    RecordRow quote,
    int estimateId,
    int revision,
    int amount,
    String date,
  ) async {
    final estimate = await store.estimate(estimateId);
    final cost = decode(estimate['cost']);
    final bytes = await createPdf(
      quotationDocument(quote, estimate),
      cost,
      revision,
      amount,
      date,
      sample: widget.sample,
    );
    return (
      bytes,
      'Joss-Steel-Q${quote['id']}-R$revision.pdf',
      store.unverifiedWorkPrices(cost).isNotEmpty,
    );
  }

  Future<void> exportPdf(
    RecordRow quote,
    String date, {
    required bool share,
  }) async {
    if (documentBusy) return;
    setState(() => documentBusy = true);
    try {
      final (bytes, file, _) = await pdfDocument(
        quote,
        quote['estimate_id'] as int,
        quote['revision'] as int,
        quote['current'] as int,
        date,
      );
      if (!mounted) return;
      if (share) {
        final anchor = context.findRenderObject();
        await Printing.sharePdf(
          bytes: bytes,
          filename: file,
          bounds: anchor is RenderBox
              ? anchor.localToGlobal(Offset.zero) & anchor.size
              : null,
        );
      } else {
        await Printing.layoutPdf(name: file, onLayout: (_) async => bytes);
      }
    } catch (_) {
      if (mounted) {
        notify(
          context,
          share
              ? 'The PDF could not be shared.'
              : 'The PDF could not be saved or printed.',
        );
      }
    } finally {
      if (mounted) setState(() => documentBusy = false);
    }
  }

  Future<void> previewPdf(
    RecordRow quote,
    int estimateId,
    int revision,
    int amount,
    String date,
  ) async {
    if (documentBusy) return;
    setState(() => documentBusy = true);
    try {
      final (bytes, file, legacyPrices) = await pdfDocument(
        quote,
        estimateId,
        revision,
        amount,
        date,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: steelAppBar(context, 'Quotation PDF · R$revision'),
            body: Column(
              children: [
                if (legacyPrices)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: RecordLabel(
                      'Historical PDF · Unverified prices',
                      tone: LabelTone.warning,
                    ),
                  ),
                Expanded(
                  child: PdfPreview(
                    build: (_) => bytes,
                    pdfFileName: file,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    onError: (_, _) => const Center(
                      child: Text('The PDF preview could not be displayed.'),
                    ),
                    allowPrinting: false,
                    allowSharing: false,
                  ),
                ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Builder(
                  builder: (context) => Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Print / Save PDF'),
                        onPressed: () async {
                          try {
                            await Printing.layoutPdf(
                              name: file,
                              onLayout: (_) async => bytes,
                            );
                          } catch (_) {
                            if (context.mounted) {
                              notify(
                                context,
                                'The PDF could not be saved or printed.',
                              );
                            }
                          }
                        },
                      ),
                      FilledButton.icon(
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share PDF'),
                        onPressed: () async {
                          final anchor =
                              context.findRenderObject() as RenderBox?;
                          try {
                            await Printing.sharePdf(
                              bytes: bytes,
                              filename: file,
                              bounds: anchor == null
                                  ? null
                                  : anchor.localToGlobal(Offset.zero) &
                                        anchor.size,
                            );
                          } catch (_) {
                            if (context.mounted) {
                              notify(context, 'The PDF could not be shared.');
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } catch (failure) {
      if (mounted) notify(context, failureMessage(failure));
    } finally {
      if (mounted) setState(() => documentBusy = false);
    }
  }

  Widget revisionCard(
    RecordRow quote, {
    required String title,
    required int estimate,
    required int revision,
    required int amount,
    required String date,
    int? previous,
    String reason = '',
  }) => card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.history_outlined,
              size: 20,
              color: SteelPalette.of(context).totalInk,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        if (date.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            dateLabel(date),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: SteelPalette.of(context).secondary),
          ),
        ],
        const SizedBox(height: 8),
        if (previous != null) moneyRow(context, 'Previous amount', previous),
        moneyRow(
          context,
          previous == null ? 'Original amount' : 'New amount',
          amount,
        ),
        if (reason.isNotEmpty) ...[const SizedBox(height: 6), Text(reason)],
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            TextButton(
              onPressed: () => viewVersion(estimate, revision, amount),
              child: const Text('View breakdown'),
            ),
            TextButton.icon(
              onPressed: documentBusy
                  ? null
                  : () => previewPdf(quote, estimate, revision, amount, date),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('PDF'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget infoRow(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: SteelPalette.of(context).secondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: SteelPalette.of(context).secondary),
          ),
        ),
      ],
    ),
  );

  Widget quotationActions(RecordRow quote, String date, bool unverified) {
    final palette = SteelPalette.of(context);
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: documentBusy
              ? null
              : () => previewPdf(
                  quote,
                  quote['estimate_id'] as int,
                  quote['revision'] as int,
                  quote['current'] as int,
                  date,
                ),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text(documentBusy ? 'Preparing PDF…' : 'Preview PDF'),
        ),
        PopupMenuButton<String>(
          tooltip: 'Quotation actions',
          enabled: !documentBusy,
          onSelected: (action) => switch (action) {
            'print' => exportPdf(quote, date, share: false),
            'share' => exportPdf(quote, date, share: true),
            'discount' => discount(quote),
            'revise' => revise(quote),
            _ => feedback(quote),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: 'print',
              child: Text('Print / Save PDF'),
            ),
            const PopupMenuItem(value: 'share', child: Text('Share PDF')),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: 'feedback',
              child: Text('Customer feedback'),
            ),
            const PopupMenuItem(
              value: 'revise',
              child: Text('Revise estimate'),
            ),
            PopupMenuItem(
              value: 'discount',
              enabled: !unverified && (quote['current'] as int) > 0,
              child: const Text('Apply discount'),
            ),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: documentBusy ? palette.disabledFill : palette.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.controlBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.more_horiz,
                  size: 20,
                  color: documentBusy ? palette.disabledInk : palette.ink,
                ),
                const SizedBox(width: 8),
                Text(
                  'More',
                  style: TextStyle(
                    color: documentBusy ? palette.disabledInk : palette.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: steelAppBar(
      context,
      'Quotation',
      actions: [
        IconButton(
          onPressed: documentBusy ? null : refresh,
          tooltip: 'Refresh quotation',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<(RecordRow, List<RecordRow>)>(
      future: data,
      builder: (context, state) {
        if (state.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.hasError) {
          return Center(
            child: FilledButton(
              onPressed: refresh,
              child: const Text('Retry loading quotation'),
            ),
          );
        }
        final (quote, history) = state.data!;
        final originalDate = input(quote, 'original_date');
        final current = quote['current'] as int;
        final savedCost = decode(quote['cost']);
        final unverified = store.unverifiedWorkPrices(savedCost).isNotEmpty;
        final savedAmount = savedCost['quoted'] as int;
        final date = history.isEmpty
            ? originalDate
            : input(history.first, 'created');
        final palette = SteelPalette.of(context);
        final theme = Theme.of(context);
        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            quotationActions(quote, date, unverified),
            const SizedBox(height: 14),
            TotalPanel(
              'Current quotation amount',
              current,
              details: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      RecordLabel('R${quote['revision']}'),
                      RecordLabel.status(input(quote, 'status')),
                    ],
                  ),
                  if (originalDate.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Created ${dateLabel(originalDate)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: SteelPalette.navigationSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (unverified)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.selected,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.warmBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_outlined,
                          size: 20,
                          color: palette.amberInk,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Unverified saved prices',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: palette.amberInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(legacyPriceRecovery),
                    TextButton.icon(
                      onPressed: documentBusy ? null : () => revise(quote),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Revise estimate'),
                    ),
                  ],
                ),
              ),
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    input(quote, 'name'),
                    style: theme.textTheme.titleMedium?.copyWith(height: 1.3),
                  ),
                  const SizedBox(height: 12),
                  if (!input(quote, 'name').toLowerCase().contains(
                    input(quote, 'project_name').toLowerCase(),
                  ))
                    infoRow(
                      Icons.folder_outlined,
                      input(quote, 'project_name'),
                    ),
                  for (final (key, icon) in [
                    ('customer', Icons.person_outline),
                    ('company', Icons.business_outlined),
                    ('address', Icons.location_on_outlined),
                    ('phone', Icons.phone_outlined),
                    ('email', Icons.email_outlined),
                  ])
                    if (input(quote, key).isNotEmpty)
                      infoRow(icon, input(quote, key)),
                  const Divider(height: 20),
                  moneyRow(
                    context,
                    'Original amount',
                    quote['original'] as int,
                  ),
                  if (current != savedAmount) ...[
                    moneyRow(context, 'Saved estimate amount', savedAmount),
                    moneyRow(
                      context,
                      'Discounts since the saved estimate',
                      savedAmount - current,
                    ),
                  ],
                  if (input(quote, 'remarks').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      input(quote, 'remarks'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            heading(context, 'Revision history'),
            for (final revision in history)
              revisionCard(
                quote,
                title: 'R${revision['number']} · ${revision['kind']}',
                estimate: revision['estimate_id'] as int,
                revision: revision['number'] as int,
                amount: revision['amount'] as int,
                date: input(revision, 'created'),
                previous: revision['previous'] as int,
                reason: input(revision, 'reason'),
              ),
            revisionCard(
              quote,
              title: 'R0 · Original quotation',
              estimate: quote['original_estimate_id'] as int,
              revision: 0,
              amount: quote['original'] as int,
              date: originalDate,
            ),
            heading(context, 'Saved estimate'),
            card(
              CostSummary(
                savedCost,
                quotedAmount: current,
                sample: widget.sample,
                compact: true,
                showBreakdown: false,
              ),
            ),
            card(MaterialBreakdown(savedCost, sample: widget.sample)),
          ],
        );
      },
    ),
  );
}

String dateLabel(String utc) =>
    DateFormat('MMM d, y · h:mm a').format(DateTime.parse(utc).toLocal());

Future<Uint8List> createPdf(
  RecordRow quote,
  RecordRow cost,
  int revision,
  int amount,
  String date, {
  required bool sample,
}) async {
  final regular = await rootBundle.load('assets/roboto-regular.ttf');
  final bold = await rootBundle.load('assets/roboto-bold.ttf');
  final logoAsset = await rootBundle.load('assets/joss-logo.jpg');
  final logo = pdf.MemoryImage(
    logoAsset.buffer.asUint8List(
      logoAsset.offsetInBytes,
      logoAsset.lengthInBytes,
    ),
  );
  final document = pdf.Document(
    title: input(quote, 'name'),
    author: 'Joss Steel Fabrication Services',
    theme: pdf.ThemeData.withFont(
      base: pdf.Font.ttf(regular),
      bold: pdf.Font.ttf(bold),
    ),
  );
  final dated = DateTime.tryParse(date)?.toLocal();
  final originalDate =
      DateTime.tryParse(input(quote, 'original_date')) ?? dated;
  final formatDate = DateFormat('MMM dd, yyyy');
  final control =
      'Q-${originalDate?.year ?? '----'}-${input(quote, 'id').padLeft(3, '0')}';
  final measurements = (cost['measurements'] as List).cast<String>();
  final prices = panelPrices(cost, amount);
  final navy = PdfColor.fromInt(0xff172230);
  final rule = PdfColor.fromInt(0xffc8d3e0);
  final inset = PdfColor.fromInt(0xffe4edf8);
  final strong = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);

  pdf.Widget info(String label, String text) => pdf.Padding(
    padding: const pdf.EdgeInsets.only(bottom: 8, right: 12),
    child: pdf.Column(
      crossAxisAlignment: pdf.CrossAxisAlignment.start,
      children: [
        pdf.Text(label, style: strong),
        pdf.Text(text.isEmpty ? '-' : text),
      ],
    ),
  );

  pdf.Widget cell(String value, {bool header = false, bool end = false}) =>
      pdf.Padding(
        padding: const pdf.EdgeInsets.all(8),
        child: pdf.Text(
          value,
          textAlign: end ? pdf.TextAlign.right : pdf.TextAlign.left,
          style: header ? strong : null,
        ),
      );

  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(40),
      footer: (context) => pdf.Align(
        alignment: pdf.Alignment.centerRight,
        child: pdf.Text(
          '$control  ·  R$revision  ·  ${context.pageNumber} / ${context.pagesCount}',
          style: const pdf.TextStyle(fontSize: 9),
        ),
      ),
      build: (_) => [
        pdf.Container(
          color: navy,
          padding: const pdf.EdgeInsets.all(12),
          child: pdf.Row(
            children: [
              pdf.Container(
                color: PdfColors.white,
                width: 62,
                height: 48,
                child: pdf.Image(logo, fit: pdf.BoxFit.contain),
              ),
              pdf.SizedBox(width: 14),
              pdf.Expanded(
                child: pdf.Column(
                  crossAxisAlignment: pdf.CrossAxisAlignment.start,
                  children: [
                    pdf.Text(
                      'JOSS STEEL',
                      style: pdf.TextStyle(
                        fontSize: 23,
                        color: PdfColors.white,
                        fontWeight: pdf.FontWeight.bold,
                      ),
                    ),
                    pdf.Text(
                      'FABRICATION SERVICES',
                      style: const pdf.TextStyle(
                        color: PdfColors.white,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pdf.SizedBox(height: 16),
        pdf.Text(
          sample ? 'SAMPLE QUOTATION' : 'CUSTOMER QUOTATION',
          style: pdf.TextStyle(fontSize: 18, fontWeight: pdf.FontWeight.bold),
        ),
        pdf.SizedBox(height: 4),
        pdf.Text('${quote['name']}  ·  Revision $revision'),
        pdf.SizedBox(height: 16),
        pdf.Row(
          crossAxisAlignment: pdf.CrossAxisAlignment.start,
          children: [
            pdf.Expanded(
              flex: 3,
              child: pdf.Column(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  info('Customer', input(quote, 'customer')),
                  info('Project', input(quote, 'project_name')),
                  if (input(quote, 'company').isNotEmpty)
                    info('Company', input(quote, 'company')),
                  if (input(quote, 'address').isNotEmpty)
                    info('Installation address', input(quote, 'address')),
                ],
              ),
            ),
            pdf.Expanded(
              flex: 2,
              child: pdf.Column(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  info('Phone', input(quote, 'phone')),
                  if (input(quote, 'email').isNotEmpty)
                    info('Email', input(quote, 'email')),
                  info('Control number', control),
                  if (dated != null) ...[
                    info('Issued', formatDate.format(dated)),
                    info(
                      'Valid until',
                      formatDate.format(
                        DateTime(dated.year, dated.month, dated.day + 7),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        pdf.SizedBox(height: 12),
        pdf.Table(
          border: pdf.TableBorder.all(color: rule, width: .6),
          columnWidths: const {
            0: pdf.FixedColumnWidth(55),
            2: pdf.FixedColumnWidth(117),
          },
          children: [
            pdf.TableRow(
              repeat: true,
              decoration: pdf.BoxDecoration(color: inset),
              children: [
                cell('Qty / Unit', header: true),
                cell('Description', header: true),
                cell('Amount (PHP)', header: true, end: true),
              ],
            ),
            if (prices.length > 1)
              for (final (i, price) in prices.indexed)
                pdf.TableRow(
                  children: [
                    cell('1 set'),
                    cell('Manual roll-up door · ${measurements[i]}'),
                    cell(decimalMoney(price), end: true),
                  ],
                )
            else
              pdf.TableRow(
                children: [
                  cell('1 set'),
                  cell(['Manual roll-up door', ...measurements].join('\n')),
                  cell(decimalMoney(amount), end: true),
                ],
              ),
            pdf.TableRow(
              decoration: pdf.BoxDecoration(color: inset),
              children: [
                cell(''),
                cell('Total quotation amount', header: true, end: true),
                cell(decimalMoney(amount), header: true, end: true),
              ],
            ),
          ],
        ),
        pdf.Container(
          child: pdf.Column(
            crossAxisAlignment: pdf.CrossAxisAlignment.start,
            children: [
              pdf.SizedBox(height: 20),
              pdf.Text('Terms and conditions', style: strong),
              pdf.SizedBox(height: 6),
              pdf.Text('50% down payment and 50% upon delivery.'),
              pdf.SizedBox(height: 4),
              pdf.Text(
                'Prices are subject to change. This quotation is subject to office confirmation and approval.',
              ),
              pdf.SizedBox(height: 32),
              pdf.Row(
                children: [
                  pdf.Expanded(
                    child: pdf.Text('Prepared by  __________________'),
                  ),
                  pdf.Expanded(
                    child: pdf.Text('Checked by  __________________'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return document.save();
}
