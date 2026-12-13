import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import 'costing.dart';
import 'store.dart';
import 'theme.dart';

enum AppModalTone { error, confirmation, success, information, destructive }

IconData modalIcon(AppModalTone tone) => switch (tone) {
  AppModalTone.error => Icons.error_outline,
  AppModalTone.confirmation => Icons.save_outlined,
  AppModalTone.success => Icons.check_circle_outline,
  AppModalTone.information => Icons.info_outline,
  AppModalTone.destructive => Icons.delete_outline,
};

void notify(
  BuildContext context,
  String message, {
  AppModalTone tone = AppModalTone.information,
}) {
  final colors = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      backgroundColor: colors.inverseSurface,
      content: Row(
        children: [
          Icon(modalIcon(tone), size: 20, color: colors.onInverseSurface),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onInverseSurface),
            ),
          ),
        ],
      ),
    ),
  );
}

class AppModal extends StatelessWidget {
  const AppModal({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.tone = AppModalTone.information,
  });
  final String title;
  final Widget content;
  final List<Widget> actions;
  final AppModalTone tone;

  @override
  Widget build(BuildContext context) => Theme(
    data: steelTheme(Brightness.light),
    child: Builder(
      builder: (context) {
        const palette = SteelPalette(false);
        final color = switch (tone) {
          AppModalTone.error || AppModalTone.destructive => palette.error,
          AppModalTone.success => palette.successInk,
          AppModalTone.confirmation => SteelPalette.action,
          AppModalTone.information => palette.totalInk,
        };
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          scrollable: true,
          insetPadding: const EdgeInsets.all(24),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          actionsAlignment: MainAxisAlignment.end,
          actionsOverflowButtonSpacing: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border),
          ),
          title: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(modalIcon(tone), size: 20, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
              ),
            ],
          ),
          content: content,
          actions: actions,
        );
      },
    ),
  );
}

Future<bool?> showAppMessage(
  BuildContext context, {
  required String title,
  required String message,
  AppModalTone tone = AppModalTone.information,
  String action = 'Done',
  String? cancel,
}) => showDialog<bool>(
  context: context,
  builder: (dialogContext) => AppModal(
    title: title,
    content: Text(message),
    tone: tone,
    actions: [
      if (cancel != null)
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancel),
        ),
      FilledButton(
        onPressed: () => Navigator.pop(dialogContext, true),
        style: tone == AppModalTone.destructive
            ? FilledButton.styleFrom(
                backgroundColor: const Color(0xffb42318),
                foregroundColor: Colors.white,
              )
            : null,
        child: Text(action),
      ),
    ],
  ),
);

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

/// Measures the first five entries at their natural height and uses that height
/// for the scrollable list. The measuring copy is never painted or interactive.
class ContentSizedRecordList extends MultiChildRenderObjectWidget {
  ContentSizedRecordList({
    super.key,
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
    required Key listKey,
  }) : super(
         children: [
           ExcludeFocus(
             child: IgnorePointer(
               child: TickerMode(
                 enabled: false,
                 child: Padding(
                   padding: EdgeInsets.zero,
                   child: Column(
                     mainAxisSize: MainAxisSize.min,
                     crossAxisAlignment: CrossAxisAlignment.stretch,
                     children: [
                       for (
                         var index = 0;
                         index < itemCount && index < 5;
                         index++
                       )
                         Builder(
                           builder: (context) => itemBuilder(context, index),
                         ),
                     ],
                   ),
                 ),
               ),
             ),
           ),
           ListView.builder(
             key: listKey,
             primary: false,
             padding: EdgeInsets.zero,
             physics: itemCount <= 5
                 ? const NeverScrollableScrollPhysics()
                 : null,
             itemCount: itemCount,
             itemBuilder: itemBuilder,
           ),
         ],
       );

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ContentSizedRecordList();
}

class _RecordListParentData extends ContainerBoxParentData<RenderBox> {}

