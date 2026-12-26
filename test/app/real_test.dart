import 'dart:ui' as ui;

import 'package:allure_construction/application/real_render.dart';
import 'package:allure_construction/presentation/real_view.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  final image = find.byKey(const ValueKey('real-image'));

  /// Laisse les calculs d'arrière-plan avancer.
  Future<void> until(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 400 && !ok(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ok(), isTrue);
  }

  testWidgets(
    'mode réel : l’image tient pendant les gestes et les changements',
    (t) async {
      late (String, String) ids;
      final h = await Harness.start(
        t,
        size: const Size(400, 640),
        seed: (r) async => ids = await seedHouse(r),
      );
      await h.tapText('Maison Tremblay');
      await h.tapText('Rez-de-chaussée');
      await h.tapText('3D');
      await t.tap(find.text('Réel'));
      await t.pump();
      await until(t, () => image.evaluate().isNotEmpty);
      ui.Image shown() => t.widget<RawImage>(image).image!;
      // Tourner : l'image reste et suit, jamais la vue dessinée.
      var before = shown();
      final g = await t.startGesture(const Offset(200, 400));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(20, 0));
        await t.pump(const Duration(milliseconds: 16));
        expect(image, findsOneWidget);
      }
      await until(t, () => image.evaluate().isNotEmpty && shown() != before);
      await g.up();
      // Zoomer à deux doigts.
      before = shown();
      final a = await t.startGesture(const Offset(150, 400));
      final b = await t.startGesture(const Offset(250, 400));
      for (var i = 0; i < 6; i++) {
        await a.moveBy(const Offset(-8, 0));
        await b.moveBy(const Offset(8, 0));
        await t.pump(const Duration(milliseconds: 16));
        expect(image, findsOneWidget);
      }
      await a.up();
      await b.up();
      await until(t, () => shown() != before);
      // Changer d'ambiance aussi.
      before = shown();
      realSettings.set(mood: Mood.evening);
      await t.pump();
      expect(image, findsOneWidget);
      await until(t, () => shown() != before);
      realSettings.set(mood: Mood.day);
      // Revenir au dessin arrête tout.
      await t.tap(find.text('Dessin'));
      await h.settle();
      expect(image, findsNothing);
      expect(ids.$2, isNotEmpty);
      await h.stop();
    },
  );

  test('mouvement : des images se suivent, la dernière vue gagne', () async {
    final plan = addKitRoom(
      Plan.empty,
      roomKit('bathroom'),
      name: 'Bain',
      origin: Pt.of(0, 0),
      thickness: inch('9/2'),
    );
    final render = await RealRender.start();
    final wall = plan.walls.keys.first;
    final got = <int>[];
    final sub = render.images.listen((i) => got.add(i.job));
    var id = 0;
    for (var i = 0; i < 30; i++) {
      final camera = Camera3.fit(plan).orbit(Offset(i * 4, 0));
      id = render.follow(
        // Escamoter un mur ne reconstruit pas la scène.
        RealSubject(plan, hidden: i.isEven ? {wall} : const {}),
        traceView(camera, const Size(80, 60)),
        80,
        60,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    while (got.isEmpty || got.last != id) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(got.length, greaterThan(3));
    expect(got, [...got]..sort());
    await sub.cancel();
    render.dispose();
  });

  test(
    'le calcul va au bout et un nouveau point de vue remplace l’ancien',
    () async {
      var plan = Plan.empty;
      plan = addKitRoom(
        plan,
        roomKit('bathroom'),
        name: 'Bain',
        origin: Pt.of(0, 0),
        thickness: inch('9/2'),
      );
      final render = await RealRender.start();
      final subject = RealSubject(plan);
      final view = traceView(Camera3.fit(plan), const Size(48, 36));
      render.draw(subject, view, width: 48, height: 36, goal: 200);
      final id = render.draw(subject, view, width: 48, height: 36, goal: 8);
      final last = await render.images.firstWhere((i) => i.done);
      expect(last.job, id);
      expect((last.width, last.height), (48, 36));
      // Ni noire ni uniforme.
      final light = [
        for (var i = 0; i < last.rgba.length; i += 4) last.rgba[i],
      ];
      light.sort();
      expect(light[light.length ~/ 2], greaterThan(30));
      expect(light.last - light.first, greaterThan(60));
      render.dispose();
    },
  );
}
