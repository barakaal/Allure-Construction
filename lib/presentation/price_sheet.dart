import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../l10n/app_localizations.dart';
import 'format.dart';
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

/// Recherche chez les détaillants de la région. Rien n'est envoyé tant que
/// l'utilisateur n'ouvre pas la page.
Uri priceSearch(
  String label,
  Region region,
  String city, {
  Store? at,
}) => Uri.https('www.google.com', '/search', {
  'q': [
    label,
    'prix',
    if (city.isNotEmpty) city,
    '(${[for (final s in Store.values)
      if (at == null ? s.serves(region) : s == at) 'site:${s.site}'].join(' OR ')})',
  ].join(' '),
});

Future<void> openLink(BuildContext context, WidgetRef ref, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context), text = context.l.linkFailed;
  if (!await ref.read(fileGatewayProvider).open(uri)) {
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }
}

/// Choix de la région, de la ville et des prix en ligne.
Future<void> showRegion(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => const _RegionSheet(),
);

class _RegionSheet extends ConsumerWidget {
  const _RegionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l, s = ref.watch(settingsProvider);
    final set = ref.read(settingsProvider.notifier).update;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(l.regionPick, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final r in Region.values)
              ChoiceChip(
                label: Text(context.bi(r.label)),
                selected: r == s.region,
                onSelected: (_) => set(s.inRegion(r)),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.city),
          subtitle: Text(s.city.isEmpty ? l.cityHint : s.city),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final c = await askText(
              context,
              title: l.city,
              initial: s.city,
              allowEmpty: true,
            );
            if (c != null) await set(s.copyWith(city: c.trim()));
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.onlinePrices),
          subtitle: Text(l.onlinePricesUse),
          value: s.simulatePrices,
          onChanged: (v) => set(s.copyWith(simulatePrices: v)),
        ),
        Notice(l.onlinePricesNotice(WebPrice.days)),
        const SizedBox(height: 8),
        Notice(l.taxesRegionNotice),
      ],
    );
  }
}

/// Prix unitaire et ce qu'il couvre. Un prix qui ne tombe pas au cent (clou,
/// prorata) garde quatre décimales : le coût affiché doit se refaire à la main.
String unitPriceText(PriceQuote q, Fmt fmt) =>
    '${(q.unitPrice * rat(100)).isInteger ? fmt.money(q.unitPrice) : '${fmt.number(q.unitPrice, decimals: 4)}\u00a0\$'}${q.per == null ? '' : ' / ${q.per!.symbol(fmt.lang)}'}';

/// État d'une règle, avec l'auteur et la date de sa vérification.
String ruleStatus(RegulatoryRule r, AppLocalizations l) => switch (r) {
  RegulatoryRule(
    validation: RuleValidation.verified,
    :final validatedBy?,
    :final validatedOn?,
  ) =>
    l.ruleVerifiedBy(validatedBy, isoDay(validatedOn)),
  RegulatoryRule(validation: RuleValidation.superseded) => l.ruleSuperseded,
  _ => l.ruleUnverified,
};

String isoDay(DateTime d) => d.toIso8601String().substring(0, 10);

/// Saisie ou choix du prix d'un article.
Future<void> editPrice(
  BuildContext context,
  WidgetRef ref,
  Pricing pricing,
  PurchaseItem item,
  Fmt fmt,
) async {
  final result = await showDialog<_PriceResult>(
    context: context,
    builder: (_) => _PriceDialog(pricing, item, fmt),
  );
  if (result == null) return;
  await ref
      .read(repositoryProvider)
      .saveQuote(
        pricing.bundle.project.id,
        item.key,
        result.quote,
        source: result.source,
      );
}

class _PriceResult {
  const _PriceResult(this.quote, [this.source = '']);
  final PriceQuote? quote;
  final String source;
}

class _PriceDialog extends ConsumerStatefulWidget {
  const _PriceDialog(this.pricing, this.item, this.fmt);
  final Pricing pricing;
  final PurchaseItem item;
  final Fmt fmt;
  @override
  ConsumerState<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends ConsumerState<_PriceDialog> {
  late final PriceQuote? _old = widget.pricing.bundle.quotes[widget.item.key];
  late final Unit? _unit = _old == null
      ? priceUnit(widget.item, widget.fmt)
      : _old.per;
  late final _price = TextEditingController(
    text: _old == null ? '' : widget.fmt.number(_old.unitPrice, decimals: 4),
  );
  late final _supplier = TextEditingController(text: _old?.supplier);
  late bool _taxable = _old?.taxable ?? true;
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
        _PriceResult(
          PriceQuote(
            unitPrice: parseNumber(_price.text),
            supplier: _supplier.text.trim(),
            date: DateTime.now(),
            per: _unit,
            taxable: _taxable,
          ),
        ),
      );
    } on EngineException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = widget.fmt, item = widget.item;
    final s = ref.watch(settingsProvider);
    final web = widget.pricing.web(item);
    final history = [
      ...?widget.pricing.bundle.priceHistory[item.key]?.reversed,
    ];
    final others = [
      for (final x in Store.hardwareIn(s.region))
        if (!web.any((w) => w.$1.store == x)) x,
    ];
    return AlertDialog(
      title: Text(context.bi(item.label)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (web.isNotEmpty) ...[
                Text(
                  '${l.onlinePrices} · ${context.bi(s.region.label)}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final (w, q) in web)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${w.store.label} · ${fmt.money(rat(w.price))}',
                    ),
                    subtitle: Text(
                      '${context.bi(w.product)}\n${isoDay(w.seen)}',
                    ),
                    trailing: IconButton(
                      tooltip: l.openPage,
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => openLink(context, ref, Uri.parse(w.url)),
                    ),
                    onTap: () => Navigator.pop(context, _PriceResult(q, w.url)),
                  ),
                Text(
                  l.onlinePricesNotice(WebPrice.days),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
              ],
              if (others.isNotEmpty) ...[
                Text(l.searchAt, style: Theme.of(context).textTheme.titleSmall),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final x in others)
                      ActionChip(
                        avatar: const Icon(Icons.open_in_new, size: 18),
                        label: Text(x.label),
                        onPressed: () => openLink(
                          context,
                          ref,
                          priceSearch(
                            context.bi(item.label),
                            s.region,
                            s.city,
                            at: x,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                onPressed: () => openLink(
                  context,
                  ref,
                  priceSearch(context.bi(item.label), s.region, s.city),
                ),
                icon: const Icon(Icons.travel_explore),
                label: Text(l.searchOnline),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _unit == null
                      ? l.pricePerPackage
                      : l.pricePerUnit(_unit.symbol(context.lang)),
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
              if (history.isNotEmpty) ...[
                Text(
                  l.priceHistory,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final r in history)
                  Text(
                    [
                      isoDay(r.quote.date),
                      unitPriceText(r.quote, fmt),
                      if (r.quote.supplier.isNotEmpty) r.quote.supplier,
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_old != null)
          TextButton(
            onPressed: () => Navigator.pop(context, const _PriceResult(null)),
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
