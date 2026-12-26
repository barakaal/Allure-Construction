import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import 'format.dart';
import 'param_form.dart';
import 'price_sheet.dart';
import 'widgets.dart';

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
    final settings = ref.watch(settingsProvider);
    final pricing = Pricing(b, settings), items = pricing.items;
    final totals = pricing.totals(context.lang);
    final many = b.plans.length > 1;
    final names = {
      for (final x in b.lists) x.id: x.title(context.lang, withPlan: many),
    };
    return PageBody(
      children: [
        if (b.isDraft)
          Notice(l.draftNotice, icon: Icons.edit_note, error: true),
        if (items.isEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(l.noPurchases))
        else ...[
          Text(l.purchasesHint, style: Theme.of(context).textTheme.bodySmall),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: const Icon(Icons.place_outlined),
              label: Text(context.bi(settings.region.label)),
              tooltip: l.regionPick,
              onPressed: () => showRegion(context),
            ),
          ),
          for (final i in items) _item(context, ref, i, fmt, pricing, names),
          SectionTitle(l.budget),
          _budget(context, ref, totals, fmt),
          if (pricing.simulated)
            Notice(l.onlinePricesNotice(isoDay(WebPrice.seen))),
        ],
      ],
    );
  }

  Widget _item(
    BuildContext context,
    WidgetRef ref,
    PurchaseItem i,
    Fmt fmt,
    Pricing pricing,
    Map<String, String> names,
  ) {
    final l = context.l, quote = pricing.quotes[i.key], cost = quote?.costOf(i);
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
                        [
                          i.sources.map((s) => names[s] ?? '').join(', '),
                          if (cost != null)
                            pricing.isOwn(i)
                                ? quote!.supplier
                                : l.priceSource(quote!.supplier),
                        ].where((s) => s.isNotEmpty).join('\n'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => editPrice(context, ref, pricing, i, fmt),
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
