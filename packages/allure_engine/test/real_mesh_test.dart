import 'dart:math' as math;
import 'dart:typed_data';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

void main() {
  final plan = addKitRoom(
    Plan.empty,
    roomKit('living'),
    name: 'Salon',
    origin: Pt.of(0, 0),
    thickness: Quantity.of('9/2', Unit.inch),
  );
  final scene = RealScene.of(plan), mesh = RealMesh.of(scene);

  test('maillage : tout est dessiné, indices et cellules valides', () {
    expect(mesh.triangles, greaterThanOrEqualTo(scene.triangles ~/ 2));
    final n = mesh.vertices.length ~/ RealMesh.stride;
    expect(mesh.cellOf, hasLength(n));
    expect(mesh.index.every((i) => i < n), isTrue);
    // Un sommet a sa propre cellule, ou lit la carte de lumière.
    expect(mesh.cellOf.every((c) => c >= -1 && c < mesh.first), isTrue);
    expect(mesh.first + mesh.spot.length, mesh.cellCount);
    expect(mesh.ranges.fold(0, (s, r) => s + r.count), mesh.index.length);
    expect(mesh.keys, hasLength(mesh.cellCount));
  });

  test('même plan, mêmes repères de lumière', () {
    expect(RealMesh.of(RealScene.of(plan)).keys, mesh.keys);
  });

  test('chaque suite de triangles tient dans sa boîte', () {
    const slack = 1e-4;
    for (final r in mesh.ranges) {
      for (var k = r.first; k < r.first + r.count; k++) {
        final o = mesh.index[k] * RealMesh.stride;
        for (final (a, lo, hi) in [
          (0, r.low.x, r.high.x),
          (1, r.low.y, r.high.y),
          (2, r.low.z, r.high.z),
        ]) {
          expect(
            mesh.vertices[o + a],
            inInclusiveRange(lo - slack, hi + slack),
          );
        }
      }
    }
  });

  test('carte de lumière : grilles séparées, murs lisses', () {
    final map = mesh.map;
    // Deux grilles ne se partagent aucun point.
    expect(mesh.spot.toSet(), hasLength(mesh.spot.length));
    expect(mesh.spot.every((s) => s < map.width * map.height), isTrue);
    for (var i = 0; i < mesh.cellOf.length; i++) {
      if (mesh.cellOf[i] >= 0) continue;
      final light = mesh.spread(Float32List(mesh.cellCount * 3));
      expect(light[i * 3], inInclusiveRange(0, 1));
      expect(light[i * 3 + 1], inInclusiveRange(0, 1));
      expect(light[i * 3 + 2], -1);
      break;
    }
    // Lumière uniforme et grenue : la carte la rend uniforme.
    final n = mesh.cellCount, trust = Float32List(n)..fillRange(0, n, 1);
    final light = Float32List(n * 3);
    for (var i = 0; i < n * 3; i++) {
      light[i] = 1 + ((i ~/ 3) % 2 == 0 ? .2 : -.2);
    }
    mesh.chart(light, trust);
    var far = 0.0;
    for (var c = mesh.first; c < n; c++) {
      // Les faces de la pièce; l'ébrasement d'une fenêtre en touche deux.
      final chart = map.charts[map.owner[mesh.spot[c - mesh.first]]];
      if (mesh.rooms[c] < 0 || mesh.grain[c] < .2 || chart.room < 0) continue;
      far = math.max(far, (light[c * 3] - 1).abs());
    }
    expect(far, lessThan(.05));
  });

  test('demi-précision fidèle', () {
    double back(int h) {
      final e = h >> 10 & 31, m = h & 1023;
      return e == 0 ? 0 : math.pow(2, e - 15).toDouble() * (1 + m / 1024);
    }

    for (final v in [.001, .02, .18, .5, 1.0, 3.7, 40.0]) {
      expect(back(LightMap.toHalf(v)), closeTo(v, v * .001));
    }
    expect(LightMap.toHalf(0), 0);
    expect(LightMap.toHalf(double.nan), 0);
  });

  test('adoucir garde une lumière uniforme, et retire le grain', () {
    final n = mesh.cellCount;
    final trust = Float32List(n)..fillRange(0, n, 1);
    final even = Float32List(n * 3)..fillRange(0, n * 3, .5);
    for (final v in mesh.soften(even, .6, trust)) {
      expect(v, closeTo(.5, 1e-4));
    }
    final grain = Float32List(n * 3);
    for (var i = 0; i < n * 3; i++) {
      grain[i] = (i ~/ 3).isEven ? .3 : .7;
    }
    double spread(Float32List l) =>
        l.fold(0.0, (s, v) => s + (v - .5) * (v - .5)) / l.length;
    Float32List own(Float32List l) =>
        Float32List.sublistView(l, 0, mesh.first * 3);
    expect(
      spread(own(mesh.soften(grain, .6, trust))),
      lessThan(spread(own(grain)) / 2),
    );
  });

  test('scène à deux étages : plafond de chaque pièce à sa hauteur', () {
    final up = plan.updateShell(plan.shell);
    final z = plan.storeyHeight.toDouble();
    final two = RealScene.of(plan, others: [(up, z)]);
    expect(two.triangles, greaterThan(scene.triangles * 3 ~/ 2));
    expect(two.heights, hasLength(plan.rooms.length * 2));
  });
}
