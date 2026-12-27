import 'package:allure_construction/application/real_bake.dart';
import 'package:allure_construction/application/real_render.dart';
import 'package:allure_construction/presentation/real_gpu.dart';
import 'package:allure_construction/presentation/real_view.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

/// Demande la puce graphique (réelle ou simulée) :
/// `flutter test --enable-impeller --enable-flutter-gpu test/app/gpu_test.dart`
void main() {
  testWidgets('mode réel dessiné par la puce graphique', (t) async {
    await t.runAsync(() async {
      final gpu = await RealGpu.load();
      if (gpu == null) {
        markTestSkipped('Impeller et flutter_gpu ne sont pas activés.');
        return;
      }
      final plan = addKitRoom(
        Plan.empty,
        roomKit('living'),
        name: 'Salon',
        origin: Pt.of(0, 0),
        thickness: Quantity.of('9/2', Unit.inch),
      );
      final subject = RealSubject(plan);
      final bake = await RealBake.start(), stage = RealStage(gpu)..mix = 1;
      final job = bake.bake(subject);
      await for (final l in bake.results) {
        if (l.job != job) continue;
        stage.show(l);
        if (l.done > 0) break;
      }
      final view = traceView(
        Camera3.fit(plan, aspect: 1),
        const Size(160, 160),
      );
      final image = stage.render(view, 160, 160)!;
      final px = (await image.toByteData())!.buffer.asUint8List();
      final tones = <int>{};
      var sum = 0;
      for (var i = 0; i < px.length; i += 4) {
        tones.add((px[i] >> 3) << 10 | (px[i + 1] >> 3) << 5 | px[i + 2] >> 3);
        sum += px[i];
      }
      // Ni noir, ni blanc, ni aplat : la pièce est là.
      expect(sum / (px.length / 4), inInclusiveRange(40, 235));
      expect(tones.length, greaterThan(100));

      // Une porte ouverte change l'image sans refaire la scène.
      final inside = RealSubject(plan, closed: true);
      final next = bake.bake(inside);
      await for (final l in bake.results) {
        if (l.job != next) continue;
        stage.show(l);
        if (l.done > 0) break;
      }
      final o = plan.openings.values.firstWhere((o) => leafCount(o) > 0);
      final w = plan.walls[o.wallId]!, a = plan.start(w);
      final u = (plan.end(w) - a).unit;
      final c = a + u * (o.offset + o.width / rat(2));
      final r = plan.rooms.values.single;
      final m = interiorPoint(plan.interior(r).points);
      final d = V3((c.x - m.x).toDouble(), (c.y - m.y).toDouble(), 0);
      final eye = V3(m.x.toDouble(), m.y.toDouble(), 1.6);
      final ahead = d * (1 / d.length);
      final look = TraceView(
        eye,
        V3(ahead.y, -ahead.x, 0),
        const V3(0, 0, 1),
        ahead,
        1,
      );
      Future<List<int>> shot(Map<String, double> open) async {
        final i = stage.render(
          look,
          160,
          160,
          poses: inside.swung(open).poses,
        )!;
        return (await i.toByteData())!.buffer.asUint8List().toList();
      }

      final shut = await shot(const {});
      final wide = await shot({leafRef(0, o.id): 1});
      final again = await shot(const {});
      int differ(List<int> a, List<int> b) => [
        for (var i = 0; i < a.length; i += 4)
          if ((a[i] - b[i]).abs() > 24) i,
      ].length;
      expect(differ(shut, wide), greaterThan(60));
      expect(differ(shut, again), lessThan(20));
      bake.dispose();
    });
  });
}
