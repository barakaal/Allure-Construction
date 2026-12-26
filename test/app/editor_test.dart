import 'dart:math' as math;

import 'package:allure_construction/application/plan_editor.dart';
import 'package:allure_construction/application/plan_tools.dart';
import 'package:allure_construction/application/settings.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/elevation_view.dart';
import 'package:allure_construction/presentation/plan_painter.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Quantity _ft(num n) => Quantity.of('$n', Unit.foot);
double _m(num feet) => _ft(feet).si.toDouble();

V3 _on(num x, num y, [num z = 0]) => V3(_m(x), _m(y), _m(z));

/// Pièce de 12 × 10 pi tracée au doigt depuis l'origine.
(PlanEditor, PlanTools) _drawn() {
  final e = PlanEditor(Plan.empty, onCommit: (_) {});
  final t = PlanTools(e);
  e.use(EditorTool.room);
  t
    // Les axes : une demi-épaisseur de mur hors de l'intérieur visé.
    ..begin(-.05, -.06)
    ..draw(_m(12) + .06, _m(10) + .05, .1);
  expect(e.previewing, isTrue);
  expect(e.committed.rooms, isEmpty);
  expect(t.finish(keep: true), isNull);
  return (e, t);
}

Opening _only(PlanEditor e) => e.plan.openings.values.single;

