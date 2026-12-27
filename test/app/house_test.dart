import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/house_page.dart';
import 'package:allure_construction/presentation/plan_editor_page.dart';
import 'package:allure_construction/presentation/plan_painter.dart';
import 'package:allure_construction/presentation/plan_thumb.dart';
import 'package:allure_construction/presentation/walk.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  late String project, ground;
  Future<void> seed(ProjectRepository r) async {
    (project, ground) = await seedHouse(r);
  }

  /// Même maison, avec un escalier et un étage.
  Future<void> tall(ProjectRepository r) async {
    await seed(r);
    var p = (await r.loadPlan(ground))!.plan;
    p = p.addItem(
      newItem(itemType('stairs_u'), p).copyWith(at: Pt(rat(2), rat(2))),
    );
    await r.savePlan(ground, p);
    await r.createPlan(project, 'Étage', plan: levelFrom(p, LevelCopy.rooms));
  }

  Future<List<(String, Plan)>> plans(Harness h) => h.run(() async {
    final b = await h.repo.watchProject(project).first;
    return [for (final p in b!.plans) (p.name, p.plan)];
  });

  testWidgets('ajouter un étage reprend le niveau du dessous', (t) async {
    final h = await Harness.start(t, seed: seed);
    await h.tapText('Maison Tremblay');
    await h.tapText('Ajouter un niveau');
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

  testWidgets('visiter : monter à l’étage par l’escalier, puis sortir', (
    t,
  ) async {
    final h = await Harness.start(t, seed: tall);
    await h.tapText('Maison Tremblay');
    await h.tapText('Voir la maison en 3D');
    // Les étages, écartés au départ, se referment puis s'écartent.
    await h.tap(find.byTooltip('Écarter les étages'));
    await h.tap(find.byTooltip('Écarter les étages'));
    expect(t.takeException(), isNull);
    await h.tapText('Visiter la maison');
    final up = find.text('Monter · Étage');
    expect(up, findsOneWidget);
    await t.tap(up);
    for (var i = 0; i < 200 && up.evaluate().isNotEmpty; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await h.settle();
    expect(find.text('Descendre · Rez-de-chaussée'), findsOneWidget);
    await h.tapText('Quitter la visite');
    expect(find.text('Visiter la maison'), findsOneWidget);
    await h.stop();
  });

  testWidgets('tous les étages sur un plan : toucher une pièce y fait entrer', (
    t,
  ) async {
    final h = await Harness.start(t, seed: tall);
    await h.tapText('Maison Tremblay');
    await h.tapText('Voir la maison en 3D');
    ChoiceChip chip(String s) =>
        t.widget(find.widgetWithText(ChoiceChip, s).first);
    // Une maison à étages s'ouvre avec ses niveaux l'un sur l'autre.
    expect(chip('Étages superposés').selected, isTrue);
    await h.tapText('Côte à côte');
    final all = await plans(h);
    final house = Building([for (final (n, p) in all) (n, n, p)]);
    final painter = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<HousePainter>()
        .single;
    final flat = painter.house.flat!,
        box = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HousePainter,
        );
    expect(
      flat.plan.rooms.length,
      all.fold(0, (n, p) => n + p.$2.rooms.length),
    );
    // Une pièce de l'étage, dans le plan réuni.
    final (room, _) = flat.rooms.last;
    final (level, own) = flat.origin(room.id);
    expect(level, 1);
    final c = RoomCenter.of(flat.plan, room);
    final at = painter.camera.project(V3(c.dx, c.dy, 0), t.getSize(box))!;
    await t.tapAt(t.getTopLeft(box) + at);
    await h.settle();
    expect(find.text('Quitter la visite'), findsOneWidget);
    expect(chip(house.levels[1].name).selected, isTrue);
    expect(chip(own.name).selected, isTrue);
    // Le petit plan ramène au rez-de-chaussée, première case en bas à gauche.
    final mini = find.bySemanticsLabel(
      'Plan de la maison : touchez une pièce pour y aller',
    );
    final r = t.getRect(mini);
    await t.tapAt(r.bottomLeft + const Offset(14, -14));
    await h.settle();
    expect(chip('Rez-de-chaussée').selected, isTrue);
    await h.tapText('Quitter la visite');
    expect(chip('Côte à côte').selected, isTrue);
    await h.tapText('Toute la maison');
    expect(t.takeException(), isNull);
    await h.stop();
  });

  testWidgets('projet : une seule maison, ses étages dedans; pièces réunies', (
    t,
  ) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        await tall(r);
        // Une pièce dessinée par erreur dans son propre plan.
        await r.createPlan(
          project,
          'Bureau',
          plan: Plan.empty.addRectangle(
            name: 'Bureau',
            length: ft(9),
            width: ft(12),
            height: ft(8),
            thickness: inch('9/2'),
          ),
        );
      },
    );
    await h.tapText('Maison Tremblay');
    expect(find.byType(PlanCard), findsOneWidget);
    expect(find.byType(HouseThumb), findsOneWidget);
    expect(find.textContaining('3 étages · 5 pièces'), findsOneWidget);
    final top = t.getTopLeft(find.text('Étage')).dy;
    expect(t.getTopLeft(find.text('Rez-de-chaussée')).dy, greaterThan(top));

    final row = find.ancestor(
      of: find.text('Bureau'),
      matching: find.byType(ListTile),
    );
    await h.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
    );
    await h.tapText('Mettre sur l’étage « Rez-de-chaussée »');
    await h.tapText('Annuler');
    expect(await plans(h), hasLength(3));
    await h.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
    );
    await h.tapText('Mettre sur l’étage « Rez-de-chaussée »');
    await h.tapText('Réunir');
    final all = await plans(h);
    expect([for (final p in all) p.$1], ['Rez-de-chaussée', 'Étage']);
    expect(all.first.$2.rooms.values.last.name, 'Bureau');
    // L'état d'avant est archivé.
    final old = await h.run(() => h.repo.watchRevisions(ground).first);
    expect(old, hasLength(1));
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

  testWidgets('réseaux : calque 2D, vue structure et métré', (t) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        await seed(r);
        var p = (await r.loadPlan(ground))!.plan;
        for (final (type, x, y) in [
          ('panel', 1, 1),
          ('outlet', 3, 2),
          ('water_main', 1, 2),
          ('sink_cabinet', 3, 1),
        ]) {
          p = p.addItem(
            placeItem(
              p,
              newItem(itemType(type), p),
              Pt(rat(x), rat(y)),
              step: rat('1/100'),
            ),
          );
        }
        await r.savePlan(ground, p);
      },
    );
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    await h.tap(find.byTooltip('Câbles, tuyaux et conduits'));
    expect(t.takeException(), isNull);
    await h.tapText('Structure');
    for (final x in [
      'Électricité',
      'Plomberie',
      'Chauffage et climatisation',
    ]) {
      await h.tap(find.widgetWithText(FilterChip, x));
    }
    expect(find.text('Câble électrique'), findsOneWidget);
    // Colonne d'évacuation absente : dit, jamais inventé.
    expect(find.textContaining('colonne d’évacuation'), findsWidgets);
    await h.stop();
  });

  testWidgets('escalier intégré à la structure : bouton, limons, matériaux', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final h = await Harness.start(
      t,
      seed: (r) async {
        await seed(r);
        final p = (await r.loadPlan(ground))!.plan;
        await r.savePlan(
          ground,
          p.addItem(newItem(itemType('stairs_l'), p).copyWith(at: Pt.of(2, 2))),
        );
      },
    );
    Future<Item> stairs() async =>
        (await plans(h)).single.$2.items.values
            .firstWhere((i) => i.type == 'stairs_l');
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    final canvas = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PlanPainter,
    );
    final painter = (t.widget(canvas) as CustomPaint).painter! as PlanPainter;
    await t.tapAt(
      t.getTopLeft(canvas) + painter.view.toScreen(toOffset(Pt.of(2, 2))),
    );
    await h.settle();
    expect((await stairs()).stringers, isNull);
    await h.tapText('Structurel');
    final n = (await stairs()).stringers!;
    await h.tapText('Détails');
    await h.tap(find.byTooltip('Un limon de plus'));
    expect((await stairs()).stringers, n + 1);
    expect(find.text('Bois restant sous les entailles'), findsOneWidget);
    for (final g in [androidTapTargetGuideline, labeledTapTargetGuideline]) {
      await expectLater(t, meetsGuideline(g));
    }
    await h.tapText('Structure');
    await h.tapText('Limon d’escalier');
    expect(find.textContaining('2x12'), findsWidgets);
    await h.tap(find.byTooltip('Fermer'));
    await h.tap(find.byTooltip('Matériaux du plan'));
    await h.tapText('Escaliers de charpente');
    expect(t.takeException(), isNull);
    await h.stop();
    handle.dispose();
  });

  testWidgets('un escalier posé fait partie de la structure; un ancien aussi, '
      'sur demande', (t) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        await seed(r);
        final p = (await r.loadPlan(ground))!.plan;
        await r.savePlan(
          ground,
          p.addItem(newItem(itemType('stairs_l'), p).copyWith(at: Pt.of(2, 2))),
        );
      },
    );
    Future<List<Item>> stairs() async => [
      for (final i in (await plans(h)).single.$2.items.values)
        if (isStairs(i.type)) i,
    ];
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    // L'ancien ne change pas tout seul.
    expect((await stairs()).single.stringers, isNull);
    await h.tapText('Structure');
    await h.tapText('Intégrer l’escalier à la structure');
    expect((await stairs()).single.stringers, isNotNull);
    expect(find.text('Intégrer l’escalier à la structure'), findsNothing);
    expect(find.text('Limon d’escalier'), findsOneWidget);
    await h.tapText('2D');
    await h.tapText('Objets');
    await t.enterText(find.byType(TextField).last, 'escalier droit');
    await h.settle();
    await h.tapText('Escalier droit');
    await h.tapText('Placer au centre');
    final all = await stairs();
    expect(all, hasLength(2));
    expect(all.every(isFramedStairs), isTrue);
    await h.stop();
  });

  for (final dark in [false, true]) {
    testWidgets('maison accessible (${dark ? 'sombre' : 'clair'})', (t) async {
      final handle = t.ensureSemantics();
      t.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      final h = await Harness.start(t, seed: tall);
      Future<void> check(String where) async {
        for (final g in [
          androidTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(t, meetsGuideline(g), reason: where);
        }
      }

      await h.tapText('Maison Tremblay');
      await h.tapText('Voir la maison en 3D');
      await check('maison');
      await h.tapText('Visiter la maison');
      await check('visite');
      await h.tapText('Quitter la visite');
      await h.tapText('Extérieur');
      await check('extérieur');
      await t.tapAt(const Offset(200, 120));
      await h.settle();
      await h.tap(find.byTooltip('Retour'));
      await h.tapText('Tous les étages en plan');
      await check('étages');
      handle.dispose();
      await h.stop();
    });
  }

  testWidgets('maison : texte à 200 % sans débordement', (t) async {
    final h = await Harness.start(
      t,
      size: const Size(360, 740),
      textScale: 2,
      seed: tall,
    );
    await h.tapText('Maison Tremblay');
    await h.tapText('Tous les étages en plan');
    expect(t.takeException(), isNull);
    await h.tapText('Superposés');
    expect(t.takeException(), isNull);
    await h.tap(find.byTooltip('Retour'));
    await h.tapText('Voir la maison en 3D');
    expect(t.takeException(), isNull);
    await h.tapText('Visiter la maison');
    expect(t.takeException(), isNull);
    await h.tapText('Quitter la visite');
    await h.tapText('Extérieur');
    await h.tapText('Deux versants');
    expect(t.takeException(), isNull);
    await h.stop();
  });
}
