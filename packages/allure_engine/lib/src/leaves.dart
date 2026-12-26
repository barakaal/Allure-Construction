import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'items.dart';
import 'mesh.dart';
import 'plan.dart';

/// Déplacement rigide d'un vantail : rotation, puis translation.
@immutable
class Pose {
  const Pose(this.x, this.y, this.z, this.at);

  /// Tourne de [angle] radians autour de l'axe unitaire [axis] passant par
  /// [pivot], puis glisse de [slide].
  factory Pose.turn(
    V3 pivot,
    V3 axis,
    double angle, [
    V3 slide = const V3(0, 0, 0),
  ]) {
    final c = math.cos(angle), s = math.sin(angle);
    V3 spin(V3 v) => v * c + axis.cross(v) * s + axis * (axis.dot(v) * (1 - c));
    final r = Pose(
      spin(const V3(1, 0, 0)),
      spin(const V3(0, 1, 0)),
      spin(const V3(0, 0, 1)),
      const V3(0, 0, 0),
    );
    return Pose(r.x, r.y, r.z, pivot - r.point(pivot) + slide);
  }

  factory Pose.slide(V3 by) =>
      Pose(const V3(1, 0, 0), const V3(0, 1, 0), const V3(0, 0, 1), by);

  /// Images des trois axes, et de l'origine.
  final V3 x, y, z, at;

  V3 direction(V3 v) => x * v.x + y * v.y + z * v.z;
  V3 point(V3 v) => direction(v) + at;

  /// Le même mouvement, [dz] plus haut.
  Pose lifted(double dz) {
    final p = V3(0, 0, dz);
    return Pose(x, y, z, at + p - direction(p));
  }

  /// Colonnes d'une matrice 4 × 4.
  List<double> get matrix => [
    x.x, x.y, x.z, 0, //
    y.x, y.y, y.z, 0,
    z.x, z.y, z.z, 0,
    at.x, at.y, at.z, 1,
  ];
}

/// Nombre de vantaux mobiles de [o]; zéro pour un passage ou un vitrage fixe.
int leafCount(Opening o) {
  if (o.kind == OpeningKind.passage) return 0;
  return switch (styleOf(o).id) {
    'casement' => (o.end - o.offset).toDouble() > .75 ? 2 : 1,
    'double' => 2,
    'bifold' || 'garage' => 4,
    'picture' => 0,
    _ => 1,
  };
}

/// Repère d'une ouverture, tous niveaux confondus : [base] est la hauteur du
/// plancher de son niveau dans la scène.
String leafRef(double base, String opening) =>
    '~${base.toStringAsFixed(3)}~$opening';

/// Nom du vantail [leaf] de l'ouverture [ref] dans un maillage.
String leafName(String ref, int leaf) => '$ref~$leaf';