class _ContentSizedRecordList extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _RecordListParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RecordListParentData) {
      child.parentData = _RecordListParentData();
    }
  }

  @override
  void performLayout() {
    final measuringChild = firstChild!;
    measuringChild.layout(
      BoxConstraints.tightFor(width: constraints.maxWidth),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(constraints.maxWidth, measuringChild.size.height),
    );
    lastChild!.layout(BoxConstraints.tight(size));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(lastChild!, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      lastChild!.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(lastChild!);
}

class CollapsibleSearch extends StatefulWidget {
  const CollapsibleSearch({
    super.key,
    required this.label,
    required this.onChanged,
    this.leading,
    this.trailing,
    this.controller,
    this.fieldKey,
    this.decoration,
  });

  final String label;
  final ValueChanged<String> onChanged;
  final Widget? leading, trailing;
  final TextEditingController? controller;
  final Key? fieldKey;
  final InputDecoration? decoration;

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
      widget.controller?.clear();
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
            if (!_expanded && widget.trailing != null) ...[
              const SizedBox(width: 12),
              widget.trailing!,
            ],
          ],
        ),
        if (_expanded) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: widget.fieldKey,
                  controller: widget.controller,
                  focusNode: _fieldFocus,
                  textInputAction: TextInputAction.search,
                  onChanged: widget.onChanged,
                  decoration:
                      widget.decoration ??
                      controlDecoration(
                        label: widget.label,
                        prefixIcon: const Icon(Icons.search),
                      ),
                ),
              ),
              if (widget.trailing case final trailing?) ...[
                const SizedBox(width: 12),
                trailing,
              ],
            ],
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

  const RecordLabel.status(String status, {Key? key, IconData? icon})
    : this(
        status,
        key: key,
        icon: icon,
        tone: status == 'Approved'
            ? LabelTone.success
            : status == 'For revision' || status == 'Awaiting feedback'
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

class QuotationStatusButton extends StatefulWidget {
  const QuotationStatusButton({
    super.key,
    required this.store,
    required this.quote,
    required this.onChanged,
  });

  final SteelStore store;
  final RecordRow quote;
  final Future<void> Function() onChanged;

  @override
  State<QuotationStatusButton> createState() => _QuotationStatusButtonState();
}

class _QuotationStatusButtonState extends State<QuotationStatusButton> {
  bool saving = false;

  Future<void> changeStatus(String status) async {
    if (saving || status == input(widget.quote, 'status')) return;
    setState(() => saving = true);
    try {
      await widget.store.feedback(
        widget.quote,
        status,
        input(widget.quote, 'remarks'),
      );
      await widget.onChanged();
      if (mounted)
        notify(
          context,
          'Status changed to $status.',
          tone: AppModalTone.success,
        );
    } catch (failure) {
      if (mounted)
        notify(context, failureMessage(failure), tone: AppModalTone.error);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = input(widget.quote, 'status');
    return PopupMenuButton<String>(
      tooltip: saving ? 'Saving status' : 'Change quotation status',
      enabled: !saving,
      onSelected: changeStatus,
      itemBuilder: (_) => [
        for (final option in statuses)
          if (option != revisedStatus)
            CheckedPopupMenuItem(
              value: option,
              checked: option == status,
              child: Text(option),
            ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: appControlHeight),
        child: Center(
          widthFactor: 1,
          child: RecordLabel.status(
            status,
            icon: saving ? Icons.hourglass_top : Icons.expand_more,
          ),
        ),
      ),
    );
  }
}

class QuotationStatusRow extends StatelessWidget {
  const QuotationStatusRow({
    super.key,
    required this.revision,
    required this.status,
    required this.amount,
    this.statusControl,
    this.compact = false,
  });
  final int revision, amount;
  final String status;
  final Widget? statusControl;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeStyle = DefaultTextStyle.of(context).style
        .copyWith(fontSize: 12, fontWeight: FontWeight.w700);
    final priceStyle = theme.textTheme.titleMedium!.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: SteelPalette.of(context).ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    double textWidth(String value, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (compact) {
          return Row(
            children: [
              RecordLabel('R$revision'),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: statusControl ?? RecordLabel.status(status),
                ),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .4,
                ),
                child: Amount(amount, style: priceStyle),
              ),
            ],
          );
        }
        final badges = Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RecordLabel('R$revision'),
            statusControl ?? RecordLabel.status(status),
          ],
        );
        final price = Amount(amount, style: priceStyle);
        final required =
            textWidth('R$revision', badgeStyle) +
            textWidth(status, badgeStyle) +
            textWidth(peso(amount), priceStyle) +
            58 +
            (statusControl == null ? 0 : 19);
        if (constraints.maxWidth >= required) {
          return Row(children: [badges, const Spacer(), price]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [badges, const SizedBox(height: 8), price],
        );
      },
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

