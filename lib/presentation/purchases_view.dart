import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/repository.dart';
import '../export/project_export.dart';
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
          _stores(context, ref, pricing),
          for (final i in items) _item(context, ref, i, fmt, pricing, names),
          SectionTitle(l.budget),
          _budget(context, ref, totals, fmt),
          _priceList(context, ref, pricing, fmt),
        ],
      ],
    );
  }

  /// Quincailleries de la région : combien d'articles chacune affiche, et
  /// laquelle passe d'abord.
  Widget _stores(BuildContext context, WidgetRef ref, Pricing pricing) {
    final l = context.l, s = pricing.settings, n = pricing.items.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.stores, style: Theme.of(context).textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final x in Store.hardwareIn(s.region))
                  ChoiceChip(
                    label: Text('${x.label} · ${pricing.covered(x)}/$n'),
                    selected: s.store == x,
                    onSelected: (on) => ref
                        .read(settingsProvider.notifier)
                        .update(s.copyWith(store: () => on ? x : null)),
                  ),
              ],
            ),
            Text(
              [
                l.storesHint,
                if (pricing.simulated) l.onlinePricesNotice(WebPrice.days),
              ].join('\n'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// Demande de prix : partager le tableau, puis relire ce qu'un fournisseur
  /// a rempli.
  Widget _priceList(
    BuildContext context,
    WidgetRef ref,
    Pricing pricing,
    Fmt fmt,
  ) {
    final l = context.l;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.priceList, style: Theme.of(context).textTheme.titleSmall),
            Text(l.priceListHint, style: Theme.of(context).textTheme.bodySmall),
            Wrap(
              spacing: 8,
              children: [
                Builder(
                  builder: (context) => TextButton.icon(
                    onPressed: () => ref
                        .read(fileGatewayProvider)
                        .share(
                          context,
                          '${safeFileName(b.project.name)}-${l.priceListFile}.csv',
                          'text/csv',
                          buildPriceList(pricing, fmt),
                        ),
                    icon: const Icon(Icons.share_outlined),
                    label: Text(l.priceListShare),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _readPrices(context, ref, pricing, fmt),
                  icon: const Icon(Icons.upload_file),
                  label: Text(l.priceListRead),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _readPrices(
    BuildContext context,
    WidgetRef ref,
    Pricing pricing,
    Fmt fmt,
  ) async {
    final messenger = ScaffoldMessenger.of(context), l = context.l;
    final PriceListImport r;
    try {
      final bytes = await ref.read(fileGatewayProvider).pick();
      if (bytes == null) return;
      String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        // Certains tableurs enregistrent encore en codage occidental.
        text = latin1.decode(bytes);
      }
      r = readPriceList(text, pricing.items, today: DateTime.now());
    } on FormatException {
      messenger.showSnackBar(SnackBar(content: Text(l.priceListInvalid)));
      return;
    }
    if (!context.mounted) return;
    final names = {for (final i in pricing.items) i.key: i.label};
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.priceListFound(r.quotes.length, r.problems.length)),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final e in r.quotes.entries)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.bi(names[e.key]!)),
                  subtitle: Text(
                    '${e.value.$1.supplier} · ${isoDay(e.value.$1.date)}',
                  ),
                  trailing: Text(unitPriceText(e.value.$1, fmt)),
                ),
              for (final (line, why) in r.problems)
                Notice(
                  l.priceListLine(line, context.bi(why)),
                  error: true,
                  icon: Icons.error_outline,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: r.quotes.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: Text(l.priceListUse),
          ),
        ],
      ),
    );
    if (yes == true) {
      await ref.read(repositoryProvider).saveQuotes(b.project.id, {
        for (final e in r.quotes.entries)
          e.key: (
            e.value.$1,
            e.value.$2.isEmpty ? l.priceListOrigin : e.value.$2,
          ),
      });
    }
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
    // Coût de toute la quantité dans chaque magasin : ils se comparent.
    final offers = <Store, (WebPrice, PriceQuote)>{};
    for (final (w, q) in pricing.web(i)) {
      if (q.costOf(i) != null) offers.putIfAbsent(w.store, () => (w, q));
    }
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
                                ? '${quote!.supplier} · ${isoDay(quote.date)}'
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
            if (offers.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final e in offers.entries)
                    ActionChip(
                      tooltip: l.useStorePrice(e.key.label),
                      avatar: quote?.supplier == e.key.label
                          ? const Icon(Icons.check, size: 18)
                          : null,
                      label: Text(
                        '${e.key.label} · ${fmt.money(e.value.$2.costOf(i)!)}',
                      ),
                      onPressed: () => ref
                          .read(repositoryProvider)
                          .saveQuote(
                            b.project.id,
                            i.key,
                            e.value.$2,
                            source: e.value.$1.url,
                          ),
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
