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
          builder: (_) => _QuotationPdfPage(
            bytes: bytes,
            file: file,
            revision: revision,
            legacyPrices: legacyPrices,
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
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: SteelPalette.of(context).secondary),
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

  Widget quotationActions(RecordRow quote, String date) {
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            onPressed: documentBusy
                ? null
                : () => previewPdf(
                    quote,
                    quote['estimate_id'] as int,
                    quote['revision'] as int,
                    quote['current'] as int,
                    date,
                  ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            ),
            child: Text(documentBusy ? 'Preparing PDF…' : 'Preview PDF'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: documentBusy ? null : () => revise(quote),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            ),
            child: const Text('Revise'),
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
            quotationActions(quote, date),
            const SizedBox(height: 12),
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current quotation amount',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.secondary,
                    ),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        peso(current),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      QuotationStatusButton(
                        store: store,
                        quote: quote,
                        onChanged: () async {
                          refresh();
                          await data;
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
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
                  const SizedBox(height: 8),
                  if (input(quote, 'project_name').isNotEmpty)
                    infoRow(
                      Icons.folder_outlined,
                      input(quote, 'project_name'),
                    ),
                  if (input(quote, 'customer').isNotEmpty ||
                      input(quote, 'company').isNotEmpty)
                    infoRow(
                      Icons.person_outline,
                      [
                        input(quote, 'customer'),
                        input(quote, 'company'),
                      ].where((value) => value.isNotEmpty).join(' · '),
                    ),
                  if (input(quote, 'address').isNotEmpty)
                    infoRow(
                      Icons.location_on_outlined,
                      input(quote, 'address'),
                    ),
                  if (input(quote, 'phone').isNotEmpty ||
                      input(quote, 'email').isNotEmpty)
                    infoRow(
                      Icons.contact_phone_outlined,
                      [
                        input(quote, 'phone'),
                        input(quote, 'email'),
                      ].where((value) => value.isNotEmpty).join(' · '),
                    ),
                  if (input(quote, 'remarks').isNotEmpty &&
                      !statuses.contains(input(quote, 'remarks'))) ...[
                    const SizedBox(height: 4),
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
                showTotal: false,
              ),
            ),
            card(
              MaterialBreakdown(
                savedCost,
                sample: widget.sample,
                showStockPlans: false,
              ),
            ),
            card(
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Quotation total',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Amount(
                      current,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

String dateLabel(String utc) =>
    DateFormat('MMM d, y · h:mm a').format(DateTime.parse(utc).toLocal());

class _QuotationPdfPage extends StatefulWidget {
  const _QuotationPdfPage({
    required this.bytes,
    required this.file,
    required this.revision,
    required this.legacyPrices,
  });

  final Uint8List bytes;
  final String file;
  final int revision;
  final bool legacyPrices;

  @override
  State<_QuotationPdfPage> createState() => _QuotationPdfPageState();
}

class _QuotationPdfPageState extends State<_QuotationPdfPage> {
  bool busy = false;

  Future<void> export({required bool share, Rect? bounds}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (share) {
        await Printing.sharePdf(
          bytes: widget.bytes,
          filename: widget.file,
          bounds: bounds,
        );
      } else {
        await Printing.layoutPdf(
          name: widget.file,
          onLayout: (_) async => widget.bytes,
        );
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
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('PDF preview · R${widget.revision}')),
      body: Column(
        children: [
          if (widget.legacyPrices)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Historical PDF · Unverified prices',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: palette.amberInk),
              ),
            ),
          Expanded(
            child: PdfPreview(
              build: (_) => widget.bytes,
              pdfFileName: widget.file,
              useActions: false,
              allowPrinting: false,
              allowSharing: false,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
              maxPageWidth: 840,
              scrollViewDecoration: BoxDecoration(color: palette.inset),
              pdfPreviewPageDecoration: const BoxDecoration(
                color: Colors.white,
              ),
              previewPageMargin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              padding: const EdgeInsets.only(bottom: 12),
              onError: (_, _) => const Center(
                child: Text('The PDF preview could not be displayed.'),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.panel,
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final share = Builder(
                  builder: (buttonContext) => OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () {
                            final anchor = buttonContext.findRenderObject();
                            export(
                              share: true,
                              bounds: anchor is RenderBox
                                  ? anchor.localToGlobal(Offset.zero) &
                                        anchor.size
                                  : null,
                            );
                          },
                    icon: const Icon(Icons.share_outlined, size: 20),
                    label: const Text('Share PDF'),
                  ),
                );
                final save = FilledButton.icon(
                  onPressed: busy ? null : () => export(share: false),
                  icon: const Icon(Icons.print_outlined, size: 20),
                  label: const Text('Print / Save'),
                );
                final textScale =
                    MediaQuery.textScalerOf(context).scale(14) / 14;
                if (constraints.maxWidth < 320 * textScale) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [share, const SizedBox(height: 12), save],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: share),
                      const SizedBox(width: 12),
                      Expanded(child: save),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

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