class ProjectInformationSheet extends StatelessWidget {
  const ProjectInformationSheet({
    super.key,
    required this.project,
    required this.onClose,
    required this.onEdit,
    required this.onViewQuotations,
    required this.onNewQuotation,
    this.quotation,
    this.activity,
    this.onQuotationTap,
  });
  final RecordRow project;
  final RecordRow? quotation;
  final String? activity;
  final VoidCallback onClose, onEdit, onViewQuotations, onNewQuotation;
  final VoidCallback? onQuotationTap;

  @override
  Widget build(BuildContext context) => Theme(
    data: steelTheme(Brightness.light),
    child: Builder(
      builder: (context) {
        const palette = SteelPalette(false);
        final theme = Theme.of(context);
        Widget detail(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16, color: palette.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(fontSize: 13, color: palette.ink),
                ),
              ),
            ],
          ),
        );
        final name = input(project, 'name').trim();
        final quote = quotation;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Project information',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      onPressed: onClose,
                      tooltip: 'Close project information',
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  children: [
                    const Icon(
                      Icons.folder_outlined,
                      size: 20,
                      color: SteelPalette.action,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.isEmpty ? 'Untitled project' : name,
                            style: theme.textTheme.titleMedium,
                          ),
                          if (input(project, 'company').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              input(project, 'company'),
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.secondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: onEdit,
                      tooltip: 'Edit project',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.inset,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Customer details',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      for (final (key, icon) in [
                        ('customer', Icons.person_outline),
                        ('address', Icons.location_on_outlined),
                        ('phone', Icons.phone_outlined),
                        ('email', Icons.email_outlined),
                      ])
                        if (input(project, key).isNotEmpty)
                          detail(icon, input(project, key)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (quote != null)
                  InkWell(
                    onTap: onQuotationTap,
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: appControlHeight,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Latest quotation · #${quote['number']}',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.secondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Amount(
                              quote['current'] as int,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: palette.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No quotation yet',
                      style: TextStyle(color: palette.secondary),
                    ),
                  ),
                if (activity != null)
                  detail(Icons.history_outlined, 'Last activity: $activity'),
                const Divider(height: 28),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final records = OutlinedButton(
                      onPressed: onViewQuotations,
                      child: const Text('Quotations'),
                    );
                    final create = FilledButton(
                      onPressed: onNewQuotation,
                      child: const Text('+ New quotation'),
                    );
                    if (constraints.maxWidth <
                        MediaQuery.textScalerOf(context).scale(300)) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [records, const SizedBox(height: 8), create],
                      );
                    }
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: records),
                          const SizedBox(width: 8),
                          Expanded(child: create),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class ProjectDetailsCard extends StatelessWidget {
  const ProjectDetailsCard({
    super.key,
    required this.project,
    this.actions,
    this.activity,
    this.quotation,
    this.onQuotationTap,
    this.onTap,
    this.onNewQuotation,
    this.onViewQuotations,
    this.selected = false,
  });
  final RecordRow project;
  final Widget? actions;
  final String? activity;
  final RecordRow? quotation;
  final VoidCallback? onQuotationTap, onTap, onNewQuotation, onViewQuotations;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    final rawName = input(project, 'name');
    final name = rawName.trim().isEmpty ? 'Untitled project' : rawName;
    final customer = [
      input(project, 'customer'),
      input(project, 'company'),
    ].where((value) => value.isNotEmpty).join(' · ');
    Widget info(IconData icon, String text, {bool emphasized = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: palette.secondary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              height: 1.35,
              color: emphasized ? palette.ink : palette.secondary,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
    return Card(
      key: ValueKey('project-${project['id']}'),
      elevation: 0,
      color: selected ? palette.selected : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 8),
                    child: Icon(
                      Icons.folder_outlined,
                      size: 20,
                      color: palette.totalInk,
                    ),
                  ),
                  Expanded(
                    child: Tooltip(
                      message: name,
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                  ?actions,
                ],
              ),
              if (selected && customer.isNotEmpty) ...[
                const SizedBox(height: 4),
                info(Icons.person_outline, customer, emphasized: true),
              ],
              if (selected && input(project, 'address').isNotEmpty) ...[
                const SizedBox(height: 7),
                info(Icons.location_on_outlined, input(project, 'address')),
              ],
              if (selected &&
                  (input(project, 'phone').isNotEmpty ||
                      input(project, 'email').isNotEmpty)) ...[
                const SizedBox(height: 7),
                Wrap(
                  spacing: 14,
                  runSpacing: 7,
                  children: [
                    for (final (key, icon) in [
                      ('phone', Icons.phone_outlined),
                      ('email', Icons.email_outlined),
                    ])
                      if (input(project, key).isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 16, color: palette.secondary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                input(project, key),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: palette.secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                  ],
                ),
              ],
              if (selected) ...[
                if (quotation case final quote?) ...[
                  const SizedBox(height: 6),
                  Semantics(
                    button: true,
                    label: 'Open latest quotation for $name',
                    child: InkWell(
                      key: ValueKey('project-quote-${project['id']}'),
                      onTap: onQuotationTap,
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final label = info(
                                Icons.description_outlined,
                                'Latest quote · #${quote['number']}',
                              );
                              final amount = Amount(
                                quote['current'] as int,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: palette.totalInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              );
                              if (constraints.maxWidth <
                                  MediaQuery.textScalerOf(context).scale(260)) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    label,
                                    const SizedBox(height: 4),
                                    amount,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: label),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: amount,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  info(Icons.description_outlined, 'No quotation yet'),
                ],
                if (activity != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.access_time,
                        size: 16,
                        color: palette.secondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Last activity: $activity',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
              if (onNewQuotation != null || onViewQuotations != null)
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (onViewQuotations != null)
                      TextButton(
                        onPressed: onViewQuotations,
                        child: const Text('Quotations'),
                      ),
                    if (onNewQuotation != null)
                      TextButton.icon(
                        onPressed: onNewQuotation,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Quotation'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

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
    this.maxTitleLines,
    this.maxSubtitleLines,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? details, trailing;
  final bool selected;
  final VoidCallback? onTap;
  final int? maxTitleLines, maxSubtitleLines;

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
                    Text(
                      title,
                      style: theme.textTheme.titleMedium,
                      maxLines: maxTitleLines,
                      overflow: maxTitleLines == null
                          ? null
                          : TextOverflow.ellipsis,
                    ),
                    if (subtitle case final text? when text.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        text,
                        style: TextStyle(color: palette.secondary),
                        maxLines: maxSubtitleLines,
                        overflow: maxSubtitleLines == null
                            ? null
                            : TextOverflow.ellipsis,
                      ),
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
  bool compact = true,
  bool showLabel = true,
  bool enabled = true,
}) => Builder(
  builder: (context) => SizedBox(
    key: ValueKey(('control', label, value)),
    height: errorText == null ? controlHeight(context) : null,
    child: DropdownButtonFormField<T>(
      key: ValueKey((label, value)),
      initialValue: value,
      focusNode: focusNode,
      isExpanded: true,
      itemHeight: null,
      decoration: controlDecoration(
        label: showLabel ? label : null,
        error: errorText,
      ),
      selectedItemBuilder: compact
          ? (context) => [
              for (final label in choices.values)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ]
          : null,
      items: [
        for (final entry in choices.entries)
          DropdownMenuItem(
            value: entry.key,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: appControlHeight),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(entry.value),
              ),
            ),
          ),
      ],
      onChanged: !enabled
          ? null
          : (value) {
              if (value != null) onChanged(value);
            },
    ),
  ),
);

class FieldSpec {
  const FieldSpec(
    this.label, {
    this.initial = '',
    this.numeric = false,
    this.email = false,
    this.phone = false,
    this.validate,
    this.choices,
  });
  final String label, initial;
  final bool numeric, email, phone;
  final String? Function(String)? validate;
  final Map<String, String>? choices;
}

Future<T?> entryDialog<T>(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
  Future<T> Function(List<String>) commit, {
  Widget? header,
  String action = 'Save',
  AppModalTone tone = AppModalTone.confirmation,
}) {
  return showDialog<T>(
    context: context,
    builder: (_) => _EntryDialog(
      title: title,
      fields: fields,
      commit: commit,
      header: header,
      action: action,
      tone: tone,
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
    required this.tone,
  });
  final String title, action;
  final AppModalTone tone;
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
  Widget build(BuildContext context) => PopScope<T>(
    canPop: !busy,
    child: AppModal(
      title: widget.title,
      tone: widget.tone,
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
              child: widget.fields[i].choices != null
                  ? select<String>(
                      widget.fields[i].label,
                      values[i].text,
                      widget.fields[i].choices!,
                      (value) => setState(() => values[i].text = value),
                      enabled: !busy,
                      errorText: fieldErrors[i],
                      focusNode: focus[i],
                    )
                  : TextField(
                      controller: values[i],
                      focusNode: focus[i],
                      enabled: !busy,
                      decoration: controlDecoration(
                        label: widget.fields[i].label,
                        error: fieldErrors[i],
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
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 18,
                    color: Color(0xffb42318),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error!,
                      style: const TextStyle(color: Color(0xffb42318)),
                    ),
                  ),
                ],
              ),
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
          style: widget.tone == AppModalTone.destructive
              ? FilledButton.styleFrom(
                  backgroundColor: const Color(0xffb42318),
                  foregroundColor: Colors.white,
                )
              : null,
          child: Text(busy ? 'Working…' : widget.action),
        ),
      ],
    ),
  );
}

