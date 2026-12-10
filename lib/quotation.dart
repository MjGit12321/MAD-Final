import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:printing/printing.dart';

import 'costing.dart';
import 'editor.dart';
import 'store.dart';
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
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Saved estimate · R$revision')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final size in cost['measurements'] as List)
                        Text(size as String),
                      Text('Quoted amount for this revision  ${peso(amount)}'),
                    ],
                  ),
                ),
                card(CostSummary(cost)),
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
    var selection = input(quote, 'status');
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
          for (final status in statuses) status: status,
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
          ),
        ),
      );
      if (saved != null && mounted) refresh();
    } catch (failure) {
      if (mounted) notify(context, failureMessage(failure));
    }
  }

  Future<void> previewPdf(
    RecordRow quote,
    int estimateId,
    int revision,
    int amount,
    String date,
  ) async {
    try {
      final estimate = await store.estimate(estimateId);
      final bytes = await createPdf(
        quote,
        decode(estimate['cost']),
        revision,
        amount,
        date,
        sample: widget.sample,
      );
      if (!mounted) return;
      final file = 'Joss-Steel-Q${quote['id']}-R$revision.pdf';
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Quotation PDF · R$revision')),
            body: PdfPreview(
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
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Quotation'),
      actions: [
        IconButton(
          onPressed: refresh,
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
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    input(quote, 'name'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    [
                      quote['customer'],
                      quote['company'],
                      quote['address'],
                    ].where((item) => item != '').join(' · '),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${quote['status']} · Revision ${quote['revision']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('Original  ${peso(quote['original'] as int)}'),
                  Text(
                    'Current  ${peso(quote['current'] as int)}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (input(quote, 'remarks').isNotEmpty)
                    Text(input(quote, 'remarks')),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Preview PDF'),
                  onPressed: () => previewPdf(
                    quote,
                    quote['estimate_id'] as int,
                    quote['revision'] as int,
                    quote['current'] as int,
                    history.isEmpty
                        ? originalDate
                        : input(history.first, 'created'),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => feedback(quote),
                  child: const Text('Customer feedback'),
                ),
                OutlinedButton(
                  onPressed: () => discount(quote),
                  child: const Text('Apply discount'),
                ),
                OutlinedButton(
                  onPressed: () => revise(quote),
                  child: const Text('Revise estimate'),
                ),
              ],
            ),
            heading(context, 'Revision history'),
            Card(
              child: ListTile(
                title: const Text('R0 · Original quotation'),
                onTap: () => viewVersion(
                  quote['original_estimate_id'] as int,
                  0,
                  quote['original'] as int,
                ),
                trailing: TextButton(
                  onPressed: () => previewPdf(
                    quote,
                    quote['original_estimate_id'] as int,
                    0,
                    quote['original'] as int,
                    originalDate,
                  ),
                  child: const Text('PDF'),
                ),
              ),
            ),
            for (final revision in history.reversed)
              Card(
                child: ListTile(
                  onTap: () => viewVersion(
                    revision['estimate_id'] as int,
                    revision['number'] as int,
                    revision['amount'] as int,
                  ),
                  title: Text('R${revision['number']} · ${revision['kind']}'),
                  subtitle: Text(
                    '${peso(revision['previous'] as int)} → ${peso(revision['amount'] as int)}\n'
                    '${dateLabel(input(revision, 'created'))}\n${revision['reason']}',
                  ),
                  isThreeLine: true,
                  trailing: TextButton(
                    onPressed: () => previewPdf(
                      quote,
                      revision['estimate_id'] as int,
                      revision['number'] as int,
                      revision['amount'] as int,
                      input(revision, 'created'),
                    ),
                    child: const Text('PDF'),
                  ),
                ),
              ),
            heading(context, 'Saved estimate'),
            card(CostSummary(decode(quote['cost']))),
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
  final document = pdf.Document(
    theme: pdf.ThemeData.withFont(
      base: pdf.Font.ttf(regular),
      bold: pdf.Font.ttf(bold),
    ),
  );
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pdf.EdgeInsets.all(44),
      build: (_) => [
        pdf.Text(
          'JOSS STEEL',
          style: pdf.TextStyle(
            fontSize: 24,
            fontWeight: pdf.FontWeight.bold,
            color: PdfColor.fromInt(0xff172230),
          ),
        ),
        pdf.Text(
          'FABRICATION SERVICES',
          style: pdf.TextStyle(color: PdfColor.fromInt(0xff8c4a0a)),
        ),
        pdf.Divider(),
        pdf.SizedBox(height: 12),
        pdf.Text(
          sample ? 'SAMPLE QUOTATION' : 'QUOTATION',
          style: pdf.TextStyle(fontSize: 17, fontWeight: pdf.FontWeight.bold),
        ),
        pdf.Text('${quote['name']}  ·  Revision $revision'),
        if (date.isNotEmpty) pdf.Text('Date  ${dateLabel(date)}'),
        pdf.SizedBox(height: 18),
        for (final item in [
          ('customer', 'Customer'),
          ('company', 'Company'),
          ('address', 'Address'),
          ('project_name', 'Project'),
        ])
          if (input(quote, item.$1).isNotEmpty)
            pdf.Padding(
              padding: const pdf.EdgeInsets.only(bottom: 4),
              child: pdf.Text('${item.$2}  ${quote[item.$1]}'),
            ),
        pdf.SizedBox(height: 16),
        pdf.Text(
          'Manual roll-up door',
          style: pdf.TextStyle(fontWeight: pdf.FontWeight.bold),
        ),
        for (final measurement in cost['measurements'] as List)
          pdf.Text(measurement as String),
        pdf.Divider(),
        pdf.Align(
          alignment: pdf.Alignment.centerRight,
          child: pdf.Text(
            'Total  PHP ${decimalMoney(amount)}',
            style: pdf.TextStyle(fontSize: 18, fontWeight: pdf.FontWeight.bold),
          ),
        ),
      ],
    ),
  );
  return document.save();
}
