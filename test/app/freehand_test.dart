import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/doors.dart';
import 'package:allure_construction/presentation/plan_painter.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Finder _canvas() =>
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PlanPainter);
Finder _view() => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is Scene3Painter,
);

void main() {
  Offset at(WidgetTester t, double x, double y) {
    final p = (t.widget(_canvas()) as CustomPaint).painter! as PlanPainter;
    return t.getTopLeft(_canvas()) + p.view.toScreen(Offset(x, y));
  }

  /// Un doigt qui passe par ces points, en petits pas.
  Future<void> stroke(WidgetTester t, List<Offset> p) async {
    final g = await t.startGesture(p.first);
    for (var i = 0; i + 1 < p.length; i++) {
      for (var k = 1; k <= 10; k++) {
        final shake = Offset(k.isEven ? 2 : -2, k % 3 == 0 ? 2 : -1);
        await g.moveTo(Offset.lerp(p[i], p[i + 1], k / 10)! + shake);
        await t.pump(const Duration(milliseconds: 8));
      }
    }
    await g.up();
  }

  testWidgets('main levée : pièce, mur, puis pièce contre un mur', (t) async {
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
    await h.tapText('Dessiner à main levée');
    final c = t.getCenter(_canvas());
    await stroke(t, [
      c + const Offset(-90, -70),
      c + const Offset(60, -74),
      c + const Offset(62, 60),
      c + const Offset(-92, 62),
      c + const Offset(-88, -60),
    ]);
    await h.settle();
    var p = await saved();
    expect(p.rooms, hasLength(1));
    expect(p.walls, hasLength(4));

    // Le crayon reste actif : un trait dans la pièce la divise.
    await stroke(t, [c + const Offset(-20, -50), c + const Offset(-22, 40)]);
    await h.settle();
    p = await saved();
    expect(p.rooms, hasLength(2));

    // Un U dehors s'appuie sur la maison.
    await stroke(t, [
      c + const Offset(66, -40),
      c + const Offset(130, -42),
      c + const Offset(130, 30),
      c + const Offset(66, 32),
    ]);
    await h.settle();
    p = await saved();
    expect(p.rooms, hasLength(3));

    // Des murs un à un, jusqu'à fermer la pièce.
    Future<void> wall(Offset a, Offset b) async {
      await stroke(t, [c + a, c + b]);
      await h.settle();
    }

    await wall(const Offset(-90, 110), const Offset(20, 112));
    expect(find.text('Effacer le trait'), findsOneWidget);
    expect((await saved()).rooms, hasLength(3));
    await wall(const Offset(22, 112), const Offset(22, 200));
    await wall(const Offset(20, 200), const Offset(-90, 198));
    await h.tapText('Fermer le contour');
    expect((await saved()).rooms, hasLength(4));

    // Une seule annulation par dessin.
    await h.tap(find.byTooltip('Annuler'));
    expect((await saved()).rooms, hasLength(3));
    await h.stop();
  });

  testWidgets('pièce ajoutée sur le mur choisi : + tiré, trait, 3D', (t) async {
    late String plan;
    final h = await Harness.start(
      t,
      seed: (r) async => plan = (await seedHouse(r)).$2,
    );
    Future<Plan> saved() async =>
        (await h.run(() => h.repo.loadPlan(plan)))!.plan;
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    final first = await saved();
    final wall = first.walls.values.firstWhere(
      (w) =>
          first.roomsOf(w.id).length == 1 &&
          first.start(w).x == first.end(w).x &&
          first.start(w).x == Rational.zero,
    );
    final y = ((first.start(wall).y + first.end(wall).y) / rat(2)).toDouble();
    await t.tapAt(at(t, 0, y));
    await h.settle();
    expect(find.text('Dessiner une pièce ici'), findsOneWidget);

    // Le + est dehors, à 60 cm du mur.
    final plus = at(t, -.6, y), px = at(t, 1, y).dx - at(t, 0, y).dx;
    await t.dragFrom(plus, Offset(-1.6 * px, 0));
    await h.settle();
    var p = await saved();
    expect(p.rooms.length, first.rooms.length + 1);
    expect(p.roomsOf(wall.id), hasLength(2));
    await h.tap(find.byTooltip('Annuler'));

    await t.tapAt(at(t, 0, y));
    await h.settle();
    await h.tapText('Dessiner une pièce ici');
    await stroke(t, [
      at(t, -.1, y - .8),
      at(t, -1.8, y - .8),
      at(t, -1.8, y + .8),
      at(t, -.1, y + .8),
    ]);
    await h.settle();
    p = await saved();
    expect(p.rooms.length, first.rooms.length + 1);
    await h.tap(find.byTooltip('Annuler'));

    // L'outil « Pièce » s'appuie aussi sur le mur choisi.
    await t.tapAt(at(t, 0, y));
    await h.settle();
    await h.tapText('Pièce');
    await t.dragFrom(at(t, -.4, y), Offset(-1.5 * px, 4));
    await h.settle();
    p = await saved();
    expect(p.roomsOf(wall.id), hasLength(2));
    await h.stop();
  });

  testWidgets('visite : ouvrir et fermer une porte', (t) async {
    late String plan;
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        plan = await r.createPlan(p, 'RDC');
        var q = Plan.empty.addRectangle(
          name: 'Salon',
          length: ft(18),
          width: ft(12),
          height: ft(8),
          thickness: inch(6),
        );
        // Au bout de la pièce, face au regard en entrant.
        final wall = nearestWall(q, Pt(ft(18).si, ft(6).si))!.wallId;
        q = q.addAdjacent(
          wallId: wall,
          name: 'Cuisine',
          depth: ft(10),
          thickness: inch(6),
        );
        q = addOpeningAt(
          q,
          openingStyles.first,
          wall,
          ft(6).si,
          step: rat('1/40'),
        );
        await r.savePlan(plan, q);
      },
    );
    final before = (await h.run(() => h.repo.loadPlan(plan)))!.plan.toJson();
    Scene3Painter painter() =>
        (t.widget(_view().first) as CustomPaint).painter! as Scene3Painter;
    await h.tapText('P');
    await h.tapText('RDC');
    await h.tapText('3D');
    await h.tap(find.byTooltip('Visiter la pièce'));
    // La porte est trop loin pour être offerte, mais un toucher l'ouvre.
    expect(find.byType(DoorButton), findsNothing);
    final c = painter().camera, size = t.getSize(_view().first);
    final door = c.project(V3(ft(18).si.toDouble(), 1.9, 1), size)!;
    await t.tapAt(t.getTopLeft(_view().first) + door);
    await h.settle();
    expect(painter().open.values, [1.0]);

    for (var i = 0; i < 5; i++) {
      await h.tap(find.byTooltip('Avancer'));
    }
    expect(find.text('Fermer la porte'), findsOneWidget);
    await h.tapText('Fermer la porte');
    expect(painter().open, isEmpty);

    // En marchant vers elle, elle s'ouvre seule et laisse passer.
    for (var i = 0; i < 7; i++) {
      await h.tap(find.byTooltip('Avancer'));
    }
    expect(painter().open.values, [1.0]);
    expect(painter().camera.target.x, greaterThan(ft(18).si.toDouble()));
    // Le plan, lui, n'a pas changé.
    expect((await h.run(() => h.repo.loadPlan(plan)))!.plan.toJson(), before);
    await h.tap(find.byTooltip('Visiter la pièce'));
    expect(painter().open, isEmpty);
    await h.stop();
  });
}