class CostSummary extends StatelessWidget {
  const CostSummary(
    this.cost, {
    super.key,
    this.quotedAmount,
    this.sample = false,
    this.compact = false,
    this.showBreakdown = true,
    this.showTotal = true,
  });
  final bool sample, compact, showBreakdown, showTotal;
  final RecordRow cost;
  final int? quotedAmount;

  @override
  Widget build(BuildContext context) {
    final amount = quotedAmount ?? cost['quoted'] as int;
    final savedAmount = cost['quoted'] as int;
    final prices = panelPrices(cost, amount);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTotal && compact)
          Row(
            children: [
              Icon(
                Icons.payments_outlined,
                size: 20,
                color: SteelPalette.of(context).totalInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Quotation total',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Amount(
                    amount,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          )
        else if (showTotal)
          TotalPanel('Quotation total', amount),
        if (cost['joinsStock'] == true) ...[
          const SizedBox(height: 10),
          const RecordLabel(
            'Confirm stock joins for lengths above 6 m with the workshop.',
            tone: LabelTone.warning,
          ),
        ],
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
          const Divider(height: 20),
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
        if (showBreakdown) MaterialBreakdown(cost, sample: sample),
      ],
    );
  }
}

class MaterialBreakdown extends StatelessWidget {
  const MaterialBreakdown(
    this.cost, {
    super.key,
    this.sample = false,
    this.showStockPlans = true,
  });
  final RecordRow cost;
  final bool sample;
  final bool showStockPlans;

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

