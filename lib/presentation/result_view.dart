import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'widgets.dart';

/// Résultat explicable : achat, net, pertes, formule et hypothèses.
class ResultView extends StatelessWidget {
  const ResultView(this.result, {super.key, required this.fmt, this.stale});
  final EstimateResult result;
  final Fmt fmt;
  final Bi? stale;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (stale != null)
        Notice(
          context.l.staleResult(context.bi(stale!)),
          icon: Icons.sync_problem,
          error: true,
        ),
      for (final l in result.lines) _LineCard(l, fmt),
      for (final w in result.warnings)
        Notice(context.bi(w), icon: Icons.warning_amber),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          context.l.formulaVersion(result.calculatorId, result.version),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

class _LineCard extends StatelessWidget {
  const _LineCard(this.line, this.fmt);
  final EstimateLine line;
  final Fmt fmt;

  @override
  Widget build(BuildContext context) {
    final l = context.l, t = Theme.of(context).textTheme;
    String q(Quantity v) =>
        fmt.quantity(v, liquid: Fmt.isLiquid(line.materialId));
    final size = line.packageSize;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(context.bi(line.label)),
        subtitle: Text(
          fmt.purchase(line),
          style: t.headlineSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, l.netQuantity, q(line.net)),
          _row(context, l.waste, fmt.percent(line.waste)),
          _row(context, l.grossQuantity, q(line.gross)),
          if (size != null) _row(context, l.packageSize, q(size)),
          if (size != null) _row(context, l.purchased, q(line.purchased)),
          if (size == null && line.gross.dimension != Dimension.scalar)
            Text(l.noPackage, style: t.bodySmall),
          const Divider(),
          Text(l.formula, style: t.labelLarge),
          Text(context.bi(line.formula)),
          if (line.assumptions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(l.assumptions, style: t.labelLarge),
            for (final a in line.assumptions) Text('• ${context.bi(a)}'),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String k, String v) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(k)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}
