import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'theme.dart';

void notify(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

String failureMessage(Object error) => error is RuleError
    ? error.message
    : 'The operation could not be completed. Please try again.';

Widget heading(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 8),
  child: Semantics(
    header: true,
    child: Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            color: SteelPalette.of(context).totalInk,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        ),
      ],
    ),
  ),
);

Widget card(Widget child) => Card(
  child: Padding(padding: const EdgeInsets.all(16), child: child),
);

class CollapsibleSearch extends StatefulWidget {
  const CollapsibleSearch({
    super.key,
    required this.label,
    required this.onChanged,
    this.leading,
  });

  final String label;
  final ValueChanged<String> onChanged;
  final Widget? leading;

  @override
  State<CollapsibleSearch> createState() => _CollapsibleSearchState();
}

class _CollapsibleSearchState extends State<CollapsibleSearch>
    with AutomaticKeepAliveClientMixin<CollapsibleSearch> {
  final _fieldFocus = FocusNode();
  bool _expanded = false;

  @override
  bool get wantKeepAlive => _expanded;

  void _setExpanded(bool expanded) {
    setState(() => _expanded = expanded);
    updateKeepAlive();
    if (expanded) {
      _fieldFocus.requestFocus();
    } else {
      _fieldFocus.unfocus();
      widget.onChanged('');
    }
  }

  @override
  void dispose() {
    _fieldFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (widget.leading case final leading?)
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: leading,
                ),
              ),
            IconButton.outlined(
              tooltip: _expanded ? 'Close search' : widget.label,
              icon: Icon(_expanded ? Icons.close : Icons.search),
              onPressed: () => _setExpanded(!_expanded),
            ),
          ],
        ),
        if (_expanded) ...[
          const SizedBox(height: 8),
          TextField(
            focusNode: _fieldFocus,
            textInputAction: TextInputAction.search,
            onChanged: widget.onChanged,
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ],
      ],
    );
  }
}

AppBar steelAppBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
}) => AppBar(
  toolbarHeight: 20 + MediaQuery.textScalerOf(context).scale(42),
  flexibleSpace: DecoratedBox(
    decoration: BoxDecoration(
      gradient: SteelPalette.of(context).navigationGradient,
    ),
    child: const SizedBox.expand(),
  ),
  title: Row(
    children: [
      Container(
        width: 3,
        height: 34,
        decoration: BoxDecoration(
          color: SteelPalette.navigationAccent,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'JOSS STEEL',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.5,
                fontWeight: FontWeight.w800,
                color: SteelPalette.navigationSecondary,
              ),
            ),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    ],
  ),
  actions: actions,
);

enum LabelTone { neutral, steel, warning, success }

class RecordLabel extends StatelessWidget {
  const RecordLabel(
    this.label, {
    super.key,
    this.tone = LabelTone.neutral,
    this.icon,
  });

  const RecordLabel.status(String status, {Key? key})
    : this(
        status,
        key: key,
        tone: status == 'Approved'
            ? LabelTone.success
            : status == 'For revision'
            ? LabelTone.warning
            : status == 'Revised'
            ? LabelTone.steel
            : LabelTone.neutral,
      );

  final String label;
  final LabelTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    final (surface, ink) = switch (tone) {
      LabelTone.neutral => (palette.inset, palette.secondary),
      LabelTone.steel => (palette.total, palette.totalInk),
      LabelTone.warning => (palette.selected, palette.amberInk),
      LabelTone.success => (palette.success, palette.successInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ink.withValues(alpha: .16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: ink),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Amount extends StatelessWidget {
  const Amount(this.cents, {super.key, this.style});

  final int cents;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    peso(cents),
    textAlign: TextAlign.end,
    style: (style ?? Theme.of(context).textTheme.titleMedium!).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class AmountTag extends StatelessWidget {
  const AmountTag(this.cents, {super.key});

  final int cents;

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.total,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Amount(
          cents,
          style: Theme.of(context).textTheme.titleMedium!
              .copyWith(color: palette.totalInk, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class TotalPanel extends StatelessWidget {
  const TotalPanel(this.label, this.amount, {super.key, this.details});

  final String label;
  final int amount;
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: palette.totalGradient,
        border: Border.all(color: palette.navigationBorder),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: palette.shadow,
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.payments_outlined,
                size: 17,
                color: SteelPalette.navigationAccent,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: SteelPalette.navigationSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Amount(
            amount,
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: SteelPalette.onNavigation,
            ),
          ),
          if (details != null) ...[const SizedBox(height: 8), details!],
        ],
      ),
    );
  }
}

Widget moneyRow(BuildContext context, String label, int value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Flexible(child: Amount(value)),
    ],
  ),
);

