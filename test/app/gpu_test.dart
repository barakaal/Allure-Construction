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
      bake.dispose();
    });
  });
}
