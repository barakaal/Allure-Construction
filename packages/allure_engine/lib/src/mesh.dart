import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'framing.dart';
import 'geometry.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';

/// Point 3D en mètres (z vertical), réservé à l'affichage.
@immutable
class V3 {
  const V3(this.x, this.y, this.z);
  final double x, y, z;
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
}

enum FaceKind { floor, wall, wallEdge, glass, door, member }

/// Polygone plan orienté : la normale sort du solide.
@immutable
class Face3 {
  const Face3(this.kind, this.points, {this.ref, this.member});
  final FaceKind kind;
  final List<V3> points;

  /// Identifiant de la pièce, du mur ou de l'ouverture d'origine.
  final String? ref;
  final MemberKind? member;

  /// Normale de Newell (longueur = deux fois l'aire), valable aussi pour un
  /// polygone concave ou dont trois sommets sont alignés.
  V3 get normal {
    var x = 0.0, y = 0.0, z = 0.0;
    for (var i = 1; i < points.length - 1; i++) {
      final n = (points[i] - points[0]).cross(points[i + 1] - points[0]);
      x += n.x;
      y += n.y;
      z += n.z;
    }
    return V3(x, y, z);
  }
}

/// Repère d'un mur : s le long de l'axe, d en travers, z vertical.
class _WallFrame {
  _WallFrame(Plan plan, Wall w)
    : origin = plan.start(w),
      dir = (plan.end(w) - plan.start(w)).unit;
  final Pt origin, dir;

  V3 at(Rational s, Rational d, Rational z) {
    final p = origin + dir * s + dir.left * d;
    return V3(p.x.toDouble(), p.y.toDouble(), z.toDouble());
  }

  Iterable<Face3> box(
    Rational s0,
    Rational s1,
    Rational d0,
    Rational d1,
    Rational z0,
    Rational z1, {
    required FaceKind side,
    required FaceKind edge,
    String? ref,
    MemberKind? member,
  }) sync* {
    if (s1 <= s0 || z1 <= z0 || d1 <= d0) return;
    V3 c(int i) =>
        at(i & 1 == 0 ? s0 : s1, i & 2 == 0 ? d0 : d1, i & 4 == 0 ? z0 : z1);
    Face3 f(FaceKind k, List<int> i) =>
        Face3(k, [for (final x in i) c(x)], ref: ref, member: member);
    yield f(side, [0, 1, 5, 4]);
    yield f(side, [3, 2, 6, 7]);
    // Bouts verticaux : même teinte que les faces, les coins restent unis.
    yield f(side, [2, 0, 4, 6]);
    yield f(side, [1, 3, 7, 5]);
    yield f(edge, [4, 5, 7, 6]);
    yield f(edge, [2, 3, 1, 0]);
  }
}

Iterable<Face3> _floors(Plan plan) sync* {
  for (final r in plan.rooms.values) {
    yield Face3(FaceKind.floor, [
      for (final p in plan.interior(r).points)
        V3(p.x.toDouble(), p.y.toDouble(), 0),
    ], ref: r.id);
  }
}

/// Prolongement d'un mur à un coin simple, pour fermer l'angle extérieur.
Rational _cornerExtension(Plan plan, Wall w, String node) {
  final others = [
    for (final x in plan.walls.values)
      if (x.id != w.id && (x.a == node || x.b == node)) x,
  ];
  if (others.length != 1) return Rational.zero;
  final o = others.single;
  final aligned =
      (plan.end(o) - plan.start(o)).cross(plan.end(w) - plan.start(w)) ==
      Rational.zero;
  return aligned ? Rational.zero : o.thickness / rat(2);
}

/// Vue finition : planchers et murs pleins percés de leurs ouvertures, issus
/// exactement de la géométrie du plan 2D.
List<Face3> finishMesh(Plan plan) {
  final out = [..._floors(plan)];
  for (final w in plan.walls.values) {
    final f = _WallFrame(plan, w), half = w.thickness / rat(2);
    var s = -_cornerExtension(plan, w, w.a);
    final last = plan.wallLength(w) + _cornerExtension(plan, w, w.b);
    void solid(Rational a, Rational b, Rational z0, Rational z1) => out.addAll(
      f.box(
        a,
        b,
        -half,
        half,
        z0,
        z1,
        side: FaceKind.wall,
        edge: FaceKind.wallEdge,
        ref: w.id,
      ),
    );
    for (final o in plan.openingsOf(w.id)) {
      solid(s, o.offset, Rational.zero, w.height);
      solid(o.offset, o.end, Rational.zero, o.sill);
      solid(o.offset, o.end, o.top, w.height);
      if (o.kind != OpeningKind.passage) {
        final k = o.kind == OpeningKind.window ? FaceKind.glass : FaceKind.door;
        final t = half / rat(4);
        out.addAll(
          f.box(
            o.offset,
            o.end,
            -t,
            t,
            o.sill,
            o.top,
            side: k,
            edge: k,
            ref: o.id,
          ),
        );
      }
      s = o.end;
    }
    solid(s, last, Rational.zero, w.height);
  }
  return out;
}

/// Vue structure : planchers et pièces d'ossature positionnées par [frame].
List<Face3> structureMesh(
  Plan plan,
  WallFraming Function(Wall) frame, {
  required Quantity memberDepth,
}) {
  final out = [..._floors(plan)];
  final half = memberDepth.si / rat(2);
  for (final w in plan.walls.values) {
    final f = _WallFrame(plan, w);
    for (final m in frame(w).members) {
      // Un linteau sans hauteur connue n'est pas représentable.
      out.addAll(
        f.box(
          m.s0,
          m.s1,
          -half,
          half,
          m.z0,
          m.z1,
          side: FaceKind.member,
          edge: FaceKind.member,
          ref: w.id,
          member: m.kind,
        ),
      );
    }
  }
  return out;
}
