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
      if (mounted)
        notify(context, failureMessage(failure), tone: AppModalTone.error);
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
      notify(context, 'Discount revision saved.', tone: AppModalTone.success);
    }
  }

  Future<void> feedback(RecordRow quote) async {
    final current = input(quote, 'status');
    var selection = statuses.contains(current) ? current : statuses.first;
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
            if (status != revisedStatus || current == revisedStatus)
              status: status,
        }, (value) => change(() => selection = value)),
      ),
    );
    if (saved == true && mounted) {
      refresh();
      notify(context, 'Feedback saved.', tone: AppModalTone.success);
    }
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
      if (saved != null && mounted) {
        refresh();
        notify(context, 'Revision saved.', tone: AppModalTone.success);
      }
    } catch (failure) {
      if (mounted)
        notify(context, failureMessage(failure), tone: AppModalTone.error);
    }
  }

  Future<(Uint8List, String)> pdfDocument(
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
    return (bytes, 'Joss-Steel-Q${quote['id']}-R$revision.pdf');
  }

  Future<void> exportPdf(
    RecordRow quote,
    String date, {
    required bool share,
  }) async {
    if (documentBusy) return;
    setState(() => documentBusy = true);
    try {
      final (bytes, file) = await pdfDocument(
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
          tone: AppModalTone.error,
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
      final (bytes, file) = await pdfDocument(
        quote,
        estimateId,
        revision,
        amount,
        date,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              _QuotationPdfPage(bytes: bytes, file: file, revision: revision),
        ),
      );
    } catch (failure) {
      if (mounted)
        notify(context, failureMessage(failure), tone: AppModalTone.error);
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
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.navy,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.payments_outlined,
                        color: SteelPalette.navigationAccent,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Current quotation amount',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: SteelPalette.navigationSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        peso(current),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 28,
                          color: SteelPalette.onNavigation,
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        onPressed: documentBusy ? null : () => feedback(quote),
                        child: const Text('Customer feedback'),
                      ),
                      TextButton(
                        onPressed: documentBusy || current <= 0
                            ? null
                            : () => discount(quote),
                        child: const Text('Apply discount'),
                      ),
                    ],
                  ),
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
  });

  final Uint8List bytes;
  final String file;
  final int revision;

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
          tone: AppModalTone.error,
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
          Expanded(
            child: PdfPreview(
              build: (_) => widget.bytes,
              pdfFileName: widget.file,
              initialPageFormat: PdfPageFormat.a4,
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
                    style: OutlinedButton.styleFrom(
                      minimumSize: appControlMinSize,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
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
                  style: FilledButton.styleFrom(
                    minimumSize: appControlMinSize,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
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
  final business = quote['business'] as RecordRow? ?? defaultBusinessProfile;
  final document = pdf.Document(
    title: input(quote, 'name'),
    author: input(business, 'name'),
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
  final allocated = panelPrices(cost, amount);
  // Older single-panel estimates predate saved panel weights. Their complete
  // saved quotation amount belongs to that one panel; do not recalculate it.
  final prices = allocated.isEmpty && measurements.length == 1
      ? [amount]
      : allocated;
  if (measurements.length != prices.length ||
      prices.fold<int>(0, (sum, price) => sum + price) != amount) {
    throw const RuleError(
      'The saved panel prices must match the quotation total.',
    );
  }
  const width = 511.28;
  const descriptionWidth = width - 306;
  final ink = PdfColor.fromInt(0xff1e293b);
  final muted = PdfColor.fromInt(0xff536275);
  final navy = PdfColor.fromInt(0xff1a365d);
  final rule = PdfColor.fromInt(0xffaeb9c7);
  final tableFill = PdfColor.fromInt(0xffd8e4bc);
  final totalFill = PdfColor.fromInt(0xfffdeed8);
  final termsFill = PdfColor.fromInt(0xfffff7d8);
  final side = pdf.BorderSide(color: rule, width: .6);
  final border = pdf.TableBorder.all(color: rule, width: .6);
  final strong = pdf.TextStyle(fontWeight: pdf.FontWeight.bold);
  final small = pdf.TextStyle(fontSize: 8.5, color: muted);

  pdf.Widget textCell(
    String text, {
    bool bold = false,
    bool center = false,
    double padding = 8,
  }) => pdf.Padding(
    padding: pdf.EdgeInsets.all(padding),
    child: pdf.Text(
      text,
      textAlign: center ? pdf.TextAlign.center : pdf.TextAlign.left,
      style: bold ? strong : null,
    ),
  );
  pdf.Widget framed(pdf.Widget child, {PdfColor? color, double? height}) =>
      pdf.Container(
        height: height,
        width: width,
        alignment: pdf.Alignment.center,
        decoration: pdf.BoxDecoration(
          color: color,
          border: pdf.Border.all(color: rule, width: .6),
        ),
        child: child,
      );
  pdf.TableRow infoRow(
    String label,
    String value,
    String rightLabel,
    String rightValue,
  ) => pdf.TableRow(
    verticalAlignment: pdf.TableCellVerticalAlignment.top,
    children: [
      pdf.Padding(
        padding: const pdf.EdgeInsets.fromLTRB(5, 7, 0, 7),
        child: pdf.Text(label, style: small),
      ),
      pdf.Padding(
        padding: const pdf.EdgeInsets.fromLTRB(0, 7, 12, 7),
        child: pdf.Text(value),
      ),
      pdf.Padding(
        padding: const pdf.EdgeInsets.fromLTRB(0, 7, 3, 7),
        child: pdf.Text(rightLabel, style: small),
      ),
      pdf.Padding(
        padding: const pdf.EdgeInsets.fromLTRB(0, 7, 5, 7),
        child: pdf.Text(rightValue),
      ),
    ],
  );
  String panelDescription(int index) {
    final measurement = measurements[index].replaceFirst(
      RegExp(r'^Panel \d+ · '),
      '',
    );
    return '${measurements.length == 1 ? '1 panel manual roll up door' : 'Panel ${index + 1}'}\n$measurement';
  }

  final body = pdf.DefaultTextStyle(
    style: pdf.TextStyle(fontSize: 9.5, color: ink, lineSpacing: 3),
    child: pdf.SizedBox(
      width: width,
      child: pdf.Column(
        mainAxisSize: pdf.MainAxisSize.min,
        crossAxisAlignment: pdf.CrossAxisAlignment.stretch,
        children: [
          framed(
            pdf.Padding(
              padding: const pdf.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 9,
              ),
              child: pdf.Row(
                children: [
                  pdf.Container(
                    width: 65,
                    height: 48,
                    color: PdfColors.white,
                    child: pdf.Image(logo, fit: pdf.BoxFit.contain),
                  ),
                  pdf.SizedBox(width: 20),
                  pdf.Expanded(
                    child: pdf.FittedBox(
                      fit: pdf.BoxFit.scaleDown,
                      child: pdf.Column(
                        mainAxisSize: pdf.MainAxisSize.min,
                        children: [
                          pdf.Text(
                            input(business, 'name'),
                            style: pdf.TextStyle(
                              fontSize: 22,
                              fontWeight: pdf.FontWeight.bold,
                              color: PdfColors.white,
                              lineSpacing: 0,
                            ),
                          ),
                          pdf.SizedBox(height: 4),
                          pdf.Text(
                            'FABRICATION SERVICES',
                            style: pdf.TextStyle(
                              fontSize: 16,
                              fontWeight: pdf.FontWeight.bold,
                              color: PdfColors.white,
                              lineSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            color: navy,
            height: 66,
          ),
          framed(
            pdf.Text(
              'Roll up Door  |  Steel Doors  |  Steel windows',
              style: small,
            ),
            height: 25,
          ),
          if ([
            'address',
            'phone',
            'email',
          ].any((key) => input(business, key).isNotEmpty))
            framed(
              pdf.Padding(
                padding: const pdf.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: pdf.Text(
                  [
                    for (final key in ['address', 'phone', 'email'])
                      if (input(business, key).isNotEmpty) input(business, key),
                  ].join(' | '),
                  textAlign: pdf.TextAlign.center,
                  style: small,
                ),
              ),
            ),
          framed(
            pdf.Text(
              sample ? 'SAMPLE SALES QUOTATION' : 'SALES QUOTATION',
              style: pdf.TextStyle(
                fontSize: 16,
                fontWeight: pdf.FontWeight.bold,
              ),
            ),
            height: 29,
          ),
          pdf.Table(
            border: pdf.TableBorder(
              left: side,
              right: side,
              bottom: side,
              horizontalInside: side,
            ),
            columnWidths: const {
              0: pdf.FixedColumnWidth(70),
              1: pdf.FixedColumnWidth(210),
              2: pdf.FixedColumnWidth(76),
              3: pdf.FixedColumnWidth(width - 356),
            },
            children: [
              infoRow(
                'NAME',
                input(quote, 'customer'),
                'DATE',
                dated == null ? '' : formatDate.format(dated),
              ),
              infoRow(
                'CONTACT',
                [
                  input(quote, 'phone'),
                  input(quote, 'email'),
                ].where((s) => s.trim().isNotEmpty).join(' / '),
                'PROJECT',
                input(quote, 'project_name'),
              ),
              infoRow(
                'ADDRESS',
                input(quote, 'address'),
                'VALID UNTIL',
                dated == null
                    ? ''
                    : formatDate.format(
                        DateTime(dated.year, dated.month, dated.day + 7),
                      ),
              ),
              infoRow(
                'COMPANY',
                input(quote, 'company'),
                'CONTROL NO.',
                control,
              ),
            ],
          ),
          pdf.SizedBox(height: 14),
          framed(pdf.Text('Manual roll up door', style: strong), height: 26),
          pdf.Table(
            border: border,
            columnWidths: const {
              0: pdf.FixedColumnWidth(50),
              1: pdf.FixedColumnWidth(90),
              2: pdf.FixedColumnWidth(descriptionWidth),
              3: pdf.FixedColumnWidth(83),
              4: pdf.FixedColumnWidth(83),
            },
            defaultVerticalAlignment: pdf.TableCellVerticalAlignment.middle,
            children: [
              pdf.TableRow(
                decoration: pdf.BoxDecoration(color: tableFill),
                children: [
                  for (final heading in [
                    'QTY',
                    'UNIT',
                    "ITEM'S DESCRIPTION",
                    'UNIT PRICE\n(PHP)',
                    'AMOUNT\n(PHP)',
                  ])
                    pdf.SizedBox(
                      height: 34,
                      child: pdf.Center(
                        child: pdf.Text(
                          heading,
                          textAlign: pdf.TextAlign.center,
                          style: const pdf.TextStyle(fontSize: 8.5),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          pdf.Table(
            border: pdf.TableBorder(
              left: side,
              right: side,
              bottom: side,
              verticalInside: side,
            ),
            defaultVerticalAlignment: pdf.TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: pdf.FixedColumnWidth(50),
              1: pdf.FixedColumnWidth(90),
              2: pdf.FixedColumnWidth(descriptionWidth + 83),
              3: pdf.FixedColumnWidth(83),
            },
            children: [
              pdf.TableRow(
                children: [
                  textCell('1', center: true),
                  textCell('SET', center: true),
                  pdf.ConstrainedBox(
                    constraints: const pdf.BoxConstraints(minHeight: 70),
                    child: pdf.Table(
                      border: pdf.TableBorder(verticalInside: side),
                      defaultVerticalAlignment:
                          pdf.TableCellVerticalAlignment.middle,
                      columnWidths: const {
                        0: pdf.FixedColumnWidth(descriptionWidth),
                        1: pdf.FixedColumnWidth(83),
                      },
                      children: [
                        for (var i = 0; i < measurements.length; i++)
                          pdf.TableRow(
                            children: [
                              textCell(panelDescription(i), padding: 10),
                              textCell(
                                decimalMoney(prices[i]),
                                bold: true,
                                center: true,
                                padding: 10,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  textCell(decimalMoney(amount), bold: true, center: true),
                ],
              ),
            ],
          ),
          pdf.Align(
            alignment: pdf.Alignment.centerRight,
            child: pdf.SizedBox(
              width: 166,
              child: pdf.Table(
                border: border,
                columnWidths: const {
                  0: pdf.FixedColumnWidth(83),
                  1: pdf.FixedColumnWidth(83),
                },
                defaultVerticalAlignment: pdf.TableCellVerticalAlignment.middle,
                children: [
                  pdf.TableRow(
                    decoration: pdf.BoxDecoration(color: totalFill),
                    children: [
                      textCell('Total Amount', bold: true, center: true),
                      textCell(decimalMoney(amount), bold: true, center: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
          pdf.SizedBox(height: 22),
          pdf.Table(
            border: border,
            columnWidths: const {
              0: pdf.FixedColumnWidth(50),
              1: pdf.FixedColumnWidth(90),
              2: pdf.FixedColumnWidth(width - 140),
            },
            defaultVerticalAlignment: pdf.TableCellVerticalAlignment.middle,
            children: [
              pdf.TableRow(
                verticalAlignment: pdf.TableCellVerticalAlignment.full,
                children: [
                  pdf.SizedBox(),
                  pdf.Container(
                    color: termsFill,
                    child: textCell(
                      'Terms and Condition',
                      bold: true,
                      center: true,
                    ),
                  ),
                  pdf.Container(
                    color: termsFill,
                    child: textCell('Guarantee', bold: true, padding: 12),
                  ),
                ],
              ),
              pdf.TableRow(
                children: [
                  pdf.Text(
                    'Payments',
                    textAlign: pdf.TextAlign.center,
                    style: const pdf.TextStyle(fontSize: 8.5),
                  ),
                  textCell('50% Downpayment\n\n50% Full payment upon delivery'),
                  textCell(
                    'Price is subject to change w/o prior notice\n\nThis form is not a contract, please submit it to our office for confirmation, approval and contract',
                    padding: 12,
                  ),
                ],
              ),
            ],
          ),
          pdf.SizedBox(height: 44),
          pdf.Row(
            children: [
              pdf.Text('Prepared by:'),
              pdf.SizedBox(width: 6),
              pdf.Expanded(
                child: pdf.Container(
                  constraints: const pdf.BoxConstraints(minHeight: 12),
                  decoration: pdf.BoxDecoration(
                    border: pdf.Border(bottom: side),
                  ),
                  child: pdf.Text(
                    input(business, 'preparedBy'),
                    style: const pdf.TextStyle(lineSpacing: 0),
                  ),
                ),
              ),
              pdf.SizedBox(width: 46),
              pdf.Text('Checked by:'),
              pdf.SizedBox(width: 6),
              pdf.Expanded(
                child: pdf.Container(
                  height: 12,
                  decoration: pdf.BoxDecoration(
                    border: pdf.Border(bottom: side),
                  ),
                ),
              ),
            ],
          ),
          pdf.SizedBox(height: 8),
        ],
      ),
    ),
  );
  // DAD fits the complete form on one A4 page. Both preview and export receive
  // these exact bytes, including the selected historical revision and snapshot.
  document.addPage(
    pdf.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.fromLTRB(42, 42, 42, 21),
      build: (_) => pdf.Column(
        children: [
          pdf.Expanded(
            child: pdf.Align(
              alignment: pdf.Alignment.topCenter,
              child: pdf.FittedBox(
                fit: pdf.BoxFit.scaleDown,
                alignment: pdf.Alignment.topCenter,
                child: body,
              ),
            ),
          ),
          pdf.SizedBox(height: 8),
          pdf.Container(height: .6, color: rule),
          pdf.SizedBox(height: 7),
          pdf.Row(
            mainAxisAlignment: pdf.MainAxisAlignment.spaceBetween,
            children: [
              pdf.Text(
                '$control${revision > 0 ? ' - Revision $revision' : ''}',
                style: small,
              ),
              pdf.Text('Page 1 of 1', style: small),
            ],
          ),
        ],
      ),
    ),
  );
  return document.save();
}
