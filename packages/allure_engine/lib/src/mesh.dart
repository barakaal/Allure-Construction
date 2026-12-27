import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'framing.dart';
import 'geometry.dart';
import 'items.dart';
import 'leaves.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'shell.dart';
import 'stairs.dart';

/// Point 3D en mètres (z vertical), réservé à l'affichage.
@immutable
class V3 {
  const V3(this.x, this.y, this.z);
  final double x, y, z;
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  double get length => math.sqrt(dot(this));
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
}

enum FaceKind { floor, wall, wallEdge, trim, glass, door, item, member }

/// Polygone plan orienté : la normale sort du solide.
@immutable
class Face3 {
  const Face3(
    this.kind,
    this.points, {
    this.ref,
    this.member,
    this.color,
    this.host,
    this.finish,
    this.leaf,
  });
  final FaceKind kind;
  final List<V3> points;

  /// Identifiant de la pièce, du mur ou de l'ouverture d'origine.
  final String? ref;
  final MemberKind? member;

  /// Couleur ARGB imposée; sinon celle de la catégorie.
  final int? color;

  /// Mur dont la face suit la visibilité : en vue intérieure, les murs placés
  /// devant l'observateur sont escamotés avec ce qu'ils portent.
  final String? host;

  /// Matière dessinée sur la face, pour les surfaces extérieures.
  final SurfaceFinish? finish;

  /// Rang du vantail mobile dont la face fait partie (voir leaves.dart).
  final int? leaf;

  Face3 withPoints(List<V3> p) => Face3(
    kind,
    p,
    ref: ref,
    member: member,
    color: color,
    host: host,
    finish: finish,
    leaf: leaf,
  );

  /// La même face, qui ne fait plus partie d'un vantail mobile.
  Face3 get fixed => Face3(
    kind,
    points,
    ref: ref,
    member: member,
    color: color,
    host: host,
    finish: finish,
  );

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

/// Repère d'un mur ou d'une pièce de bois : s le long de l'axe, d en travers
/// (positif à gauche), z vertical.
class LineFrame {
  LineFrame(Pt origin, Pt dir)
    : this.raw(
        origin.x.toDouble(),
        origin.y.toDouble(),
        dir.x.toDouble(),
        dir.y.toDouble(),
      );
  const LineFrame.raw(this.ox, this.oy, this.ux, this.uy);
  final double ox, oy, ux, uy;

  V3 at(double s, double d, double z) =>
      V3(ox + ux * s - uy * d, oy + uy * s + ux * d, z);

