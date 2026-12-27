import 'package:allure_engine/allure_engine.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'widgets.dart';

/// Remesure la 3D construite par cet appareil et la compare au plan 2D.
Future<void> showDimensionCheck(BuildContext context, Plan plan, Fmt fmt) {
  final l = context.l;
  final checks = checkDimensions(
    plan,
    structure: structureModel(
      plan,
      Params.validate(framingCommonParams, const {}),
      layers: const {StructureLayer.walls},
    ).faces,
  );
  final bad = [
    for (final c in checks)
      if (!c.ok) c,
  ];
  final max = checks
      .where((c) => c.unit == Dimension.linear)
      .fold(0.0, (m, c) => c.deviation > m ? c.deviation : m);
  String mm(double v) =>
      fmt.number(rat((v * 1e6).round()) / rat(1000), decimals: 3);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(
        bad.isEmpty ? Icons.check_circle_outline : Icons.error_outline,
      ),
      title: Text(bad.isEmpty ? l.checkDimensionsOk : l.checkDimensionsBad),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(l.checkDimensionsCount(checks.length, mm(max))),
            for (final e in {
              for (final c in bad)
                c.what: bad.where((x) => x.what == c.what).length,
            }.entries)
              Text('${context.bi(e.key)} : ${e.value}'),
            const SizedBox(height: 8),
            Notice(l.checkDimensionsNote),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.ok),
        ),
      ],
    ),
  );
}
