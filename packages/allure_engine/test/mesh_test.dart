import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch;
import 'plan_test.dart' show door, rect, wallT, window;

double volume(Iterable<Face3> faces) => faces.fold(0.0, (s, f) {
  var v = 0.0;
  for (var i = 1; i + 1 < f.points.length; i++) {
    v += f.points[0].dot(f.points[i].cross(f.points[i + 1])) / 6;
  }
  return s + v;
});

void main() {
  var plan = rect();
  final [south, east, ...] = plan.walls.keys.toList();
  plan = window(door(plan, south), east);

  test('finition : dimensions identiques au plan 2D', () {
    final mesh = finishMesh(plan);
    final floor = mesh.singleWhere((f) => f.kind == FaceKind.floor);
    final xs = floor.points.map((p) => p.x).toList()..sort();
    expect(xs.last - xs.first, closeTo(ft(10).si.toDouble(), 1e-12));
    expect(floor.normal.z, greaterThan(0));
    final walls = mesh.where(
      (f) => f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge,
    );
    final z = walls.expand((f) => f.points).map((p) => p.z).toList()..sort();
    expect(z.first, 0);
    expect(z.last, closeTo(ft(8).si.toDouble(), 1e-12));
  });

  test('volume des murs = axes × épaisseur × hauteur − ouvertures + coins', () {
    final t = wallT.si.toDouble(), h = ft(8).si.toDouble();
    final mesh = finishMesh(plan)
        .where((f) => f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge);
    final axis = plan.walls.values.fold(
      0.0,
      (s, w) => s + plan.wallLength(w).toDouble(),
    );
    final holes =
        plan.openings.values.fold(0.0, (s, o) => s + o.area.toDouble()) * t;
    // Chaque mur est prolongé d'une demi-épaisseur à ses deux bouts.
    expect(volume(mesh), closeTo((axis + 4 * t) * t * h - holes, 1e-9));
  });

  test('structure : mêmes pièces que le métré', () {
    final p = Params.validate(framingCommonParams, {});
    final mesh = structureMesh(
      plan,
      (w) => framePlanWall(plan, w, p),
      memberDepth: inch('7/2'),
    );
    final expected = [
      for (final w in plan.walls.values)
        ...framePlanWall(
          plan,
          w,
          p,
        ).members.where((m) => m.kind != MemberKind.header),
    ];
    final members = mesh.where((f) => f.kind == FaceKind.member);
    expect(members.length, expected.length * 6);
    expect(
      volume(members),
      closeTo(
        expected.fold(
              0.0,
              (s, m) => s + ((m.s1 - m.s0) * (m.z1 - m.z0)).toDouble(),
            ) *
            inch('7/2').si.toDouble(),
        1e-9,
      ),
    );
  });
}
