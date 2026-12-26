import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/house_page.dart';
import 'package:allure_construction/presentation/plan_editor_page.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  late String project, ground;
  Future<void> seed(ProjectRepository r) async {
    (project, ground) = await seedHouse(r);
  }

  Future<List<(String, Plan)>> plans(Harness h) => h.run(() async {
    final b = await h.repo.watchProject(project).first;
    return [for (final p in b!.plans) (p.name, p.plan)];
  });

  testWidgets('ajouter un étage reprend le niveau du dessous', (t) async {
    final h = await Harness.start(t, seed: seed);
    await h.tapText('Maison Tremblay');
    await h.tapText('Nouveau plan');
    await h.tapText('Étage au-dessus');
    await h.tapText('Continuer');
    await h.tapText('OK');
    expect(find.byType(PlanEditorPage), findsOneWidget);
    expect(find.text('Étage 1'), findsOneWidget);
    final all = await plans(h);
    expect(all.last.$1, 'Étage 1');
    expect(all.last.$2.rooms.length, all.first.$2.rooms.length);
    expect(all.last.$2.shell.role, LevelRole.storey);
    // Le niveau du dessous est en filigrane; on peut le masquer.
    await h.tap(find.byTooltip('Niveau du dessous'));
    // Changer de niveau depuis le titre.
    await h.tapText('Étage 1');
    await h.tapText('Rez-de-chaussée');
    expect(find.text('Rez-de-chaussée'), findsOneWidget);
    expect(find.byTooltip('Niveau du dessous'), findsNothing);
    await h.stop();
  });

  testWidgets('maison : toit, revêtement, surfaces et calcul prérempli', (
    t,
  ) async {
    final h = await Harness.start(t, seed: seed);
    await h.tapText('Maison Tremblay');
    await h.tapText('Voir la maison en 3D');
    expect(find.byType(HousePage), findsOneWidget);
    await h.tapText('Extérieur');
    await h.tap(find.text('Brique').first);
    await h.tapText('Deux versants');
    await h.tap(find.byTooltip('Plus de pente'));
    var plan = (await plans(h)).single.$2;
    expect(plan.shell.cladding, 'brick');
    expect(plan.shell.roof!.type, RoofType.gable);
    expect(plan.shell.roof!.rise, rat(7));
    // L'état d'avant est archivé une seule fois.
    final revisions = await h.run(() => h.repo.watchRevisions(ground).first);
    expect(revisions, hasLength(1));
    await t.tapAt(const Offset(200, 120));
    await h.settle();
    await h.tapText('Surfaces');
    final roof = Building([('a', 'a', plan)]).roof(0)!;
    expect(find.text('Toit, surface réelle'), findsOneWidget);
    await h.tapText('Toiture');
    // Les mesures relevées arrivent dans le formulaire.
    final field = t.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('param-area')),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
    );
    final shown = double.parse(field.controller!.text.replaceAll(',', '.'));
    expect(
      shown,
      closeTo(
        Quantity(
          roof.projected,
          Dimension.area,
        ).inUnit(Unit.squareFoot).toDouble(),
        .01,
      ),
    );
    await h.stop();
  });

  testWidgets('une copie de plan ne s’empile pas', (t) async {
    final h = await Harness.start(t, seed: seed);
    await h.tapText('Maison Tremblay');
    await t.tap(find.byIcon(Icons.more_vert).first);
    await h.settle();
    await h.tapText('Dupliquer');
    final all = await plans(h);
    expect(all.last.$2.shell.role, LevelRole.separate);
    expect(
      Building([for (final (n, p) in all) (n, n, p)]).levels,
      hasLength(1),
    );
    await h.stop();
  });
}
