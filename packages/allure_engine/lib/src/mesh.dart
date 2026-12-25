import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'framing.dart';
import 'geometry.dart';
import 'items.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';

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

  Face3 withPoints(List<V3> p) =>
      Face3(kind, p, ref: ref, member: member, color: color, host: host);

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
  }) sync* {
    if (s1 - s0 < 1e-6 || z1 - z0 < 1e-6 || d1 - d0 < 1e-6) return;
    V3 c(int i) =>
        at(i & 1 == 0 ? s0 : s1, i & 2 == 0 ? d0 : d1, i & 4 == 0 ? z0 : z1);
    Face3 f(FaceKind k, int? color, List<int> i) => Face3(
      k,
      [for (final x in i) c(x)],
      ref: ref,
      member: member,
      color: color,
      host: host,
    );
    yield f(kind, right, [0, 1, 5, 4]);
    yield f(kind, left, [3, 2, 6, 7]);
    yield f(kind, end, [2, 0, 4, 6]);
    yield f(kind, end, [1, 3, 7, 5]);
    yield f(edgeKind ?? kind, edge, [4, 5, 7, 6]);
    yield f(edgeKind ?? kind, edge, [2, 3, 1, 0]);
  }
}

Iterable<Face3> floorFaces(Plan plan) sync* {
  for (final r in plan.rooms.values) {
    yield Face3(
      FaceKind.floor,
      [
        for (final p in plan.interior(r).points)
          V3(p.x.toDouble(), p.y.toDouble(), 0),
      ],
      ref: r.id,
      color: (floorFinishes[r.floor] ?? floorFinishes[defaultFloor]!).color,
    );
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

int argb(String hex) => 0xFF000000 | int.parse(hex, radix: 16);

const _outside = 0xFFD8D2C6;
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

/// Un mur, ses ouvertures et ses moulures.
Iterable<Face3> wallMesh(Plan plan, Wall w) sync* {
  final dir = (plan.end(w) - plan.start(w)).unit;
  final f = LineFrame(plan.start(w), dir);
  final half = w.thickness.toDouble() / 2, height = w.height.toDouble();
  int side(bool left) {
    for (final r in plan.rooms.values) {
      final i = r.nodeIds.indexOf(left ? w.a : w.b);
      if (i >= 0 &&
          r.nodeIds[(i + 1) % r.nodeIds.length] == (left ? w.b : w.a)) {
        return argb(r.paint ?? defaultPaint);
      }
    }
    return _outside;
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
        end: right == _outside ? right : left,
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

  switch (style) {
    case 'casement':
      if (w > .75) {
        yield* pane(a, m, 0, z0, z1, _trim);
        yield* pane(m, b, 0, z0, z1, _trim);
      } else {
        yield* pane(a, b, 0, z0, z1, _trim);
      }
    case 'sliding':
      yield* pane(a, m + .025, .025, z0, z1, _trim);
      yield* pane(m - .025, b, -.025, z0, z1, _trim);
    case 'hung':
      final z = (z0 + z1) / 2;
      yield* pane(a, b, .025, z - .025, z1, _trim);
      yield* pane(a, b, -.025, z0, z + .025, _trim);
    case 'patio':
      yield* pane(a, m + .035, .025, z0, z1, _metal, .07);
      yield* pane(m - .035, b, -.025, z0, z1, _metal, .07);
    case 'double':
      yield* leaf(a, m, _doorColor, m - .08);
      yield* leaf(m, b, _doorColor, m + .08);
    case 'bifold':
      for (var i = 0; i < 4; i++) {
        yield* leaf(
          a + w * i / 4 + .003,
          a + w * (i + 1) / 4 - .003,
          _doorColor,
          null,
        );
      }
    case 'garage':
      for (var i = 0; i < 4; i++) {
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
      final handle = o.hingeAtEnd ? a + .08 : b - .08;
      yield* leaf(a, b, style == 'entry' ? _entryColor : _doorColor, handle);
    default:
      yield* pane(a, b, 0, z0, z1, _trim);
  }
}

/// Volumes d'un objet, d'après son modèle de catalogue.
Iterable<Face3> itemMesh(Item i) sync* {
  final t = itemType(i.type), f = ItemFrame(i);
  final base = i.color == null ? t.color : argb(i.color!);
  final z = i.elevation.toDouble(), h = i.height.toDouble();
  final host = t.mount == Mount.wall ? i.wallId : null;
  for (final p in t.parts) {
    final color = p.color ?? base;
    final cx = (p.x0 + p.x1) / 2, cy = (p.y0 + p.y1) / 2;
    final rx = (p.x1 - p.x0) / 2, ry = (p.y1 - p.y0) / 2;
    final big = math.max(rx * f.w, ry * f.d);
    final n = p.round ? (big < .06 ? 6 : (big < .2 ? 10 : 16)) : 4;
    // Sommets antihoraires de la section, en coordonnées réduites.
    final ring = [
      for (var k = 0; k < n; k++)
        if (p.round)
          (
            math.cos(2 * math.pi * k / n) * rx,
            math.sin(2 * math.pi * k / n) * ry,
          )
        else
          (k == 0 || k == 3 ? -rx : rx, k < 2 ? -ry : ry),
    ];
    V3 at((double, double) q, double scale, double fz) {
      final (x, y) = f.at(cx + q.$1 * scale, cy + q.$2 * scale);
      return V3(x, y, z + h * fz);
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