/// Place de chaque vantail de [o] quand l'ouverture est ouverte à [t], de 0
/// (fermée) à 1. Mouvement d'illustration : il ne remplace pas la fiche du
/// fabricant pour les dégagements.
List<Pose> leafPoses(Plan plan, Opening o, double t) {
  final count = leafCount(o);
  if (count == 0) return const [];
  final w = plan.walls[o.wallId]!, from = plan.start(w);
  final f = LineFrame(from, (plan.end(w) - from).unit);
  final a = o.offset.toDouble(), b = o.end.toDouble(), wide = b - a;
  final z0 = o.sill.toDouble(), z1 = o.top.toDouble(), high = z1 - z0;
  const up = V3(0, 0, 1);
  final along = V3(f.ux, f.uy, 0), left = V3(-f.uy, f.ux, 0);

  // Côté intérieur d'un mur extérieur; sinon le sens choisi.
  final owners = plan.roomsOf(w.id);
  var inside = o.swingLeft ? 1.0 : -1.0;
  if (owners.length == 1) {
    final r = owners.single, i = r.nodeIds.indexOf(w.a);
    inside = r.nodeIds[(i + 1) % r.nodeIds.length] == w.b ? 1 : -1;
  }

  /// Vantail pivotant sur [s]; [far] : +1 s'il s'étend vers la fin du mur.
  Pose hinge(double s, double far, double side, double angle) =>
      Pose.turn(f.at(s, side * .02, 0), up, far * side * angle * t);

  final swing = o.swingLeft ? 1.0 : -1.0;
  const full = 88 * math.pi / 180;
  switch (styleOf(o).id) {
    case 'casement':
      // S'ouvre vers le dehors.
      return [
        if (count == 2) ...[
          hinge(a, 1, -inside, 70 * math.pi / 180),
          hinge(b, -1, -inside, 70 * math.pi / 180),
        ] else
          hinge(
            o.hingeAtEnd ? b : a,
            o.hingeAtEnd ? -1 : 1,
            -inside,
            70 * math.pi / 180,
          ),
      ];
    case 'double':
      return [hinge(a, 1, swing, full), hinge(b, -1, swing, full)];
    case 'sliding':
      return [Pose.slide(along * ((wide / 2 - .025) * t))];
    case 'patio':
      return [Pose.slide(along * ((wide / 2 - .035) * t))];
    case 'hung':
      return [Pose.slide(up * ((high / 2 - .025) * t))];
    case 'pocket':
      // Rentre dans le mur, du côté opposé à la poignée.
      final room = o.hingeAtEnd ? plan.wallLength(w).toDouble() - b : a;
      final by = math.min(wide - .08, math.max(wide * .25, room - .06)) * t;
      return [Pose.slide(along * (o.hingeAtEnd ? by : -by))];
    case 'bifold':
      final q = wide / 4, angle = 82 * math.pi / 180 * t;
      List<Pose> pair(double s, double far) {
        final first = Pose.turn(f.at(s, 0, 0), up, far * swing * angle);
        final joint = f.at(s + far * q, 0, 0);
        return [
          first,
          Pose.turn(
            joint,
            up,
            -far * swing * angle,
            first.point(joint) - joint,
          ),
        ];
      }

      final l = pair(a, 1), r = pair(b, -1);
      return [l[0], l[1], r[1], r[0]];
    case 'garage':
      // Panneaux qui montent, puis se couchent sous le plafond.
      final h = high / 4, inward = left * inside;
      return [
        for (var i = 0; i < 4; i++)
          () {
            final c = z0 + h * (i + .5), s = c + high * t;
            final top = z1 + h * .25, over = math.max(0.0, s - top);
            final k = (over / h).clamp(0.0, 1.0);
            final mid = f.at((a + b) / 2, 0, c);
            return Pose.turn(
              mid,
              along,
              -inside * k * math.pi / 2,
              up * (math.min(s, top) - c) + inward * over,
            );
          }(),
      ];
    case 'basement':
      return [
        Pose.turn(f.at(a, 0, z0), along, -inside * 38 * math.pi / 180 * t),
      ];
    default:
      return [hinge(o.hingeAtEnd ? b : a, o.hingeAtEnd ? -1 : 1, swing, full)];
  }
}

/// Vantaux de [faces] à leur place, pour les ouvertures de [open] (de 0 à 1).
Iterable<Face3> swung(
  Plan plan,
  Iterable<Face3> faces,
  Map<String, double> open,
) sync* {
  final poses = <String, List<Pose>>{};
  for (final f in faces) {
    final k = f.leaf, t = open[f.ref];
    if (k == null || t == null) continue;
    final o = plan.openings[f.ref];
    if (o == null) continue;
    final p = (poses[o.id] ??= leafPoses(plan, o, t))[k];
    yield f.withPoints([for (final v in f.points) p.point(v)]);
  }
}

/// Porte que l'on franchirait en allant de (x, y) vers (dx, dy) : la première
/// ouverture au sol du premier mur rencontré. `null` si le mur est plein.
Opening? doorAhead(Plan plan, double x, double y, double dx, double dy) {
  Opening? best;
  var least = 1.0;
  for (final w in plan.walls.values) {
    final a = plan.start(w), u = (plan.end(w) - a).unit;
    final f = LineFrame(a, u);
    final px = x - f.ox, py = y - f.oy;
    final off = -px * f.uy + py * f.ux, go = -dx * f.uy + dy * f.ux;
    if (go.abs() < 1e-9) continue;
    final t = -off / go;
    if (t < 0 || t > least) continue;
    final s = (px + dx * t) * f.ux + (py + dy * t) * f.uy;
    if (s < 0 || s > plan.wallLength(w).toDouble()) continue;
    least = t;
    best = plan
        .openingsOf(w.id)
        .where(
          (o) =>
              o.sill.signum == 0 &&
              s > o.offset.toDouble() &&
              s < o.end.toDouble(),
        )
        .firstOrNull;
  }
  return best;
}
