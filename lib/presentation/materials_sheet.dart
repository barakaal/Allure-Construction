import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/pricing.dart';
import '../application/providers.dart';
import '../data/material_lists.dart';
import 'format.dart';
import 'home_page.dart';
import 'price_sheet.dart';
import 'widgets.dart';

/// Matériaux et coût d'un plan, recalculés à chaque modification du dessin.
Future<void> showMaterials(
  BuildContext context,
  String projectId, {
  String? planId,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _MaterialsSheet(projectId, planId, GoRouter.of(context)),
);

class _MaterialsSheet extends ConsumerStatefulWidget {
  const _MaterialsSheet(this.projectId, this.planId, this.router);
  final String projectId;
  final String? planId;
  final GoRouter router;
  @override
  ConsumerState<_MaterialsSheet> createState() => _MaterialsSheetState();
}

class _MaterialsSheetState extends ConsumerState<_MaterialsSheet> {
  late String? _planId = widget.planId;

  @override
  Widget build(BuildContext context) {
    final l = context.l, fmt = fmtOf(context, ref);
    final b = ref.watch(projectProvider(widget.projectId)).value;
    final rows = [
      for (final p in b?.plans ?? const [])
        if (b!.drawn[p.id]!.rooms.isNotEmpty) p,
    ];
    if (b == null || rows.isEmpty) return const SizedBox(height: 200);
    final row = rows.where((p) => p.id == _planId).firstOrNull ?? rows.first;
    final settings = ref.watch(settingsProvider);
    final pricing = Pricing(b, settings), lists = b.listsFor(row.id);
    final (cost, missing) = pricing.cost(lists);
    final choices = b.choices[row.id] ?? const ListChoices();
    void choose(ListChoices c) =>
        ref.read(repositoryProvider).saveChoices(row.id, c);
    final offered = [
      for (final x in lists)
        if (!x.included && !x.spec!.preset) x,
    ];
    final text = Theme.of(context).textTheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .85,
      maxChildSize: .95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(l.materialsFromPlan, style: text.titleLarge),
          if (rows.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final p in rows)
                  ChoiceChip(
                    label: Text(p.name),
                    selected: p.id == row.id,
                    onSelected: (_) => setState(() => _planId = p.id),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.simulatedCost, style: text.bodyMedium),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      fmt.money(cost),
                      style: text.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (missing > 0) Text(l.unpriced(missing)),
                  const SizedBox(height: 8),
                  ActionChip(
                    avatar: const Icon(Icons.place_outlined),
                    label: Text(
                      settings.city.isEmpty
                          ? context.bi(settings.region.label)
                          : '${settings.city}, ${context.bi(settings.region.label)}',
                    ),
                    tooltip: l.regionPick,
                    onPressed: () => showRegion(context),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          for (final x in lists)
            if (x.included || x.spec!.preset)
              _card(context, x, pricing, choices, choose, fmt),
          if (offered.isNotEmpty) ...[
            SectionTitle(l.addAlso),
            Wrap(
              spacing: 8,
              children: [
                for (final x in offered)
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: Text(x.title(context.lang)),
                    onPressed: () =>
                        choose(choices.list(x.spec!.key, included: true)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(l.materialsFromPlanHint, style: text.bodySmall),
          if (settings.simulatePrices) ...[
            const SizedBox(height: 4),
            Text(
              l.onlinePricesNotice(isoDay(WebPrice.seen)),
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context,
    MaterialList x,
    Pricing pricing,
    ListChoices choices,
    ValueChanged<ListChoices> choose,
    Fmt fmt,
  ) {
    final l = context.l, name = x.title(context.lang);
    final (cost, missing) = pricing.cost([x]);
    final lines = x.result?.lines ?? const <EstimateLine>[];
    final summary = !x.included
        ? null
        : x.problem != null
        ? context.bi(x.problem!)
        : [
            if (cost.signum > 0) fmt.money(cost),
            if (missing > 0) l.unpriced(missing),
          ].join(' · ');
    final heading = Text(name);
    final sub = summary == null || summary.isEmpty ? null : Text(summary);
    final icon = Icon(familyIcon(x.calculator.family));
    final toggle = x.custom
        ? null
        : Semantics(
            label: l.includeList(name),
            child: Switch(
              value: x.included,
              onChanged: (v) => choose(choices.list(x.spec!.key, included: v)),
            ),
          );
    if (!x.included) {
      return Card(
        child: ListTile(leading: icon, title: heading, trailing: toggle),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey(x.id),
        leading: icon,
        title: heading,
        subtitle: sub,
        trailing: toggle,
        initiallyExpanded: x.problem != null,
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            _line(context, line, x, pricing, choices, choose, fmt),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (x.custom)
                TextButton(
                  onPressed: () => _reset(context, x),
                  child: Text(l.backToAuto),
                ),
              if (x.custom || planParams(x.calculator).isNotEmpty)
                TextButton.icon(
                  onPressed: () => _adjust(context, x),
                  icon: const Icon(Icons.tune),
                  label: Text(x.problem != null ? l.complete : l.adjust),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context,
    EstimateLine line,
    MaterialList x,
    Pricing pricing,
    ListChoices choices,
    ValueChanged<ListChoices> choose,
    Fmt fmt,
  ) {
    final l = context.l, counted = !x.without.contains(line.materialId);
    final item = PurchaseItem.of(line), quote = pricing.quoteFor(item);
    final cost = counted ? quote?.costOf(item) : null;
    final own = pricing.isOwn(item);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        semanticLabel: l.includeList(context.bi(line.label)),
        value: counted,
        onChanged: (v) =>
            choose(choices.material(line.materialId, included: v!)),
      ),
      title: Text(context.bi(line.label)),
      subtitle: Text(
        [
          fmt.purchase(line),
          if (cost != null)
            own ? quote!.supplier : l.priceSource(quote!.supplier),
        ].where((s) => s.isNotEmpty).join('\n'),
      ),
      trailing: counted
          ? TextButton(
              onPressed: () => editPrice(context, ref, pricing, item, fmt),
              child: Text(cost == null ? l.addPrice : fmt.money(cost)),
            )
          : null,
    );
  }

  void _adjust(BuildContext context, MaterialList x) {
    Navigator.pop(context);
    final base = '/project/${widget.projectId}/estimate';
    widget.router.go(
      x.custom
          ? '$base/${x.row!.id}'
          : Uri(
              path: '$base/new',
              queryParameters: {
                'calc': x.calculatorId,
                'plan': x.plan!.id,
                'list': x.spec!.key,
              },
            ).toString(),
    );
  }

  Future<void> _reset(BuildContext context, MaterialList x) async {
    final l = context.l;
    if (await confirm(
      context,
      title: l.backToAuto,
      message: l.backToAutoHint(x.title(context.lang)),
      action: l.backToAuto,
    )) {
      await ref.read(repositoryProvider).deleteEstimate(x.row!.id);
    }
  }
}
