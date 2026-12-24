import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'param_form.dart';
import 'widgets.dart';

/// Unité tarifée d'un article vendu sans emballage connu.
Unit? priceUnit(PurchaseItem i, Fmt fmt) => switch (i.gross.dimension) {
  _ when i.orderCount != null => null,
  Dimension.linear => fmt.imperial ? Unit.foot : Unit.metre,
  Dimension.area => fmt.imperial ? Unit.squareFoot : Unit.squareMetre,
  Dimension.volume when i.key.startsWith('paint.') =>
    fmt.imperial ? Unit.usGallon : Unit.litre,
  Dimension.volume => fmt.imperial ? Unit.cubicFoot : Unit.cubicMetre,
  _ => Unit.kilogram,
};

String itemQuantity(PurchaseItem i, Fmt fmt) => i.packages == null
    ? fmt.quantity(i.gross, liquid: i.key.startsWith('paint.'))
    : fmt.packages(i.packages!, i.packageLabel);

/// Liste d'achat groupée, prix facultatifs et suivi de chantier.
class PurchasesView extends ConsumerWidget {
  const PurchasesView(this.b, {super.key});
  final ProjectBundle b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, fmt = fmtOf(context, ref);
    final items = b.purchases;
    final totals = computeBudget(
      items,
      b.quotes,
      taxes: ref.watch(settingsProvider).taxes(context.lang),
      delivery: decodeRational(b.project.delivery),
    );
    return PageBody(
      children: [
        if (b.isDraft)
          Notice(l.draftNotice, icon: Icons.edit_note, error: true),
        if (items.isEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(l.noPurchases))
        else ...[
          Text(l.purchasesHint, style: Theme.of(context).textTheme.bodySmall),
          for (final i in items) _item(context, ref, i, fmt),
          SectionTitle(l.budget),
          _budget(context, ref, totals, fmt),
        ],
      ],
    );
  }

  Widget _item(BuildContext context, WidgetRef ref, PurchaseItem i, Fmt fmt) {
    final l = context.l, quote = b.quotes[i.key], cost = quote?.costOf(i);
    final p = b.progress[i.key], n = i.orderCount;
    final bought = p?.bought ?? 0, installed = p?.installed ?? 0;
    Future<void> save(int x, int y) => ref
        .read(repositoryProvider)
        .saveProgress(b.project.id, i.key, bought: x, installed: y);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.bi(i.label),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        itemQuantity(i, fmt),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        i.sources
                            .map((s) => s.split('\u0000').first)
                            .join(', '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _price(context, ref, i, quote, fmt),
                  child: Text(cost == null ? l.addPrice : fmt.money(cost)),
                ),
              ],
            ),
            if (n != null) ...[
              _Stepper(
                label: l.bought,
                value: bought,
                onChanged: (v) => save(v, installed),
              ),
              _Stepper(
                label: l.installed,
                value: installed,
                max: bought,
                onChanged: (v) => save(bought, v),
              ),
              Text(l.remaining(n > bought ? n - bought : 0)),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _price(
    BuildContext context,
    WidgetRef ref,
    PurchaseItem i,
    PriceQuote? old,
    Fmt fmt,
  ) async {
    final l = context.l, unit = old?.per ?? priceUnit(i, fmt);
    final result = await showDialog<_PriceResult>(
      context: context,
      builder: (_) => _PriceDialog(
        title: context.bi(i.label),
        label: unit == null
            ? l.pricePerPackage
            : l.pricePerUnit(unit.symbol(context.lang)),
        fmt: fmt,
        old: old,
      ),
    );
    if (result == null) return;
    final price = result.price;
    await ref
        .read(repositoryProvider)
        .saveQuote(
          b.project.id,
          i.key,
          price == null
              ? null
              : PriceQuote(
                  unitPrice: price,
                  supplier: result.supplier,
                  date: DateTime.now(),
                  per: unit,
                  taxable: result.taxable,
                ),
        );
  }

  Widget _budget(BuildContext context, WidgetRef ref, BudgetTotals t, Fmt fmt) {
    final l = context.l;
    Widget row(String k, Rational v, {bool strong = false, VoidCallback? tap}) {
      final style = strong
          ? const TextStyle(fontWeight: FontWeight.bold)
          : null;
      return ListTile(
        dense: true,
        title: Text(k, style: style),
        trailing: Text(fmt.money(v), style: style),
        onTap: tap,
      );
    }

    return Card(
      child: Column(
        children: [
          row(l.subtotal, t.subtotal),
          row(
            l.deliveryEdit,
            t.delivery,
            tap: () => showParamDialog(
              context,
              title: l.delivery,
              fmt: fmt,
              specs: [
                const ParamSpec.quantity(
                  'v',
                  Bi('Montant (CAD)', 'Amount (CAD)'),
                  imperial: Unit.each,
                  metric: Unit.each,
                  dimension: Dimension.scalar,
                  allowZero: true,
                ),
              ],
              initial: {'v': Quantity.count(t.delivery)},
              onSubmit: (v) => ref
                  .read(repositoryProvider)
                  .updateProject(
                    b.project.id,
                    delivery: roundTo((v['v']! as Quantity).si, 2),
                  ),
            ),
          ),
          for (final (rate, amount) in t.taxes)
            row('${rate.name} (${fmt.percent(rate.rate)})', amount),
          const Divider(height: 1),
          row(l.total, t.total, strong: true),
          if (t.unpriced > 0)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Notice(l.unpriced(t.unpriced)),
            ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onChanged,
    this.max,
  });
  final String label;
  final int value;
  final int? max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        tooltip: context.l.decrease(label),
        icon: const Icon(Icons.remove_circle_outline),
        onPressed: value > 0 ? () => onChanged(value - 1) : null,
      ),
      Semantics(
        liveRegion: true,
        child: SizedBox(
          width: 40,
          child: Text('$value', textAlign: TextAlign.center),
        ),
      ),
      IconButton(
        tooltip: context.l.increase(label),
        icon: const Icon(Icons.add_circle_outline),
        onPressed: max == null || value < max!
            ? () => onChanged(value + 1)
            : null,
      ),
    ],
  );
}

class _PriceResult {
  const _PriceResult(this.price, this.supplier, this.taxable);
  final Rational? price;
  final String supplier;
  final bool taxable;
}

class _PriceDialog extends StatefulWidget {
  const _PriceDialog({
    required this.title,
    required this.label,
    required this.fmt,
    this.old,
  });
  final String title, label;
  final Fmt fmt;
  final PriceQuote? old;
  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final _price = TextEditingController(
    text: widget.old == null
        ? ''
        : widget.fmt.number(widget.old!.unitPrice, decimals: 4),
  );
  late final _supplier = TextEditingController(text: widget.old?.supplier);
  late bool _taxable = widget.old?.taxable ?? true;
  Bi? _error;

  @override
  void dispose() {
    _price.dispose();
    _supplier.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      Navigator.pop(
        context,
        _PriceResult(parseNumber(_price.text), _supplier.text.trim(), _taxable),
      );
    } on EngineException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _price,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: widget.label,
                helperText: l.beforeTaxes,
                suffixText: r'$ CAD',
                errorText: _error == null ? null : context.bi(_error!),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _supplier,
              maxLength: 80,
              decoration: InputDecoration(labelText: l.supplier),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.taxable),
              value: _taxable,
              onChanged: (v) => setState(() => _taxable = v),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.old != null)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, const _PriceResult(null, '', true)),
            child: Text(l.removePrice),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l.ok)),
      ],
    );
  }
}