  Widget materialLine(BuildContext context, RecordRow line) {
    final palette = SteelPalette.of(context);
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.inset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                input(line, 'name'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              );
              final amount = Amount(
                line['total'] as int,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              );
              if (constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(260)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [title, const SizedBox(height: 4), amount],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: amount,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 5),
          Text(
            '${quantity(line['qty'] as int)} ${line['unit']} × ${peso(line['price'] as int)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.secondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (line['extra'] == true && (line['panel'] as int? ?? 0) > 0) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (line['extra'] == true && (line['panel'] as int? ?? 0) > 0)
                  const RecordLabel('Extra material'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget stockPlan(BuildContext context, RecordRow line) {
    final bars = line['bars'] as List;
    final stockSize = line['stockLength'] as int;
    var required = 0;
    for (final bar in bars) {
      final cuts = rows(bar);
      final used = cuts.fold<int>(0, (sum, cut) => sum + (cut['mm'] as int));
      required += used;
    }
    final palette = SteelPalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.inset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.border),
      ),
      child: ExpansionTile(
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: Text(
          input(line, 'name'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        subtitle: Text(
          '${bars.length} × ${quantity(stockSize)} m stock\nRequired ${quantity(required)} m · Remaining ${quantity(stockSize * bars.length - required)} m',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: palette.secondary),
        ),
        children: [
          for (final (index, bar) in bars.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: palette.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Piece ${index + 1}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Text(
                        '${quantity(stockSize - rows(bar).fold<int>(0, (sum, cut) => sum + (cut['mm'] as int)))} m remaining',
                        style: TextStyle(
                          color: palette.secondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  if (rows(bar).isEmpty)
                    const Text(
                      'Reserved without assigned cuts',
                      style: TextStyle(fontSize: 12),
                    ),
                  for (final cut in rows(bar))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              cut['panel'] == 0
                                  ? 'Shared'
                                  : 'Panel ${cut['panel']}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          Text(
                            '${quantity(cut['mm'] as int)} m',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading(context, 'Material breakdown'),
      for (final section in materialGroups.entries)
        ExpansionTile(
          key: PageStorageKey(section.key),
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(section.key),
          subtitle: Text('${section.value.length} items'),
          children: [
            for (final line in section.value) materialLine(context, line),
          ],
        ),
      if (showStockPlans &&
          rows(cost['lines']).any((line) => line['bars'] != null)) ...[
        heading(context, 'Stock cut plans'),
        for (final line in rows(cost['lines']))
          if (line['bars'] != null) stockPlan(context, line),
      ],
    ],
  );
}
