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
    expect(mesh.cellOf.every((c) => c >= 0 && c < mesh.cellCount), isTrue);
    expect(mesh.ranges.fold(0, (s, r) => s + r.count), mesh.index.length);
    expect(mesh.keys, hasLength(mesh.cellCount));
  });

  test('même plan, mêmes repères de lumière', () {
    expect(RealMesh.of(RealScene.of(plan)).keys, mesh.keys);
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
    expect(spread(mesh.soften(grain, .6, trust)), lessThan(spread(grain) / 2));
  });

  test('scène à deux étages : plafond de chaque pièce à sa hauteur', () {
    final up = plan.updateShell(plan.shell);
    final z = plan.storeyHeight.toDouble();
    final two = RealScene.of(plan, others: [(up, z)]);
    expect(two.triangles, greaterThan(scene.triangles * 3 ~/ 2));
    expect(two.heights, hasLength(plan.rooms.length * 2));
  });
}
