import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

final _base = Plan.empty.addRectangle(
  name: 'a',
  length: Quantity.of(20, Unit.foot),
  width: Quantity.of(14, Unit.foot),
  height: Quantity.of(8, Unit.foot),
  thickness: Quantity.of('9/2', Unit.inch),
);

(Plan, Opening) _with(OpeningStyle s, {int wall = 0}) {
  final w = _base.walls.keys.elementAt(wall);
  final p = addOpeningAt(
    _base,
    s,
    w,
    _base.wallLength(_base.walls[w]!) / rat(2),
    step: rat('1/40'),
  );
  return (p, p.openings.values.single);
}

void main() {
  for (final s in openingStyles) {
    test('${s.id} : vantaux numérotés, fermés sans bouger', () {
      final (p, o) = _with(s);
      final faces = wallMesh(p, p.walls[o.wallId]!).toList();
      final leaves = {for (final f in faces) ?f.leaf};
      expect(leaves, {for (var k = 0; k < leafCount(o); k++) k});
      expect(leafPoses(p, o, 0), hasLength(leafCount(o)));
      for (final f in faces.where((f) => f.leaf != null)) {
        expect(f.ref, o.id);
        final q = leafPoses(p, o, 0)[f.leaf!];
        for (final v in f.points) {
          expect((q.point(v) - v).length, lessThan(1e-9));
        }
      }
    });

    if (s.kind == OpeningKind.passage || s.id == 'picture') continue;
    test('${s.id} : ouvert, le passage est dégagé et rien ne se déforme', () {
      final (p, o) = _with(s);
      final faces = [
        for (final f in wallMesh(p, p.walls[o.wallId]!))
          if (f.leaf != null) f,
      ];
      final open = swung(p, faces, {o.id: 1}).toList();
      expect(open, hasLength(faces.length));
      for (final (i, f) in open.indexed) {
        expect(f.normal.length, closeTo(faces[i].normal.length, 1e-9));
      }
      // Part de l'ouverture encore couverte dans l'épaisseur du mur.
      final w = p.walls[o.wallId]!, a = p.start(w);
      final u = (p.end(w) - a).unit, half = w.thickness.toDouble() / 2;
      var free = 0;
      const n = 40;
      for (var k = 0; k < n; k++) {
        final s = o.offset.toDouble() + o.width.toDouble() * (k + .5) / n;
        final x = a.x.toDouble() + u.x.toDouble() * s;
        final y = a.y.toDouble() + u.y.toDouble() * s;
        final z = o.sill.toDouble() + o.height.toDouble() * .3;
        final d = V3(-u.y.toDouble(), u.x.toDouble(), 0);
        final eye = V3(x, y, z) - d * half;
        final blocked = open.any((f) {
          final m = f.normal, q = m.dot(d);
          if (q.abs() < 1e-9) return false;
          final t = m.dot(f.points.first - eye) / q;
          if (t < 0 || t > half * 2) return false;
          final at = eye + d * t;
          var side = 0;
          for (var i = 0; i < f.points.length; i++) {
            final c = (f.points[(i + 1) % f.points.length] - f.points[i])
                .cross(at - f.points[i])
                .dot(m);
            if (c.abs() < 1e-12) continue;
            if (side != 0 && c.sign != side) return false;
            side = c.sign.toInt();
          }
          return true;
        });
        if (!blocked) free++;
      }
      final least = switch (s.id) {
        'sliding' || 'patio' => .45,
        // La partie basse monte devant la partie haute.
        'hung' || 'basement' => .9,
        'bifold' => .7,
        _ => .85,
      };
      expect(free / n, greaterThanOrEqualTo(least));
    });
  }

  test(
    'porte devant soi : la première rencontrée, jamais à travers un mur',
    () {
      final (p, o) = _with(openingStyles.first);
      final w = p.walls[o.wallId]!, a = p.start(w);
      final u = (p.end(w) - a).unit;
      final c = a + u * (o.offset + o.width / rat(2));
      final x = c.x.toDouble(), y = c.y.toDouble();
      expect(doorAhead(p, x, y + 1, 0, -1.3)?.id, o.id);
      expect(doorAhead(p, x, y + 2, 0, -1.3), isNull);
      expect(doorAhead(p, x, y + 1, 0, 1.3), isNull);
      expect(doorAhead(p, x + 2, y + 1, 0, -1.3), isNull);
    },
  );

  test('scène réelle close : un nom par vantail, et l’image suit', () {
    final (p, o) = _with(openingStyles.first);
    final shut = RealScene.of(p), ref = leafRef(0, o.id);
    expect(shut.names, contains(leafName(ref, 0)));
    expect(
      RealMesh.of(shut).ranges.map((r) => r.host),
      contains(leafName(ref, 0)),
    );
    final wide = RealScene.of(p, open: {ref: 1});
    expect(wide.triangles, shut.triangles);
    double reach(TraceScene s) {
      final host = s.names.indexOf(leafName(ref, 0)) + 1;
      var most = 0.0;
      for (var i = 0; i < s.triangles; i++) {
        if (s.hosts[i] == host) most = math.max(most, s.tri[i * 9 + 1].abs());
      }
      return most;
    }

    expect(reach(wide) - reach(shut), greaterThan(.6));
    // Vue de dehors : la porte s'escamote avec son mur.
    expect(
      RealScene.of(p, closed: false).names,
      isNot(contains(startsWith('~'))),
    );
  });
}
