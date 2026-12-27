import 'package:allure_construction/application/settings.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  late String project, ground;
  Future<void> seed(ProjectRepository r) async {
    (project, ground) = await seedHouse(r);
  }

  Future<ProjectBundle> load(Harness h) =>
      h.run(() async => (await h.repo.loadProject(project))!);

  Future<Shell> shell(Harness h) async =>
      (await load(h)).plans.singleWhere((p) => p.id == ground).plan.shell;

  Future<void> open(Harness h) async {
    await h.tapText('Maison Tremblay');
    await h.tapText('Voir la maison en 3D');
    await h.tapText('Fondation');
  }

  testWidgets('fondation : mode, profondeur au doigt, gel et hiver', (t) async {
    final h = await Harness.start(t, seed: seed);
    await open(h);
    await h.shot('fondation_vide');
    await h.tapText('Vide sanitaire');
    expect((await shell(h)).foundation!.type, FoundationType.crawl);
    await h.shot('fondation_vide_sanitaire');

    // Glisser l'étiquette vers le bas creuse, sans défiler la feuille.
    final before = (await shell(h)).foundation!.depth;
    final grip = find.textContaining(RegExp(r'^Profondeur \d'));
    await h.reveal(grip);
    await t.drag(grip, const Offset(0, 30));
    await h.settle();
    final after = (await shell(h)).foundation!.depth;
    expect(after, greaterThan(before));
    expect((after / rat('254/10000')).isInteger, isTrue);

    await h.tap(find.textContaining('Gel : '));
    await h.enter('v', '72');
    await h.tapText('OK');
    expect((await shell(h)).foundation!.frost, rat('18288/10000'));
    await h.tapText('Couvertures isolantes');
    await h.tap(find.byTooltip('Un jour de moins'));
    final f = (await shell(h)).foundation!;
    expect((f.winter, f.days), (WinterMode.blankets, 6));
    await h.tapText('Descendre jusqu’au gel');
    expect((await shell(h)).foundation!.depth, rat('18288/10000'));
    await h.shot('fondation_hiver');
    // La liste de matériaux du plan suit le dessin.
    final lists = (await load(h)).lists.map((x) => x.calculatorId).toSet();
    expect(
      lists,
      containsAll([
        'foundation_build',
        'foundation_earth',
        'foundation_winter',
      ]),
    );
    await h.tapText('Autres dimensions');
    await h.reveal(find.textContaining('Maille d’armature'));
    await h.shot('fondation_dimensions');
    await h.tapText('Retirer la fondation');
    expect((await shell(h)).foundation, isNull);
    await h.stop();
  });

  testWidgets('fondation : creuser un sous-sol garde le plan', (t) async {
    final h = await Harness.start(t, seed: seed);
    await open(h);
    await h.tapText('Dalle monolithique');
    await h.tapText('Sous-sol');
    await h.tapText('Ajouter le sous-sol');
    final b = await load(h);
    expect(b.plans, hasLength(2));
    final low = b.plans.singleWhere((p) => p.id != ground).plan;
    expect(low.shell.role, LevelRole.basement);
    expect(low.shell.base, FoundationType.full);
    final up = b.plans.singleWhere((p) => p.id == ground).plan;
    expect(up.shell.foundation!.type, FoundationType.slab);
    // Le béton n'est compté qu'une fois, au niveau le plus bas.
    expect(
      b.lists.where((x) => x.calculatorId == 'foundation_build'),
      hasLength(1),
    );
    await h.shot('fondation_sous_sol');
    await h.stop();
  });

  testWidgets('toit : fermes, membrane et travaux d’hiver', (t) async {
    final h = await Harness.start(t, seed: seed);
    await h.tapText('Maison Tremblay');
    await h.tapText('Voir la maison en 3D');
    await h.tapText('Toit');
    expect(find.text('Brique'), findsNothing);
    await h.tapText('Deux versants');
    await h.tapText('Fermes');
    await h.shot('toit');
    await h.tapText('Membrane contre la glace');
    await h.tapText('Travaux d’hiver');
    final r = (await shell(h)).roof!;
    expect((r.framing, r.ice, r.winter), (RoofFraming.trusses, true, true));
    await h.shot('toit_hiver');
    // Changer la forme garde le mode de construction.
    await h.tapText('Quatre versants');
    expect((await shell(h)).roof!.framing, RoofFraming.trusses);
    await h.stop();
  });

  testWidgets('anglais, grand écran', (t) async {
    final h = await Harness.start(
      t,
      seed: seed,
      size: const Size(690, 830),
      settings: const AppSettings(language: 'en'),
    );
    await h.tapText('Maison Tremblay');
    await h.tapText('See the house in 3D');
    await h.tapText('Foundation');
    await h.tapText('Concrete piers');
    await h.shot('fondation_piliers_en');
    expect((await shell(h)).foundation!.type, FoundationType.piers);
    await h.stop();
  });
}
