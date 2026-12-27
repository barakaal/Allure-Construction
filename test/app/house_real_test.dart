import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:allure_construction/application/real_bake.dart';
import 'package:allure_construction/presentation/house_page.dart';
import 'package:allure_construction/presentation/real_gpu.dart';
import 'package:allure_construction/presentation/real_view.dart';
import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_construction/presentation/walk.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'houses.dart';

/// Même puce graphique que gpu_test.dart : `flutter test --enable-impeller
/// --enable-flutter-gpu test/app/house_real_test.dart`.
void main() {
  final shots = Platform.environment['ALLURE_SHOTS'];
  const w = 400, h = 340;
  for (final MapEntry(key: name, value: make) in houses.entries) {
    testWidgets('mode réel « $name »', (t) async {
      await t.runAsync(() async {
        final gpu = await RealGpu.load();
        if (gpu == null) {
          markTestSkipped('Impeller et flutter_gpu ne sont pas activés.');
          return;
        }
        final b = make(), bake = await RealBake.start();
        final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
        final last = b.levels.last;
        var row = 0;
        for (final v in [
          const HouseView(),
          const HouseView(roofs: false),
          HouseView(top: b.levels.firstWhere((l) => !l.basement).id),
          HouseView.visit,
        ]) {
          final house = HouseScene(b, v), stage = RealStage(gpu)..mix = 1;
          final z = house.slices.last.base;
          Camera3 local(Camera3 c) =>
              c.copyWith(target: c.target - V3(0, 0, z));
          final first = v.inside
              ? enterRoom(
                  last.plan,
                  last.plan.rooms.values.first,
                  last.base.toDouble(),
                )
              : house.fit(h / w);
          final job = bake.bake(house.subject(first));
          await for (final l in bake.results) {
            if (l.job != job) continue;
            stage.show(l);
            if (l.done > 0) break;
          }
          for (var k = 0; k < 4; k++) {
            final c = v.inside
                ? first.copyWith(yaw: first.yaw + k * math.pi / 2 + .3)
                : first.copyWith(
                    yaw: const [-.6, 2.4, .9, -2.2][k],
                    pitch: const [null, .12, 1.2, .5][k],
                  );
            final image = stage.render(
              traceView(local(c), Size(w.toDouble(), h.toDouble())),
              w,
              h,
              hidden: house.subject(c).hidden,
            )!;
            final px = (await image.toByteData())!.buffer.asUint8List();
            var sum = 0;
            for (var i = 0; i < px.length; i += 4) {
              sum += px[i];
            }
            expect(sum / (px.length / 4), inInclusiveRange(30, 245));
            canvas.drawImage(
              image,
              Offset((k * w).toDouble(), (row * h).toDouble()),
              Paint(),
            );
          }
          row++;
        }
        bake.dispose();
        if (shots == null) return;
        final all = await recorder.endRecording().toImage(w * 4, h * row);
        final png = await all.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/reel_$name.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    });
  }
}
