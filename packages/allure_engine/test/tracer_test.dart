import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

const _view = TraceView(V3(0, -4, 1), V3(1, 0, 0), V3(0, 0, 1), V3(0, 1, 0), 1);

void _square(Soup s, int m, double r, double y) {
  const n = V3(0, -1, 0);
  final p = [
    V3(-r, y, 1 - r),
    V3(r, y, 1 - r),
    V3(r, y, 1 + r),
    V3(-r, y, 1 + r),
  ];
  for (final (a, b, c) in [(0, 1, 2), (0, 2, 3)]) {
    s.tri(m, p[a], p[b], p[c], n, n, n, (0, 0), (1, 0), (1, 1));
  }
}

double _mean(TraceFrame f, int c) {
  var s = 0.0;
  for (var i = c; i < f.light.length; i += 3) {
    s += f.light[i];
  }
  return s / (f.width * f.height) / f.samples;
}

void main() {
  test('le plus proche l’emporte, la même passe redonne la même image', () {
    final s = Soup();
    _square(s, s.surface(Surface(Matter.leaf, 0xFFFF0000)), 3, 0);
    _square(s, s.surface(Surface(Matter.leaf, 0xFF0000FF)), 3, 2);
    final scene = TraceScene(s);
    TraceFrame go() => (Tracer(scene, _view, 24, 24)..pass(3)).frame;
    final a = go(), b = go();
    expect(a.light, b.light);
    expect(a.depth[12 * 24 + 12], closeTo(4, .05));
    expect(a.albedo[(12 * 24 + 12) * 3], greaterThan(.2));
    expect(a.albedo[(12 * 24 + 12) * 3 + 2], lessThan(.01));
  });

  test('un mur éclairé ne renvoie pas plus qu’il ne reçoit', () {
    final s = Soup();
    _square(s, s.surface(Surface(Matter.paint, 0xFFFFFFFF)), 40, 0);
    final t = Tracer(TraceScene(s, mood: Mood.night), _view, 32, 32);
    for (var i = 0; i < 60; i++) {
      t.pass(i);
    }
    // Ciel de nuit : au plus 0,0168 dans le bleu.
    expect(_mean(t.frame, 2), lessThan(.0169));
    expect(_mean(t.frame, 2), greaterThan(.003));
  });

  test('les passes de plusieurs équipes s’additionnent', () {
    final s = Soup();
    _square(s, s.surface(Surface(Matter.paint, 0xFF808080)), 3, 0);
    final scene = TraceScene(s);
    final all = Tracer(scene, _view, 16, 16)
      ..pass(0)
      ..pass(1);
    final one = Tracer(scene, _view, 16, 16)..pass(0);
    final two = Tracer(scene, _view, 16, 16);
    for (var y = 0; y < 16; y += 5) {
      two.rows(1, y, math.min(16, y + 5));
    }
    two.frame.samples = 1;
    one.frame.add(two.frame);
    expect(one.frame.samples, 2);
    for (var i = 0; i < all.frame.light.length; i++) {
      expect(one.frame.light[i], closeTo(all.frame.light[i], 1e-5));
    }
  });

  test('chaque ensemble donne une image finie et lisible', () {
    for (final kit in roomKits) {
      final p = addKitRoom(
        Plan.empty,
        kit,
        name: 'S',
        origin: Pt.of(0, 0),
        thickness: Quantity.of('9/2', Unit.inch),
      );
      final scene = RealScene.of(p);
      final t = Tracer(
        scene,
        const TraceView(
          V3(1, 1, 1.5),
          V3(.707, -.707, 0),
          V3(0, 0, 1),
          V3(.707, .707, 0),
          .6,
        ),
        40,
        30,
      )..pass(0);
      expect(t.frame.light.every((v) => v.isFinite), isTrue, reason: kit.id);
      final px = develop(t.frame);
      var sum = 0;
      for (var i = 0; i < px.length; i += 4) {
        sum += px[i];
      }
      final mean = sum / (px.length / 4);
      expect(mean, inInclusiveRange(40, 235), reason: kit.id);
    }
  });
}
