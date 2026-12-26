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

  testWidgets('mode réel : une image apparaît, s’efface au geste, revient', (
    t,
  ) async {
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
    // Un geste rend la main aussitôt à la vue dessinée.
    final g = await t.startGesture(const Offset(200, 400));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(40, 0));
    await t.pump();
    expect(image, findsNothing);
    await g.up();
    await until(t, () => image.evaluate().isNotEmpty);
    // Revenir au dessin arrête tout.
    await t.tap(find.text('Dessin'));
    await h.settle();
    expect(image, findsNothing);
    expect(ids.$2, isNotEmpty);
    await h.stop();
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
