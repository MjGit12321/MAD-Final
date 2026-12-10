import 'package:material_ui/material_ui.dart';

import 'costing.dart';

void notify(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

String failureMessage(Object error) => error is RuleError
    ? error.message
    : 'The operation could not be completed. Please try again.';

Widget heading(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 8),
  child: Text(text, style: Theme.of(context).textTheme.titleLarge),
);

Widget card(Widget child) => Card(
  child: Padding(padding: const EdgeInsets.all(16), child: child),
);

Widget select<T>(
  String label,
  T value,
  Map<T, String> choices,
  ValueChanged<T> onChanged,
) => DropdownButtonFormField<T>(
  key: ValueKey((label, value)),
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: label),
  items: [
    for (final entry in choices.entries)
      DropdownMenuItem(
        value: entry.key,
        child: Text(entry.value, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (value) {
    if (value != null) onChanged(value);
  },
);

class FieldSpec {
  const FieldSpec(
    this.label, {
    this.initial = '',
    this.numeric = false,
    this.email = false,
    this.phone = false,
  });
  final String label, initial;
  final bool numeric, email, phone;
}

Future<T?> entryDialog<T>(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
  Future<T> Function(List<String>) commit, {
  Widget? header,
  String action = 'Save',
}) {
  return showDialog<T>(
    context: context,
    builder: (_) => _EntryDialog(
      title: title,
      fields: fields,
      commit: commit,
      header: header,
      action: action,
    ),
  );
}

class _EntryDialog<T> extends StatefulWidget {
  const _EntryDialog({
    required this.title,
    required this.fields,
    required this.commit,
    this.header,
    required this.action,
  });
  final String title, action;
  final List<FieldSpec> fields;
  final Future<T> Function(List<String>) commit;
  final Widget? header;

  @override
  State<_EntryDialog<T>> createState() => _EntryDialogState<T>();
}

class _EntryDialogState<T> extends State<_EntryDialog<T>> {
  late final values = widget.fields
      .map((field) => TextEditingController(text: field.initial))
      .toList();
  String? error;
  bool busy = false;

  @override
  void dispose() {
    for (final value in values) {
      value.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.commit(
        values.map((controller) => controller.text).toList(),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failureMessage(failure);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.header != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: widget.header!,
          ),
        for (var i = 0; i < values.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: values[i],
              enabled: !busy,
              decoration: InputDecoration(labelText: widget.fields[i].label),
              keyboardType: widget.fields[i].numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : widget.fields[i].email
                  ? TextInputType.emailAddress
                  : widget.fields[i].phone
                  ? TextInputType.phone
                  : TextInputType.text,
            ),
          ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(busy ? 'Working…' : widget.action),
      ),
    ],
  );
}

class CostSummary extends StatelessWidget {
  const CostSummary(this.cost, {super.key});
  final RecordRow cost;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final line in rows(cost['lines']))
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(input(line, 'name')),
          subtitle: Text(
            '${quantity(line['qty'] as int)} ${line['unit']} × ${peso(line['price'] as int)}'
            '${line['temporary'] == true ? ' · Sample price' : ''}',
          ),
          trailing: Text(peso(line['total'] as int)),
        ),
      const Divider(),
      for (final item in [
        ('materials', 'Materials'),
        ('labor', 'Labor'),
        ('expenses', 'Other expenses'),
        ('markup', 'Material markup'),
        ('discount', 'Discount'),
        ('quoted', 'Quotation total'),
      ])
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(item.$2),
          trailing: Text(
            peso(cost[item.$1] as int),
            style: item.$1 == 'quoted'
                ? Theme.of(context).textTheme.titleMedium
                : null,
          ),
        ),
    ],
  );
}