  /// Boîte dont chaque face peut avoir sa couleur : [right] (d0), [left] (d1),
  /// [end] (bouts) et [edge] (dessus et dessous).
  Iterable<Face3> box(
    double s0,
    double s1,
    double d0,
    double d1,
    double z0,
    double z1, {
    required FaceKind kind,
    FaceKind? edgeKind,
    int? right,
    int? left,
    int? end,
    int? edge,
    String? ref,
    MemberKind? member,
    String? host,
    SurfaceFinish? rightFinish,
    SurfaceFinish? leftFinish,
    int? leaf,
  }) sync* {
    if (s1 - s0 < 1e-6 || z1 - z0 < 1e-6 || d1 - d0 < 1e-6) return;
    V3 c(int i) =>
        at(i & 1 == 0 ? s0 : s1, i & 2 == 0 ? d0 : d1, i & 4 == 0 ? z0 : z1);
    Face3 f(FaceKind k, int? color, List<int> i, [SurfaceFinish? finish]) =>
        Face3(
          k,
          [for (final x in i) c(x)],
          ref: ref,
          member: member,
          color: color,
          host: host,
          finish: finish,
          leaf: leaf,
        );
    yield f(kind, right, [0, 1, 5, 4], rightFinish);
    yield f(kind, left, [3, 2, 6, 7], leftFinish);
    yield f(kind, end, [2, 0, 4, 6]);
    yield f(kind, end, [1, 3, 7, 5]);
    yield f(edgeKind ?? kind, edge, [4, 5, 7, 6]);
    yield f(edgeKind ?? kind, edge, [2, 3, 1, 0]);
  }
}

/// Planchers, percés des trémies [holes] (contours convexes antihoraires).
Iterable<Face3> floorFaces(
  Plan plan, {
  List<List<(double, double)>> holes = const [],
}) sync* {
  for (final r in plan.rooms.values) {
    var parts = [
      [
        for (final p in plan.interior(r).points)
          (p.x.toDouble(), p.y.toDouble()),
      ],
    ];
    for (final h in holes) {
      parts = [for (final p in parts) ...outsideOf(p, h)];
    }
    for (final p in parts) {
      yield Face3(
        FaceKind.floor,
        [for (final (x, y) in p) V3(x, y, 0)],
        ref: r.id,
        color: (floorFinishes[r.floor] ?? floorFinishes[defaultFloor]!).color,
      );
    }
  }
}

/// Partie de [poly] hors de [hole], convexe et antihoraire.
List<List<(double, double)>> outsideOf(
  List<(double, double)> poly,
  List<(double, double)> hole,
) {
  final out = <List<(double, double)>>[];
  var rest = poly;
  for (var i = 0; i < hole.length; i++) {
    final (ax, ay) = hole[i];
    final (bx, by) = hole[(i + 1) % hole.length];
    List<(double, double)> half(int sign) {
      double side((double, double) p) =>
          sign * ((bx - ax) * (p.$2 - ay) - (by - ay) * (p.$1 - ax));
      final kept = <(double, double)>[];
      for (var k = 0; k < rest.length; k++) {
        final p = rest[k], q = rest[(k + 1) % rest.length];
        final a = side(p), b = side(q);
        if (a >= 0) kept.add(p);
        if ((a > 0 && b < 0) || (a < 0 && b > 0)) {
          final t = a / (a - b);
          kept.add((p.$1 + (q.$1 - p.$1) * t, p.$2 + (q.$2 - p.$2) * t));
        }
      }
      return _area(kept) > 1e-6 ? kept : const [];
    }

    final away = half(-1), inside = half(1);
    if (inside.isEmpty) return [poly];
    if (away.isNotEmpty) out.add(away);
    rest = inside;
  }
  return out;
}

/// Volume convexe : intersection des demi-espaces n·p ≤ d.
typedef Solid = List<(V3 n, double d)>;

/// Parties d'un polygone convexe hors de [solid]. Une face posée sur le bord
/// est dehors.
List<List<V3>> outsideSolid(List<V3> poly, Solid solid) {
  const e = 1e-6;
  final out = <List<V3>>[];
  var rest = poly;
  for (final (n, d) in solid) {
    final s = [for (final p in rest) n.dot(p) - d];
    if (s.every((v) => v >= -e)) return [poly];
    if (s.every((v) => v <= e)) continue;
    final away = <V3>[], inside = <V3>[];
    for (var i = 0; i < rest.length; i++) {
      final j = (i + 1) % rest.length, p = rest[i], q = rest[j];
      if (s[i] >= -e) away.add(p);
      if (s[i] <= e) inside.add(p);
      if ((s[i] > e && s[j] < -e) || (s[i] < -e && s[j] > e)) {
        final m = p + (q - p) * (s[i] / (s[i] - s[j]));
        away.add(m);
        inside.add(m);
      }
    }
    if (away.length > 2) out.add(away);
    if (inside.length < 3) return [poly];
    rest = inside;
  }
  return out;
}

/// Parties hors de tous les [solids].
List<List<V3>> outsideAll(List<V3> poly, Iterable<Solid> solids) {
  var parts = [poly];
  for (final s in solids) {
    parts = [for (final p in parts) ...outsideSolid(p, s)];
  }
  return parts;
}

/// Colonne verticale sur un polygone convexe antihoraire, à partir de [from].
Solid column(List<(double, double)> p, [double? from]) => [
  if (from != null) (const V3(0, 0, -1), -from),
  for (var i = 0; i < p.length; i++)
    () {
      final (ax, ay) = p[i];
      final (bx, by) = p[(i + 1) % p.length];
      final l = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
      final n = V3((by - ay) / l, (ax - bx) / l, 0);
      return (n, n.x * ax + n.y * ay);
    }(),
];

double _area(List<(double, double)> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final (ax, ay) = p[i];
    final (bx, by) = p[(i + 1) % p.length];
    s += ax * by - ay * bx;
  }
  return s.abs() / 2;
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

/// Longueur dessinée d'un mur, coins compris.
Rational drawnLength(Plan plan, Wall w) =>
    plan.wallLength(w) +
    _cornerExtension(plan, w, w.a) +
    _cornerExtension(plan, w, w.b);

int argb(String hex) => 0xFF000000 | int.parse(hex, radix: 16);

const _trim = 0xFFFAFAF8;

/// Hauteur du muret laissé visible quand un mur est escamoté.
const cutHeight = 0.12;

/// Vue finition : planchers, murs percés de leurs ouvertures, moulures,
/// menuiseries et objets. La géométrie des murs est exactement celle du plan;
/// moulures, menuiseries et objets sont décoratifs.
List<Face3> finishMesh(Plan plan) {
  final out = [...floorFaces(plan)];
  for (final w in plan.walls.values) {
    out.addAll(wallMesh(plan, w));
  }
  for (final i in plan.items.values) {
    out.addAll(itemMesh(i));
  }
  return out;
}

/// Vrai si la pièce est à gauche du mur, orienté de a vers b.
bool? _roomSide(Plan plan, Wall w) {
  for (final r in plan.rooms.values) {
    final i = r.nodeIds.indexOf(w.a), n = r.nodeIds.length;
    if (i < 0) continue;
    if (r.nodeIds[(i + 1) % n] == w.b) return true;
    if (r.nodeIds[(i + n - 1) % n] == w.b) return false;
  }
  return null;
}

int claddingColor(Shell s) => s.claddingColor == null
    ? (claddings[s.cladding] ?? claddings[defaultCladding]!).color
    : argb(s.claddingColor!);

/// Un mur, ses ouvertures et ses moulures.
Iterable<Face3> wallMesh(Plan plan, Wall w) sync* {
  final dir = (plan.end(w) - plan.start(w)).unit;
  final f = LineFrame(plan.start(w), dir);
  final half = w.thickness.toDouble() / 2, height = w.height.toDouble();
  final clad = claddings[plan.shell.cladding] ?? claddings[defaultCladding]!;
  final outside = claddingColor(plan.shell);
  final outer = plan.roomsOf(w.id).length < 2;
  bool open(bool left) => outer && _roomSide(plan, w) != left;
  int side(bool left) {
    for (final r in plan.rooms.values) {
      final i = r.nodeIds.indexOf(left ? w.a : w.b);
      if (i >= 0 &&
          r.nodeIds[(i + 1) % r.nodeIds.length] == (left ? w.b : w.a)) {
        return argb(r.paint ?? defaultPaint);
      }
    }
    return outside;
  }

  final left = side(true), right = side(false);
  Iterable<Face3> solid(double a, double b, double z0, double z1) sync* {
    // Le bas du mur reste visible lorsque le haut est escamoté.
    for (final (lo, hi, host) in [
      (z0, math.min(z1, cutHeight), null),
      (math.max(z0, cutHeight), z1, w.id),
    ]) {
      yield* f.box(
        a,
        b,
        -half,
        half,
        lo,
        hi,
        kind: FaceKind.wall,
        edgeKind: FaceKind.wallEdge,
        right: right,
        left: left,
        end: open(false) ? right : left,
        rightFinish: open(false) ? clad : null,
        leftFinish: open(true) ? clad : null,
        ref: w.id,
        host: host,
      );
    }
  }

  var s = -_cornerExtension(plan, w, w.a).toDouble();
  final last = (plan.wallLength(w) + _cornerExtension(plan, w, w.b)).toDouble();
  for (final o in plan.openingsOf(w.id)) {
    final a = o.offset.toDouble(), b = o.end.toDouble();
    final z0 = o.sill.toDouble(), z1 = o.top.toDouble();
    yield* solid(s, a, 0, height);
    yield* solid(a, b, 0, z0);
    yield* solid(a, b, z1, height);
    yield* _opening(f, o, half, w.id, a, b, z0, z1);
    s = b;
  }
  yield* solid(s, last, 0, height);

  // Plinthes, interrompues aux portes.
  for (final r in plan.roomsOf(w.id)) {
    final i = r.nodeIds.indexOf(w.a);
    final onLeft = r.nodeIds[(i + 1) % r.nodeIds.length] == w.b;
    final face = plan.interior(r).faces.firstWhere((x) => x.wallId == w.id);
    var from = face.s0.toDouble();
    Iterable<Face3> board(double a, double b) => f.box(
      a,
      b,
      onLeft ? half : -half - .012,
      onLeft ? half + .012 : -half,
      0,
      .1,
      kind: FaceKind.trim,
      right: _trim,
      left: _trim,
      end: _trim,
      edge: _trim,
      ref: w.id,
    );
    for (final o in plan.openingsOf(w.id)) {
      if (o.sill != Rational.zero) continue;
      yield* board(from, o.offset.toDouble() - .06);
      from = o.end.toDouble() + .06;
    }
    yield* board(from, face.s1.toDouble());
  }
}

/// Peau d'un mur pour le mode réel : une seule trame de coupes pour tout le
/// mur, donc aucun joint ouvert, et rien au-delà des coins de la pièce, où la
/// lumière du dehors se mêlerait à celle du dedans.
Iterable<Face3> wallSkin(Plan plan, Wall w) sync* {
  final f = LineFrame(plan.start(w), (plan.end(w) - plan.start(w)).unit);
  final half = w.thickness.toDouble() / 2, height = w.height.toDouble();
  final clad = claddings[plan.shell.cladding] ?? claddings[defaultCladding]!;
  final outside = claddingColor(plan.shell), rooms = plan.roomsOf(w.id);
  final length = plan.wallLength(w).toDouble();
  final first = -_cornerExtension(plan, w, w.a).toDouble();
  final last = length + _cornerExtension(plan, w, w.b).toDouble();
  final holes = [
    for (final o in plan.openingsOf(w.id))
      (
        o.offset.toDouble(),
        o.end.toDouble(),
        o.sill.toDouble(),
        o.top.toDouble(),
      ),
  ];

  // Étendue visible, couleur et matière de chaque côté.
  const under = .02;
  final spans = <bool, (double, double, int)>{};
  // Partie vue de la pièce; le reste est glissé dans les murs voisins.
  final bare = <bool, (double, double)>{};
  final cuts = {first, last};
  for (final r in rooms) {
    final i = r.nodeIds.indexOf(w.a);
    final left = r.nodeIds[(i + 1) % r.nodeIds.length] == w.b;
    final face = plan.interior(r).faces.firstWhere((x) => x.wallId == w.id);
    var a = face.s0.toDouble(), b = face.s1.toDouble();
    if (a > b) (a, b) = (b, a);
    cuts.addAll([a, b]);
    bare[left] = (a, b);
    // Glissée de deux centimètres dans le mur voisin, sauf à un angle saillant.
    if (a > 0) cuts.add(a -= under);
    if (b < length) cuts.add(b += under);
    // Deux murs alignés se recouvrent d'un millimètre : aucun jour entre eux.
    if (a.abs() < 1e-6) cuts.add(a = -.001);
    if ((b - length).abs() < 1e-6) cuts.add(b = length + .001);
    spans[left] = (a, b, argb(r.paint ?? defaultPaint));
  }
  for (final (a, b, _, _) in holes) {
    cuts.addAll([a, b]);
  }
  List<double> sorted(Iterable<double> v) {
    final l = [...v]..sort(), out = <double>[];
    for (final x in l) {
      if (out.isEmpty || x - out.last > 1e-6) out.add(x);
    }
    return out;
  }

  final xs = sorted(cuts);
  final zs = sorted([
    0,
    if (cutHeight < height) cutHeight,
    height,
    for (final (_, _, lo, hi) in holes) ...[lo, hi],
  ]).where((z) => z >= 0 && z <= height + 1e-6).toList();
  String? host(double z) => z > cutHeight ? w.id : null;
  bool empty(double x, double z) =>
      holes.any((h) => x > h.$1 && x < h.$2 && z > h.$3 && z < h.$4);
  Face3 quad(
    List<(double, double, double)> p,
    int? color,
    double z, {
    SurfaceFinish? finish,
    FaceKind kind = FaceKind.wall,
  }) => Face3(
    kind,
    [for (final (s, d, z) in p) f.at(s, d, z)],
    color: color,
    ref: w.id,
    host: host(z),
    finish: finish,
  );

  for (final left in [false, true]) {
    final span = spans[left], d = left ? half : -half;
    final (from, to, color) = span ?? (first, last, outside);
    final finish = span == null && rooms.length < 2 ? clad : null;
    final (seen, end) = bare[left] ?? (first, last);
    for (var i = 0; i + 1 < xs.length; i++) {
      final a = xs[i], b = xs[i + 1], x = (a + b) / 2;
      if (x < from || x > to) continue;
      for (var j = 0; j + 1 < zs.length; j++) {
        final lo = zs[j], hi = zs[j + 1], z = (lo + hi) / 2;
        if (empty(x, z)) continue;
        yield quad(
          left
              ? [(b, d, lo), (a, d, lo), (a, d, hi), (b, d, hi)]
              : [(a, d, lo), (b, d, lo), (b, d, hi), (a, d, hi)],
          color,
          z,
          finish: finish,
          kind: x < seen || x > end ? FaceKind.wallEdge : FaceKind.wall,
        );
      }
    }
  }
  final edge = spans[true]?.$3 ?? spans[false]?.$3 ?? outside;
  // Bouts du mur et tableaux des ouvertures.
  for (var j = 0; j + 1 < zs.length; j++) {
    final lo = zs[j], hi = zs[j + 1], z = (lo + hi) / 2;
    for (var i = 0; i < xs.length; i++) {
      final x = xs[i];
      final before = i > 0 && !empty((xs[i - 1] + x) / 2, z);
      final after = i + 1 < xs.length && !empty((x + xs[i + 1]) / 2, z);
      if (before == after) continue;
      final end = i == 0 || i + 1 == xs.length;
      final color = end ? outside : edge;
      yield quad(
        after
            ? [(x, half, lo), (x, -half, lo), (x, -half, hi), (x, half, hi)]
            : [(x, -half, lo), (x, half, lo), (x, half, hi), (x, -half, hi)],
        color,
        z,
        kind: end ? FaceKind.wallEdge : FaceKind.wall,
      );
    }
  }
  // Appuis, linteaux, dessus du mur et coupe laissée par un haut escamoté.
  for (var i = 0; i + 1 < xs.length; i++) {
    final a = xs[i], b = xs[i + 1], x = (a + b) / 2;
    for (var j = 0; j < zs.length; j++) {
      final z = zs[j];
      final below = j > 0 && !empty(x, (zs[j - 1] + z) / 2);
      final above = j + 1 < zs.length && !empty(x, (z + zs[j + 1]) / 2);
      final cut = below && above && z == cutHeight;
      if (below && (!above || cut)) {
        final top = !above && j + 1 == zs.length;
        yield quad(
          [(a, -half, z), (b, -half, z), (b, half, z), (a, half, z)],
          top || cut ? null : edge,
          z,
          kind: top || cut ? FaceKind.wallEdge : FaceKind.wall,
        );
      } else if (above && !below && j > 0) {
        yield quad(
          [(a, half, z), (b, half, z), (b, -half, z), (a, -half, z)],
          edge,
          z + .001,
        );
      }
    }
  }
  yield* wallMesh(
    plan,
    w,
  ).where((x) => x.kind != FaceKind.wall && x.kind != FaceKind.wallEdge);
}

const _glassColor = 0x5A8FC3DC;
const _doorColor = 0xFFF1EFEA;
const _entryColor = 0xFF7A3B2E;
const _metal = 0xFF4A4F55;

Iterable<Face3> _opening(
  LineFrame f,
  Opening o,
  double half,
  String wall,
  double a,
  double b,
  double z0,
  double z1,
) sync* {
  // Vantail en cours de dessin; `null` pour ce qui ne bouge pas.
  int? moving;
  Iterable<Face3> box(
    double s0,
    double s1,
    double d0,
    double d1,
    double lo,
    double hi,
    int color, [
    FaceKind kind = FaceKind.door,
  ]) => f.box(
    s0,
    s1,
    d0,
    d1,
    lo,
    hi,
    kind: kind,
    right: color,
    left: color,
    end: color,
    edge: color,
    ref: o.id,
    host: wall,
    leaf: moving,
  );
  final style = styleOf(o).id;
  final window = o.kind == OpeningKind.window;
  // Cadrages de chaque côté.
  if (style != 'garage') {
    const t = .012, c = .06;
    for (final (d0, d1) in [(-half - t, -half), (half, half + t)]) {
      final low = window ? z0 - c : z0;
      yield* box(a - c, a, d0, d1, low, z1 + c, _trim, FaceKind.trim);
      yield* box(b, b + c, d0, d1, low, z1 + c, _trim, FaceKind.trim);
      yield* box(a, b, d0, d1, z1, z1 + c, _trim, FaceKind.trim);
      if (window) {
        yield* box(a, b, d0, d1, z0 - c, z0, _trim, FaceKind.trim);
      }
    }
  }
  if (o.kind == OpeningKind.passage) return;
  final w = b - a, m = (a + b) / 2;

  /// Panneau vitré encadré.
  Iterable<Face3> pane(
    double s0,
    double s1,
    double d,
    double lo,
    double hi,
    int frame, [
    double rail = .05,
  ]) sync* {
    yield* box(s0, s0 + rail, d - .02, d + .02, lo, hi, frame);
    yield* box(s1 - rail, s1, d - .02, d + .02, lo, hi, frame);
    yield* box(s0 + rail, s1 - rail, d - .02, d + .02, lo, lo + rail, frame);
    yield* box(s0 + rail, s1 - rail, d - .02, d + .02, hi - rail, hi, frame);
    yield* box(
      s0 + rail,
      s1 - rail,
      d - .004,
      d + .004,
      lo + rail,
      hi - rail,
      _glassColor,
      FaceKind.glass,
    );
  }

  /// Vantail plein à deux panneaux, avec poignée du côté [handle].
  Iterable<Face3> leaf(double s0, double s1, int color, double? handle) sync* {
    yield* box(s0, s1, -.02, .02, z0, z1, color);
    final p = math.min(.12, (s1 - s0) * .2), h = z1 - z0;
    for (final (lo, hi) in [(.08, .42), (.48, .92)]) {
      for (final (d0, d1) in [(-.026, -.02), (.02, .026)]) {
        yield* box(s0 + p, s1 - p, d0, d1, z0 + h * lo, z0 + h * hi, color);
      }
    }
    if (handle != null) {
      for (final (d0, d1) in [(-.07, -.026), (.026, .07)]) {
        yield* box(handle - .05, handle + .05, d0, d1, .95, .98, _metal);
      }
    }
  }

  // Le numéro du vantail est lu au moment où chaque face est produite.
  switch (style) {
    case 'casement':
      moving = 0;
      if (leafCount(o) == 2) {
        yield* pane(a, m, 0, z0, z1, _trim);
        moving = 1;
        yield* pane(m, b, 0, z0, z1, _trim);
      } else {
        yield* pane(a, b, 0, z0, z1, _trim);
      }
    case 'sliding':
      yield* pane(m - .025, b, -.025, z0, z1, _trim);
      moving = 0;
      yield* pane(a, m + .025, .025, z0, z1, _trim);
    case 'hung':
      final z = (z0 + z1) / 2;
      yield* pane(a, b, .025, z - .025, z1, _trim);
      moving = 0;
      yield* pane(a, b, -.025, z0, z + .025, _trim);
    case 'patio':
      yield* pane(m - .035, b, -.025, z0, z1, _metal, .07);
      moving = 0;
      yield* pane(a, m + .035, .025, z0, z1, _metal, .07);
    case 'double':
      moving = 0;
      yield* leaf(a, m, _doorColor, m - .08);
      moving = 1;
      yield* leaf(m, b, _doorColor, m + .08);
    case 'bifold':
      for (var i = 0; i < 4; i++) {
        moving = i;
        yield* leaf(
          a + w * i / 4 + .003,
          a + w * (i + 1) / 4 - .003,
          _doorColor,
          null,
        );
      }
    case 'garage':
      for (var i = 0; i < 4; i++) {
        moving = i;
        yield* box(
          a,
          b,
          -.025,
          .025,
          z0 + (z1 - z0) * i / 4 + .005,
          z0 + (z1 - z0) * (i + 1) / 4 - .005,
          _doorColor,
        );
      }
    case 'swing' || 'entry' || 'pocket':
      moving = 0;
      final handle = o.hingeAtEnd ? a + .08 : b - .08;
      yield* leaf(a, b, style == 'entry' ? _entryColor : _doorColor, handle);
    default:
      if (leafCount(o) > 0) moving = 0;
      yield* pane(a, b, 0, z0, z1, _trim);
  }
}

/// Volumes d'un objet, d'après son modèle de catalogue.
Iterable<Face3> itemMesh(Item i) sync* {
  final t = itemType(i.type), f = ItemFrame(i);
  final base = i.color == null ? t.color : argb(i.color!);
  final z = i.elevation.toDouble(), h = i.height.toDouble();
  final host = hangsOn(i);
  for (final p in partsOf(i)) {
    final color = p.color ?? base;
    final cx = (p.x0 + p.x1) / 2, cy = (p.y0 + p.y1) / 2;
    final rx = (p.x1 - p.x0) / 2, ry = (p.y1 - p.y0) / 2;
    final big = math.max(rx * f.w, ry * f.d);
    final o = p.outline;
    final n = o != null
        ? o.length
        : p.round
        ? (big < .06 ? 6 : (big < .2 ? 10 : 16))
        : 4;
    // Sommets antihoraires de la section, en coordonnées réduites.
    final ring = [
      for (var k = 0; k < n; k++)
        if (o != null)
          (o[k].$1 - cx, o[k].$2 - cy)
        else if (p.round)
          (
            math.cos(2 * math.pi * k / n) * rx,
            math.sin(2 * math.pi * k / n) * ry,
          )
        else
          (k == 0 || k == 3 ? -rx : rx, k < 2 ? -ry : ry),
    ];
    V3 at((double, double) q, double scale, double fz) {
      final (x, y) = f.at(cx + q.$1 * scale, cy + q.$2 * scale);
      final up =
          (rx == 0 ? 0 : p.lift.$1 * (q.$1 + rx) / (2 * rx)) +
          (ry == 0 ? 0 : p.lift.$2 * (q.$2 + ry) / (2 * ry));
      return V3(x, y, z + h * (fz + up));
    }

    final low = [for (final q in ring) at(q, 1, p.z0)];
    final high = [for (final q in ring) at(q, p.top, p.z1)];
    Face3 face(List<V3> v) =>
        Face3(FaceKind.item, v, ref: i.id, color: color, host: host);
    for (var k = 0; k < n; k++) {
      final j = (k + 1) % n;
      yield face([low[k], low[j], high[j], high[k]]);
    }
    yield face(high);
    if (z + p.z0 * h > .005) yield face(low.reversed.toList());
  }
}