void main() {
  group('outils', () {
    test('tracer une pièce, aimantée, puis la sélectionner', () {
      final (e, _) = _drawn();
      final r = e.plan.rooms.values.single;
      expect(e.tool, EditorTool.select);
      expect(e.selection, Selection(room: r.id));
      final s = [
        for (final w in e.plan.wallsOf(r)) e.plan.sideLength(r.id, w.id),
      ];
      expect(s, [_ft(12), _ft(10), _ft(12), _ft(10)]);
      e.undo();
      expect(e.plan.rooms, isEmpty);
    });

    test('abandonner un tracé ne change rien', () {
      final e = PlanEditor(Plan.empty, onCommit: (_) => fail('validé'));
      final t = PlanTools(e);
      e.use(EditorTool.room);
      t
        ..begin(0, 0)
        ..draw(3, 3, .1);
      expect(t.finish(keep: false), isNull);
      expect(e.plan.rooms, isEmpty);
      expect(e.canUndo, isFalse);
    });

    test('contour libre en L', () {
      final e = PlanEditor(Plan.empty, onCommit: (_) {});
      final t = PlanTools(e);
      e.use(EditorTool.outline);
      for (final (x, y) in [
        (0, 0),
        (12, 0),
        (12, 6),
        (6, 6),
        (6, 12),
        (0, 12),
      ]) {
        expect(t.tap(_m(x) + .01, _m(y) - .01, .1), isNull);
      }
      expect(e.points.length, 6);
      expect(t.tap(0, 0, .1), isNull);
      expect(e.plan.rooms.values.single.nodeIds.length, 6);
    });

    test('cloison tracée à main levée', () {
      final (e, t) = _drawn();
      e.use(EditorTool.partition);
      t
        ..begin(_m(6), _m(1))
        ..draw(_m(6) + .02, _m(9), .1);
      expect(t.finish(keep: true), isNull);
      expect(e.plan.rooms.length, 2);
    });

    test('glisser et étirer une ouverture', () {
      final (e, t) = _drawn();
      final wall = e.plan.wallsOf(e.plan.rooms.values.single).first;
      e.use(
        EditorTool.opening,
        opening: openingStyles.firstWhere((s) => s.kind == OpeningKind.window),
      );
      expect(t.tap(_m(6), 0, .1), isNull);
      final o = _only(e);
      expect((o.wallId, e.selection.opening), (wall.id, o.id));

      // Déplacée d'un pied vers la droite et de six pouces vers le haut.
      t
        ..grab(Handle(HandleKind.body, _on(6, 0, 4)), _on(6, 0, 4))
        ..drag(_on(7, 0, 4.5))
        ..drop(keep: true);
      expect(_only(e).offset - o.offset, _ft(1).si);
      expect(_only(e).sill - o.sill, Quantity.of(6, Unit.inch).si);

      // Bord droit étiré : le bord gauche ne bouge pas.
      final before = _only(e);
      final h = handlesOf(
        e.plan,
        e.selection,
      ).firstWhere((h) => h.kind == HandleKind.openingEnd);
      t
        ..grab(h, h.at)
        ..drag(h.at + _on(1, 0))
        ..drop(keep: true);
      expect(_only(e).offset, before.offset);
      expect(_only(e).width - before.width, _ft(1).si);

      // Posée sur un autre mur.
      t
        ..grab(Handle(HandleKind.body, _on(7, 0)), _on(7, 0))
        ..drag(_on(12, 5))
        ..drop(keep: true);
      expect(_only(e).wallId, isNot(wall.id));
      expect(e.selection.wall, _only(e).wallId);
    });

    test('tirer un mur et le plafond', () {
      final (e, t) = _drawn();
      final r = e.plan.rooms.values.single;
      final south = e.plan.wallsOf(r).first;
      e.select(Selection(room: r.id, wall: south.id));
      t
        ..grab(Handle(HandleKind.body, _on(6, 0)), _on(6, 0))
        ..drag(_on(6.4, -2))
        ..drop(keep: true);
      expect(e.plan.sideLength(r.id, e.plan.wallsOf(r)[1].id), _ft(12));
      final top = handlesOf(
        e.plan,
        e.selection,
      ).firstWhere((h) => h.kind == HandleKind.ceiling);
      t
        ..grab(top, top.at)
        ..drag(top.at + _on(0, 0, 1))
        ..drop(keep: true);
      expect(e.plan.rooms.values.single.ceilingHeight, _ft(9).si);
    });

    test('poser, déplacer, étirer, tourner et dupliquer un objet', () {
      final (e, t) = _drawn();
      e.use(EditorTool.item, item: itemType('sofa'));
      expect(t.tap(_m(6), _m(5), .1), isNull);
      Item item() => e.plan.items[e.selection.item]!;
      final start = item();
      t
        ..grab(Handle(HandleKind.body, _on(6, 5)), _on(6, 5))
        ..drag(_on(6.5, 5.5))
        ..drop(keep: true);
      expect(item().at, isNot(start.at));
      final right = handlesOf(
        e.plan,
        e.selection,
      ).firstWhere((h) => h.kind == HandleKind.itemRight);
      final f = ItemFrame(item());
      final width = item().width;
      t
        ..grab(right, right.at)
        ..drag(right.at + V3(f.c * _m(1), f.s * _m(1), 0))
        ..drop(keep: true);
      expect(item().width - width, _ft(1).si);
      t.duplicate(item());
      expect(e.plan.items.length, 2);
      expect(e.selection.item, isNot(start.id));
    });

    test('geste impossible : raison donnée, plan intact', () {
      final (e, t) = _drawn();
      final before = e.committed;
      final south = e.plan.walls.keys.first;
      e.select(Selection(room: e.plan.rooms.keys.first, wall: south));
      t
        ..grab(Handle(HandleKind.body, _on(6, 0)), _on(6, 0))
        ..drag(_on(6, 14));
      expect(e.problem, isNotNull);
      t.drop(keep: true);
      expect(e.committed, same(before));
    });
  });

  group('scène 3D', () {
    test('projection et rayon sont réciproques', () {
      const size = Size(400, 700);
      for (final c in [
        const Camera3(target: V3(2, 3, 1)),
        const Camera3(target: V3(2, 3, 1.6), pitch: .1, walking: true),
      ]) {
        final p = c.eye + c.toEye * -4 + c.right * .4 + c.up * .3;
        final at = c.project(p, size)!;
        final q = c.onPlane(at, size, p, c.toEye)!;
        expect((q - p).dot(q - p), lessThan(1e-12));
      }
      expect(
        const Camera3().project(
          const Camera3().eye + const Camera3().toEye,
          size,
        ),
        isNull,
      );
    });

    test('la vue de dessus, puis la pièce du dessous, est touchée', () {
      final (e, t) = _drawn();
      e.use(EditorTool.item, item: itemType('sofa'));
      t.tap(_m(6), _m(5), .1);
      final id = e.plan.items.keys.single;
      var s = Scene3.finish(e.plan);
      final hit = s.pick(_on(6, 5, 30), const V3(0, 0, -1), (_) => true);
      expect(hit?.$1.ref, id);
      // Mise à jour partielle : seul l'objet déplacé est réinséré.
      final at = e.plan.items[id]!;
      e.apply((p) => p.updateItem(at.copyWith(at: Pt(at.at.x, _ft(3).si))));
      final next = Scene3.finish(e.plan, s);
      expect(next.extra.every((f) => f.ref == id), isTrue);
      expect(next.extra, isNotEmpty);
      final eye = _on(6, -20, 20);
      final shown = next.ordered(eye, (_) => true);
      expect(
        shown.map((f) => f.ref).toSet(),
        Scene3.finish(e.plan)
            .ordered(eye, (_) => true)
            .map((f) => f.ref)
            .toSet(),
      );
      s = next;
    });

    test('seuls les murs extérieurs devant l’œil sont escamotés', () {
      final (e, _) = _drawn();
      final w = e.plan.wallsOf(e.plan.rooms.values.single);
      expect(Scene3.finish(e.plan).cutWalls(_on(6, -20, 15)), {w.first.id});
      expect(Scene3.finish(e.plan).cutWalls(_on(6, 5, 15)), isEmpty);
    });
  });

  test('visite : on passe par la porte, pas à travers le mur', () {
    final (e, _) = _drawn();
    final south = e.plan.wallsOf(e.plan.rooms.values.single).first.id;
    final open = addOpeningAt(
      e.plan,
      openingStyles.firstWhere((s) => s.id == 'swing'),
      south,
      _ft(3).si,
      step: _ft(1).si,
    );
    final o = open.openings.values.single;
    final mid = (o.offset + o.end).toDouble() / 2;
    // Regard vers le sud, à 30 cm du mur.
    Camera3 at(double x) =>
        Camera3(target: V3(x, .3, 1.6), yaw: 0, pitch: 0, walking: true);
    final through = walkStep(open, at(mid), .5).target;
    final back = walkStep(open, at(mid), -.5).target;
    // Un seul des deux sens traverse, et seulement devant la porte.
    expect(math.min(through.y, back.y), lessThan(0));
    final m = at(_m(9));
    expect(walkStep(open, m, .5).target.y, greaterThan(0));
    expect(walkStep(open, m, -.5).target.y, greaterThan(0));
    // Sans porte, rien ne retient.
    expect(
      math.min(
        walkStep(e.plan, m, .5).target.y,
        walkStep(e.plan, m, -.5).target.y,
      ),
      lessThan(0),
    );
  });

  test('glisser une pièce près d’une autre les accole', () {
    final (e, t) = _drawn();
    final a = e.plan.rooms.keys.single;
    e
      ..apply(
        (p) => p.addRectangle(
          name: 'B',
          length: _ft(8),
          width: _ft(10),
          height: _ft(8),
          thickness: PlanTools.thickness,
          origin: Pt.of(6, 0),
        ),
      )
      ..use(EditorTool.select);
    final b = e.plan.rooms.keys.firstWhere((k) => k != a);
    var ticks = 0;
    t.onTick = () => ticks++;
    e.select(Selection(room: b));
    final x = e.plan.wallLength(e.plan.wallsOf(e.plan.rooms[a]!).first);
    t
      ..grab(const Handle(HandleKind.body, V3(7, 1, 0)), const V3(7, 1, 0))
      ..drag(V3(7 + x.toDouble() - 6 + .1, 1.05, 0))
      ..drop(keep: true);
    int shared() => e.plan.walls.values
        .where((w) => e.plan.roomsOf(w.id).length == 2)
        .length;
    expect(shared(), 1);
    expect(ticks, 2);
    e.undo();
    expect(shared(), 0);
  });

  group('écrans', () {
    Finder canvas() => find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PlanPainter,
    );
    Finder view() => find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is Scene3Painter,
    );

    /// Touche le mur [id] sur le dessin, près d'un coin, et l'ouvre de face.
    Future<void> front(WidgetTester t, Harness h, String id) async {
      final p = (t.widget(canvas()) as CustomPaint).painter! as PlanPainter;
      final plan = p.scene.plan, w = plan.walls[id]!;
      final spot = Offset.lerp(
        toOffset(plan.start(w)),
        toOffset(plan.end(w)),
        .15,
      )!;
      await t.tapAt(t.getTopLeft(canvas()) + p.view.toScreen(spot));
      await h.settle();
      await h.tapText('Vue de face');
    }

    testWidgets('dessiner, meubler et poser un objet, conservés', (t) async {
      late String plan;
      final h = await Harness.start(
        t,
        seed: (r) async {
          final p = await r.createProject('P');
          plan = await r.createPlan(p, 'RDC');
        },
      );
      Future<Plan> saved() async =>
          (await h.run(() => h.repo.loadPlan(plan)))!.plan;
      await h.tapText('P');
      await h.tapText('RDC');
      await h.tapText('Tracer un rectangle');
      final c = t.getCenter(canvas());
      await t.dragFrom(c - const Offset(120, 90), const Offset(240, 200));
      await h.settle();
      expect((await saved()).rooms.length, 1);

      await h.tapText('Objets');
      await h.tapText('Îlot de cuisine');
      await h.tapText('Placer au centre');
      expect((await saved()).items.values.single.type, 'island');
      expect(find.text('Dupliquer'), findsOneWidget);

      await h.tapText('Porte');
      await h.tapText('Porte double');
      await t.tapAt(c + const Offset(0, 110));
      await h.settle();
      expect((await saved()).openings.values.single.style, 'double');
      await h.stop();
    });

    testWidgets('vue de face : déplacer une fenêtre, partager l’image', (
      t,
    ) async {
      late String plan;
      final h = await Harness.start(
        t,
        seed: (r) async => plan = (await seedHouse(r)).$2,
      );
      Future<Opening> window() async =>
          (await h.run(() => h.repo.loadPlan(plan)))!.plan.openings.values
              .firstWhere((o) => o.kind == OpeningKind.window);
      await h.tapText('Maison Tremblay');
      await h.tapText('Rez-de-chaussée');
      final before = await window();
      await front(t, h, before.wallId);
      final face = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ElevationPainter,
      );
      final f = (t.widget(face) as CustomPaint).painter! as ElevationPainter;
      final mid = f.view.toScreen(
        Offset(
          (before.offset + before.end).toDouble() / 2,
          (before.sill + before.top).toDouble() / 2,
        ),
      );
      await t.timedDragFrom(
        t.renderObject<RenderBox>(face).localToGlobal(mid),
        Offset(0, _m(1) * f.view.scale),
        const Duration(milliseconds: 300),
      );
      await h.settle();
      final after = await window();
      expect(
        after.sill.toDouble(),
        closeTo(before.sill.toDouble() - _m(1), .02),
      );
      expect(after.offset, before.offset);
      await h.tap(find.byTooltip('Voir l’ossature'));
      expect(find.text('Ossature indicative, non certifiée.'), findsOneWidget);
      await h.tap(find.byTooltip('Mur de droite'));
      await h.tap(find.byTooltip('Quitter la vue de face'));
      expect(canvas(), findsOneWidget);

      await h.menu('Partager l’image');
      for (var i = 0; i < 20 && h.gateway.shared.isEmpty; i++) {
        await h.settle();
      }
      expect(h.gateway.shared['Rez-de-chaussée.png']!.sublist(1, 4), [
        80, 78, 71, //
      ]);
      await h.stop();
    });

    testWidgets('liste de matériaux vivante : objets, coût, retrait', (
      t,
    ) async {
      late (String, String) ids;
      final h = await Harness.start(
        t,
        seed: (r) async => ids = await seedHouse(r),
      );
      Future<ProjectBundle> bundle() async {
        final b = await h.run(() => h.repo.loadProject(ids.$1));
        return b!;
      }

      PurchaseItem? find1(ProjectBundle b, String id) =>
          b.purchases.where((i) => i.key.startsWith(id)).firstOrNull;
      await h.tapText('Maison Tremblay');
      await h.tapText('Rez-de-chaussée');
      expect(find1(await bundle(), 'item.toilet'), isNull);

      // Poser une toilette suffit : elle est dans la liste, avec un coût.
      await h.tapText('Objets');
      await h.tapText('Salle de bain');
      await h.tapText('Toilette');
      await h.tapText('Placer au centre');
      await h.tap(find.byTooltip('Matériaux du plan'));
      expect(find1(await bundle(), 'item.toilet')!.packages, 1);
      await h.tapText('Objets et appareils du plan');
      expect(find.textContaining('Canac · indicatif'), findsWidgets);
      expect(find.text('149,99\u00a0\$'), findsNWidgets(2));

      // Un prix trouvé en ligne ouvre la page du détaillant.
      await h.tap(find.text('149,99\u00a0\$').last);
      await h.tap(find.byTooltip('Voir la page du détaillant').first);
      expect(h.gateway.opened.single.host, 'www.canac.ca');
      await h.tapText('Chercher un prix en ligne');
      expect(
        h.gateway.opened.last.queryParameters['q'],
        allOf(contains('Toilette'), contains('site:canac.ca')),
      );
      await h.tapText('Annuler');

      // Retirée de la liste, elle reste sur le plan.
      await h.tap(find.bySemanticsLabel('Compter « Toilette »'));
      var b = await bundle();
      expect(find1(b, 'item.toilet'), isNull);
      expect(b.drawn[ids.$2]!.items.length, 1);
      await h.tap(find.bySemanticsLabel('Compter « Toilette »'));
      b = await bundle();
      expect(find1(b, 'item.toilet'), isNotNull);
      await h.stop();
    });

    testWidgets('ajuster une liste, puis revenir à l’automatique', (t) async {
      late String project;
      final h = await Harness.start(
        t,
        seed: (r) async => project = (await seedHouse(r)).$1,
      );
      Future<List<String>> ids() async =>
          (await h.run(() => h.repo.loadProject(project)))!.estimates
              .map((e) => e.calculatorId)
              .toList();
      final before = await ids();
      await h.tapText('Maison Tremblay');
      await h.tapText('Matériaux');
      await h.tapText('Matériaux du plan');
      await h.reveal(find.text('Plinthes'));
      await h.tapText('Plinthes');
      await h.reveal(find.text('Ajuster'));
      await h.tapText('Ajuster');
      expect(find.text('Nouveau calcul'), findsOneWidget);
      await h.enter('waste', '20');
      await h.tap(find.byTooltip('Enregistrer'));
      await h.tapText('OK');
      expect(await ids(), [...before, 'baseboard']);
      final b = (await h.run(() => h.repo.loadProject(project)))!;
      expect(
        b.lists.where((x) => x.calculatorId == 'baseboard').single.custom,
        isTrue,
        reason: 'jamais comptée deux fois',
      );
      await h.stop();
    });

    testWidgets('dessiner et modifier en 3D', (t) async {
      late String plan;
      final h = await Harness.start(
        t,
        seed: (r) async => plan = (await seedHouse(r)).$2,
      );
      Future<Plan> saved() async =>
          (await h.run(() => h.repo.loadPlan(plan)))!.plan;
      await h.tapText('Maison Tremblay');
      await h.tapText('Rez-de-chaussée');
      await h.tapText('3D');
      await h.tap(find.byTooltip('Vue de dessus'));
      final area = t.getRect(view());
      await h.tapText('Pièce');
      // Espace libre au-dessus de la maison.
      await t.dragFrom(
        Offset(area.center.dx - 60, area.top + 120),
        const Offset(120, 70),
      );
      await h.settle();
      final after = await saved();
      expect(after.rooms.length, 3);

      // Un toucher sur le plancher choisit la pièce, un glissement la déplace.
      await t.dragFrom(
        Offset(area.center.dx, area.top + 155),
        const Offset(-40, 0),
      );
      await h.settle();
      final moved = await saved();
      final id = moved.rooms.keys.last;
      expect(
        moved.nodes[moved.rooms[id]!.nodeIds.first]!.x <
            after.nodes[after.rooms[id]!.nodeIds.first]!.x,
        isTrue,
      );
      await h.tap(find.byTooltip('Visiter la pièce'));
      await h.tap(find.byTooltip('Avancer'));
      expect(t.takeException(), isNull);
      await h.stop();
    });

    testWidgets('structure : couleurs, rôle isolé, montage par étapes', (
      t,
    ) async {
      final h = await Harness.start(t, seed: seedHouse);
      await h.tapText('Maison Tremblay');
      await h.tapText('Rez-de-chaussée');
      await h.tapText('Structure');
      Scene3Painter painter() => t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<Scene3Painter>()
          .single;
      expect(painter().kinds, isNull);
      await h.tapText('Linteau');
      expect(painter().kinds, {MemberKind.header});
      expect(find.textContaining('2 clous de 82 mm'), findsOneWidget);
      expect(find.textContaining('non validé'), findsOneWidget);
      await h.tap(find.byTooltip('Fermer'));
      await h.tapText('Montage étape par étape');
      expect(find.textContaining('Étape 1 de'), findsOneWidget);
      expect(painter().kinds, isNot(contains(MemberKind.header)));
      final next = find.byTooltip('Étape suivante');
      while (t
              .widget<IconButton>(
                find.ancestor(of: next, matching: find.byType(IconButton)),
              )
              .onPressed !=
          null) {
        await h.tap(next);
      }
      expect(painter().kinds, isNull, reason: 'clouage : tout est montré');
      await h.tap(find.byTooltip('Étape précédente'));
      expect(painter().kinds, contains(MemberKind.header));
      await h.stop();
    });

    for (final dark in [false, true]) {
      testWidgets('accessibilité des outils (${dark ? 'sombre' : 'clair'})', (
        t,
      ) async {
        final handle = t.ensureSemantics();
        t.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        final h = await Harness.start(t, seed: seedHouse);
        Future<void> check(String where, {bool contrast = true}) async {
          for (final g in [
            androidTapTargetGuideline,
            labeledTapTargetGuideline,
            if (contrast) textContrastGuideline,
          ]) {
            await expectLater(
              t,
              meetsGuideline(g),
              reason: '$where : ${g.description}',
            );
          }
        }

        await h.tapText('Maison Tremblay');
        await check('projet');
        await h.tapText('Matériaux');
        await h.tapText('Matériaux du plan');
        await check('listes');
        await t.tapAt(const Offset(200, 20));
        await h.settle();
        await h.tapText('Plans');
        await h.tapText('Rez-de-chaussée');
        await front(t, h, 'w5');
        await h.tap(find.byTooltip('Voir l’ossature'));
        await check('vue de face');
        await h.tap(find.byTooltip('Quitter la vue de face'));
        await h.tapText('Objets');
        await check('bibliothèque');
        await h.tapText('Îlot de cuisine');
        await h.tapText('Placer au centre');
        await check('objet choisi');
        await h.tapText('3D');
        await check('3D');
        await h.tapText('Structure');
        // Légende et couches défilent : le contraste, mesuré sur les pixels,
        // n'a pas de sens pour un libellé rogné. Mêmes styles qu'ailleurs.
        await check('structure', contrast: false);
        handle.dispose();
        await h.stop();
      });
    }

    testWidgets('texte à 200 % : éditeur, bibliothèque, décor', (t) async {
      final h = await Harness.start(
        t,
        size: const Size(360, 740),
        textScale: 2,
        settings: const AppSettings(language: 'fr'),
        seed: seedHouse,
      );
      await h.tapText('Maison Tremblay');
      await h.tapText('Matériaux');
      await h.tapText('Matériaux du plan');
      await t.tapAt(const Offset(180, 20));
      await h.settle();
      await h.tapText('Plans');
      await h.tapText('Rez-de-chaussée');
      await front(t, h, 'w5');
      await h.tap(find.byTooltip('Voir l’ossature'));
      await h.tap(find.byTooltip('Quitter la vue de face'));
      await h.tapText('Objets');
      await h.tapText('Îlot de cuisine');
      await h.tapText('Placer au centre');
      await h.tapText('Décor');
      expect(find.text('Couleur des murs'), findsOneWidget);
      await t.tapAt(const Offset(180, 100));
      await h.settle();
      await h.tapText('Structure');
      expect(t.takeException(), isNull);
      await h.stop();
    });
  });
}