class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.details,
    this.trailing,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? details, trailing;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    return Card(
      color: selected ? palette.selected : null,
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: palette.warmBorder),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: selected ? palette.panel : palette.total,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 19,
                    color: selected ? palette.amberInk : palette.totalInk,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    if (subtitle case final text? when text.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(text, style: TextStyle(color: palette.secondary)),
                    ],
                    if (details != null) ...[
                      const SizedBox(height: 8),
                      details!,
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

Widget select<T>(
  String label,
  T value,
  Map<T, String> choices,
  ValueChanged<T> onChanged, {
  String? errorText,
  FocusNode? focusNode,
}) => DropdownButtonFormField<T>(
  key: ValueKey((label, value)),
  initialValue: value,
  focusNode: focusNode,
  isExpanded: true,
  itemHeight: null,
  decoration: InputDecoration(labelText: label, errorText: errorText),
  items: [
    for (final entry in choices.entries)
      DropdownMenuItem(
        value: entry.key,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(entry.value),
          ),
        ),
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
    this.validate,
  });
  final String label, initial;
  final bool numeric, email, phone;
  final String? Function(String)? validate;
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
  final fieldErrors = <int, String>{};
  late final focus = List.generate(widget.fields.length, (_) => FocusNode());

  @override
  void dispose() {
    for (final value in values) {
      value.dispose();
    }
    for (final node in focus) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final errors = <int, String>{};
    for (final (index, field) in widget.fields.indexed) {
      if (field.validate?.call(values[index].text) case final message?) {
        errors[index] = message;
      }
    }
    if (errors.isNotEmpty) {
      setState(() {
        fieldErrors
          ..clear()
          ..addAll(errors);
        error = null;
      });
      focus[errors.keys.first].requestFocus();
      return;
    }
    setState(() {
      busy = true;
      error = null;
      fieldErrors.clear();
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
              focusNode: focus[i],
              enabled: !busy,
              decoration: InputDecoration(
                labelText: widget.fields[i].label,
                errorText: fieldErrors[i],
              ),
              onChanged: (_) {
                if (fieldErrors.containsKey(i)) {
                  setState(() => fieldErrors.remove(i));
                }
              },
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
  const CostSummary(
    this.cost, {
    super.key,
    this.quotedAmount,
    this.sample = false,
  });
  final bool sample;
  final RecordRow cost;
  final int? quotedAmount;

  Map<String, List<RecordRow>> get materialGroups {
    final groups = <String, List<RecordRow>>{};
    for (final line in rows(cost['lines'])) {
      final section = switch (line['panel']) {
        final int panel when panel > 0 => 'Panel $panel materials',
        _ when line['bars'] != null => 'Shared stock materials',
        _ when line['extra'] == true => 'Extra materials',
        0 => 'Shared materials',
        _ => 'Materials',
      };
      (groups[section] ??= []).add(line);
    }
    return groups;
  }

  Widget stockPlan(RecordRow line) {
    final patterns = <String, int>{};
    final bars = line['bars'] as List;
    final stockSize = line['stockLength'] as int;
    var required = 0;
    for (final bar in bars) {
      final cuts = rows(bar);
      final used = cuts.fold<int>(0, (sum, cut) => sum + (cut['mm'] as int));
      required += used;
      final description = cuts.isEmpty
          ? 'Reserved without assigned cuts'
          : cuts
                .map((cut) {
                  final panel = cut['panel'] as int;
                  final owner = panel == 0 ? 'Shared' : 'Panel $panel';
                  return '$owner · ${quantity(cut['mm'] as int)} m';
                })
                .join(' + ');
      final pattern =
          '$description · ${quantity(stockSize - used)} m remaining';
      patterns.update(pattern, (count) => count + 1, ifAbsent: () => 1);
    }
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text('${quantity(stockSize)} m stock cut plan'),
      subtitle: Text(
        '${bars.length} stock pieces · ${quantity(required)} m required · ${quantity(stockSize * bars.length - required)} m remaining',
      ),
      children: [
        for (final pattern in patterns.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${pattern.value} × ${pattern.key}'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final amount = quotedAmount ?? cost['quoted'] as int;
    final savedAmount = cost['quoted'] as int;
    final prices = panelPrices(cost, amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TotalPanel('Quotation total', amount),
        if (cost['joinsStock'] == true)
          const RecordLabel(
            'Confirm stock joins for lengths above 6 m with the workshop.',
            tone: LabelTone.warning,
          ),
        if (prices.length > 1) ...[
          heading(context, 'Quotation prices by panel'),
          for (final (index, price) in prices.indexed)
            moneyRow(context, 'Panel ${index + 1}', price),
        ],
        heading(context, 'Cost summary'),
        for (final item in [
          ('materials', 'Materials'),
          ('labor', 'Labor'),
          ('expenses', 'Other expenses'),
          ('markup', 'Material markup'),
          (
            'discount',
            quotedAmount == null ? 'Discount' : 'Discount in saved estimate',
          ),
        ])
          moneyRow(context, item.$2, cost[item.$1] as int),
        if (amount != savedAmount) ...[
          moneyRow(context, 'Saved estimate amount', savedAmount),
          moneyRow(
            context,
            'Discounts since the saved estimate',
            savedAmount - amount,
          ),
          moneyRow(
            context,
            'Total discount applied',
            (cost['total'] as int) - amount,
          ),
        ],
        heading(context, 'Material breakdown'),
        for (final section in materialGroups.entries)
          ExpansionTile(
            key: PageStorageKey(section.key),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(section.key),
            subtitle: Text('${section.value.length} items'),
            children: [
              for (final line in section.value) ...[
                Text(input(line, 'name')),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${quantity(line['qty'] as int)} ${line['unit']} × ${peso(line['price'] as int)}',
                      style: TextStyle(
                        color: SteelPalette.of(context).secondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (line['temporary'] == true)
                      RecordLabel(
                        sample ? 'Sample price' : 'Unverified price',
                        tone: LabelTone.warning,
                      ),
                    if (line['extra'] == true &&
                        (line['panel'] as int? ?? 0) > 0)
                      const RecordLabel('Extra material'),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Amount(line['total'] as int),
                ),
                if (line['bars'] != null) stockPlan(line),
                const Divider(),
              ],
            ],
          ),
      ],
    );
  }
}
