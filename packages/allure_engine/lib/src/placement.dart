import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'items.dart';
import 'numeric.dart';
import 'plan.dart';
import 'stairs.dart';
import 'quantity.dart';
import 'text.dart';

/// Aides au dessin direct : aimantation, adossement et étirement. Tout est
/// exact; seules les distances de comparaison passent par des `double`.

/// Multiple de [step] le plus proche de [v].
Rational snapTo(Rational v, Rational step) => roundTo(v / step, 0) * step;

/// Valeur de [among] la plus proche de [v], à moins de [reach].
Rational? _near(Rational v, Iterable<Rational> among, Rational reach) {
  Rational? best;
  for (final x in among) {
    final d = (x - v).abs();
    if (d <= reach && (best == null || d < (best - v).abs())) best = x;
  }
  return best;
}

/// Déplacement d'une pièce aimanté sur les murs des autres : arrivée à moins
/// de [reach] d'un alignement, elle s'y pose et partage le mur.
Plan slideRoom(
  Plan plan,
  String roomId,
  Pt delta, {
  required Rational step,
  required Rational reach,
}) {
  final r = plan.rooms[roomId]!, ring = r.nodeIds.toSet();
  final others = {
    for (final o in plan.rooms.values)
      if (o.id != roomId) ...o.nodeIds,
  };
  Rational? near(Rational v, Rational Function(Pt) k) {
    Rational? best;
    for (final n in ring) {
      for (final m in others) {
        final e = k(plan.nodes[m]!) - k(plan.nodes[n]!) - v;
        if (e.abs() <= reach && (best == null || e.abs() < best.abs())) {
          best = e;
        }
      }
    }
    return best == null ? null : v + best;
  }

  final free = Pt(snapTo(delta.x, step), snapTo(delta.y, step));
  final x = near(delta.x, (p) => p.x), y = near(delta.y, (p) => p.y);
  EngineException? first;
  for (final d in {
    Pt(x ?? free.x, y ?? free.y),
    Pt(x ?? free.x, free.y),
    Pt(free.x, y ?? free.y),
    free,
  }) {
    try {
      return plan.moveRoom(roomId, d);
    } on EngineException catch (e) {
      first ??= e;
    }
  }
  throw first!;
}

// ----------------------------------------------------------------- Dessin

/// Rectangle en cours de dessin, aux axes des murs.
@immutable
class RectDraft {
  const RectDraft(this.a, this.b, this.thickness);
  final Pt a, b;
  final Rational thickness;

  Rational get x0 => minR(a.x, b.x);
  Rational get x1 => maxR(a.x, b.x);
  Rational get y0 => minR(a.y, b.y);
  Rational get y1 => maxR(a.y, b.y);

  /// Dimensions intérieures; négatives tant que le tracé est trop petit.
  Rational get width => x1 - x0 - thickness;
  Rational get depth => y1 - y0 - thickness;
  bool get usable => width >= rat('3/10') && depth >= rat('3/10');
  List<Pt> get axis => [Pt(x0, y0), Pt(x1, y0), Pt(x1, y1), Pt(x0, y1)];
}

/// Rectangle entre deux points touchés. Chaque côté s'aligne sur un mur
/// existant à moins de [reach]; sinon la cote **intérieure** est un multiple
/// de [step].
RectDraft draftRectangle(
  Plan plan,
  Pt from,
  Pt to, {
  required Rational thickness,
  required Rational step,
  required Rational reach,
}) {
  final xs = [for (final n in plan.nodes.values) n.x];
  final ys = [for (final n in plan.nodes.values) n.y];
  Rational second(Rational a, Rational b, List<Rational> lines) {
    final near = _near(b, lines.where((v) => v != a), reach);
    if (near != null) return near;
    final inside = snapTo((b - a).abs() - thickness, step);
    if (inside.signum <= 0) return b;
    final span = inside + thickness;
    return b >= a ? a + span : a - span;
  }

  final a = Pt(
    _near(from.x, xs, reach) ?? snapTo(from.x, step),
    _near(from.y, ys, reach) ?? snapTo(from.y, step),
  );
  return RectDraft(
    a,
    Pt(second(a.x, to.x, xs), second(a.y, to.y, ys)),
    thickness,
  );
}

/// Sommet d'un contour libre : aligné sur les nœuds et les points déjà posés,
/// sinon à un multiple de [step] du point précédent.
Pt snapVertex(
  Plan plan,
  Pt p,
  List<Pt> placed, {
  required Rational step,
  required Rational reach,
}) {
  final known = [...plan.nodes.values, ...placed];
  Rational one(Rational v, Rational Function(Pt) k) =>
      _near(v, known.map(k), reach) ??
      (placed.isEmpty
          ? snapTo(v, step)
          : k(placed.last) + snapTo(v - k(placed.last), step));
  return Pt(one(p.x, (n) => n.x), one(p.y, (n) => n.y));
}

/// Cloison suivant le trait [from]→[to], prolongée jusqu'aux murs de la pièce
/// et redressée si le trait est presque parallèle ou perpendiculaire à un mur.
(Pt, Pt)? draftPartition(
  Plan plan,
  String roomId,
  Pt from,
  Pt to, {
  required Rational thickness,
  required Rational step,
}) {
  final r = plan.rooms[roomId];
  final d = to - from;
  if (r == null || d.norm2 == Rational.zero) return null;
  final poly = plan.axisPolygon(r);
  final inside = plan.interior(r);
  var dir = d;
  Pt? ref;
  var bestCross = 0.22; // sinus d'environ 12,5°
  for (final f in inside.faces) {
    final u = (f.to - f.from).unit;
    for (final c in [u, u.left]) {
      final s = (d.cross(c).toDouble() / math.sqrt(d.norm2.toDouble())).abs();
      if (s < bestCross - 1e-9) {
        bestCross = s;
        dir = c;
        ref = f.from;
      }
    }
  }
  var m = (from + to) * rat('1/2');
  if (ref != null) {
    // Distance intérieure ronde entre la face de référence et la cloison.
    final n = dir.left, half = thickness / rat(2);
    final c = (m - ref).dot(n);
    final gap = snapTo(c.abs() - half, step);
    if (gap.signum > 0) {
      m = m + n * ((c.signum < 0 ? -(gap + half) : gap + half) - c);
    }
  }
  if (locate(m, poly) != Side.inside) return null;
  Pt? ahead, behind;
  Rational? ta, tb;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], e = poly[(i + 1) % poly.length] - a;
    if (e.cross(dir) == Rational.zero) continue;
    final q = lineIntersection(m, dir, a, e);
    if (!onSegment(q, a, a + e)) continue;
    final t = (q - m).dot(dir);
    if (t.signum > 0 && (ta == null || t < ta)) (ta, ahead) = (t, q);
    if (t.signum < 0 && (tb == null || t > tb)) (tb, behind) = (t, q);
  }
  return ahead == null || behind == null ? null : (behind, ahead);
}

// ------------------------------------------------------------------- Murs

/// Face visible d'un mur; l'espace libre est à gauche de [from]→[to].
@immutable
class WallFace {
  const WallFace(this.wallId, this.from, this.to, {this.roomId});
  final String wallId;
  final Pt from, to;

  /// `null` pour une face extérieure.
  final String? roomId;
  Rational get length => (to - from).norm;
}

List<WallFace> wallFaces(Plan plan, {bool outside = true}) => [
  for (final r in plan.rooms.values)
    for (final f in plan.interior(r).faces)
      WallFace(f.wallId, f.from, f.to, roomId: r.id),
  if (outside)
    for (final r in plan.rooms.values)
      for (var i = 0; i < r.nodeIds.length; i++)
        if (plan.wallsOf(r)[i] case final w when plan.roomsOf(w.id).length == 1)
          () {
            final p = plan.nodes[r.nodeIds[i]]!;
            final q = plan.nodes[r.nodeIds[(i + 1) % r.nodeIds.length]]!;
            final out = (q - p).unit.left * (-w.thickness / rat(2));
            return WallFace(w.id, q + out, p + out);
          }(),
];

/// Distance de [p] à la face, positive du côté libre.
double _faceDistance(WallFace f, Pt p) {
  final ax = f.from.x.toDouble(), ay = f.from.y.toDouble();
  final dx = f.to.x.toDouble() - ax, dy = f.to.y.toDouble() - ay;
  final px = p.x.toDouble() - ax, py = p.y.toDouble() - ay;
  final l = dx * dx + dy * dy;
  final t = ((px * dx + py * dy) / l).clamp(0.0, 1.0);
  final ex = px - dx * t, ey = py - dy * t;
  return math.sqrt(ex * ex + ey * ey);
}

/// Face la plus proche de [p], de préférence dans la pièce où se trouve [p].
(WallFace, double)? nearestFace(Plan plan, Pt p) {
  final room = plan.roomAt(p)?.id;
  (WallFace, double)? best;
  for (final f in wallFaces(plan)) {
    var d = _faceDistance(f, p);
    if (f.roomId != room) d += 0.15;
    if (best == null || d < best.$2) best = (f, d);
  }
  return best;
}

/// Mur le plus proche de [p] et position le long de son axe.
({String wallId, Rational s, double distance})? nearestWall(Plan plan, Pt p) {
  ({String wallId, Rational s, double distance})? best;
  for (final w in plan.walls.values) {
    final a = plan.start(w), b = plan.end(w);
    final d = _faceDistance(WallFace(w.id, a, b), p);
    if (best == null || d < best.distance) {
      best = (wallId: w.id, s: (p - a).dot((b - a).unit), distance: d);
    }
  }
  return best;
}

// ----------------------------------------------------------------- Objets

/// Objet neuf aux dimensions de départ de son modèle.
Item newItem(ItemType t, [Plan? plan]) => Item(
  type: t.id,
  at: Pt.of(0, 0),
  angle: Rational.zero,
  width: t.width.si,
  depth: t.depth.si,
  // Un escalier monte par défaut jusqu'à l'étage suivant.
  height: plan != null && isStairs(t.id) ? plan.storeyHeight : t.height.si,
  elevation: t.bottom.si,
);

/// Repère d'un objet, pour l'affichage et les collisions.
class ItemFrame {
  ItemFrame(Item i)
    : x = i.at.x.toDouble(),
      y = i.at.y.toDouble(),
      c = math.cos(i.angle.toDouble() * math.pi / 180),
      s = math.sin(i.angle.toDouble() * math.pi / 180),
      w = i.width.toDouble(),
      d = i.depth.toDouble();
  final double x, y, c, s, w, d;

  /// Point du plan pour des coordonnées en fractions de la boîte.
  (double, double) at(double fx, double fy) {
    final lx = (fx - .5) * w, ly = (fy - .5) * d;
    return (x + lx * c - ly * s, y + lx * s + ly * c);
  }

  /// Coins de la boîte élargie de [m] mètres.
  List<(double, double)> around(double m) => [
    at(-m / w, -m / d),
    at(1 + m / w, -m / d),
    at(1 + m / w, 1 + m / d),
    at(-m / w, 1 + m / d),
  ];

  /// Coordonnées locales en mètres, centrées.
  (double, double) local(double px, double py) =>
      ((px - x) * c + (py - y) * s, -(px - x) * s + (py - y) * c);

  bool contains(double px, double py, [double margin = 0]) {
    final (lx, ly) = local(px, py);
    return lx.abs() <= w / 2 + margin && ly.abs() <= d / 2 + margin;
  }

  List<(double, double)> get corners => [
    at(0, 0),
    at(1, 0),
    at(1, 1),
    at(0, 1),
  ];
}

/// Vrai si les boîtes orientées de deux objets se pénètrent de plus de [slack].
bool itemsCollide(Item a, Item b, {double slack = 0.01}) {
  if ((a.elevation + a.height).toDouble() <= b.elevation.toDouble() + slack ||
      (b.elevation + b.height).toDouble() <= a.elevation.toDouble() + slack) {
    return false;
  }
  final f = ItemFrame(a), g = ItemFrame(b);
  final p = f.corners, q = g.corners;
  for (final (x, y) in [(f.c, f.s), (-f.s, f.c), (g.c, g.s), (-g.s, g.c)]) {
    (double, double) span(List<(double, double)> pts) {
      final v = [for (final (px, py) in pts) px * x + py * y];
      return (v.reduce(math.min), v.reduce(math.max));
    }

    final (a0, a1) = span(p);
    final (b0, b1) = span(q);
    if (a1 <= b0 + slack || b1 <= a0 + slack) return false;
  }
  return true;
}

/// Angle qui tourne la façade vers la normale gauche de [f].
Rational _facing(WallFace f) {
  final n = (f.to - f.from).unit.left;
  return fromDouble(
    math.atan2(n.x.toDouble(), -n.y.toDouble()) * 180 / math.pi,
    decimals: 3,
  );
}

Pt _tidy(Pt p) => Pt(roundTo(p.x, 6), roundTo(p.y, 6));

/// Pose [item] contre [face], son centre à [s] du début de la face.
Item against(Plan plan, Item item, WallFace face, Rational s) {
  final u = (face.to - face.from).unit;
  return item.copyWith(
    at: _tidy(face.from + u * s + u.left * (item.depth / rat(2))),
    angle: _facing(face),
    wallId: () => face.wallId,
  );
}

/// Pose [item] près de [target] selon son type : au mur, au plafond, sur un
/// meuble ou au sol, avec aimantation aux coins et aux objets voisins.
Item placeItem(
  Plan plan,
  Item item,
  Pt target, {
  required Rational step,
  Rational? reach,
}) {
  final t = itemType(item.type);
  final near = reach ?? rat('3/10');
  final free = Pt(snapTo(target.x, step), snapTo(target.y, step));
  if (t.mount == Mount.wall || t.mount == Mount.floor) {
    final hit = nearestFace(plan, target);
    if (t.mount == Mount.wall && hit == null) {
      throw planError(
        'needs_wall',
        'Cet objet se fixe à un mur : dessinez d’abord une pièce.',
        'This object mounts on a wall: draw a room first.',
      );
    }
    if (hit != null &&
        (t.mount == Mount.wall ||
            hit.$2 < (item.depth / rat(2) + near).toDouble())) {
      final f = hit.$1, half = item.width / rat(2), len = f.length;
      final u = (f.to - f.from).unit;
      final raw = (target - f.from).dot(u);
      if (len <= item.width) return against(plan, item, f, len / rat(2));
      var s = snapTo(raw - half, step) + half;
      // Alignement sur les coins, puis bord à bord avec les voisins.
      final edges = <Rational>[Rational.zero, len];
      final angle = _facing(f);
      for (final o in plan.items.values) {
        if (o.id == item.id || o.wallId != f.wallId || o.angle != angle) {
          continue;
        }
        final c = (o.at - f.from).dot(u), h = o.width / rat(2);
        edges.addAll([c - h, c + h]);
      }
      final grip = minR(near, rat('1/10'));
      final left = _near(raw - half, edges, grip);
      final right = _near(raw + half, edges, grip);
      if (left != null) {
        s = left + half;
      } else if (right != null) {
        s = right - half;
      }
      return against(plan, item, f, maxR(half, minR(len - half, s)));
    }
    return item.copyWith(at: free, wallId: () => null);
  }
  if (t.mount == Mount.ceiling) {
    final room = plan.roomAt(target);
    final top = room?.ceilingHeight ?? rat('2438/1000');
    var at = free;
    if (room != null) {
      // Centrage discret dans la pièce.
      final pts = plan.interior(room).points;
      final cx =
          (pts.map((p) => p.x).reduce(minR) +
              pts.map((p) => p.x).reduce(maxR)) /
          rat(2);
      final cy =
          (pts.map((p) => p.y).reduce(minR) +
              pts.map((p) => p.y).reduce(maxR)) /
          rat(2);
      at = Pt(
        _near(target.x, [cx], rat('1/10')) ?? free.x,
        _near(target.y, [cy], rat('1/10')) ?? free.y,
      );
    }
    return item.copyWith(
      at: at,
      elevation: maxR(Rational.zero, top - item.height),
      wallId: () => null,
    );
  }
  if (t.mount == Mount.surface) {
    Item? host;
    for (final o in plan.items.values) {
      final m = itemType(o.type).mount;
      if (o.id == item.id || (m != Mount.floor && m != Mount.free)) continue;
      if (o.height > rat('13/10') || o.height < rat('3/10')) continue;
      if (!ItemFrame(o).contains(target.x.toDouble(), target.y.toDouble())) {
        continue;
      }
      if (host == null || o.height > host.height) host = o;
    }
    return item.copyWith(
      at: free,
      angle: host?.angle ?? item.angle,
      elevation: host == null ? Rational.zero : host.elevation + host.height,
      wallId: () => null,
    );
  }
  return item.copyWith(at: free, wallId: () => null);
}

Item rotateItem(Item i, Rational degrees) {
  var a = i.angle + degrees;
  final turn = rat(360);
  while (a < Rational.zero) {
    a += turn;
  }
  while (a >= turn) {
    a -= turn;
  }
  return i.copyWith(angle: a, wallId: () => null);
}

enum ItemEdge { left, right, front, back }

final Rational _minItem = rat('1/50');

/// Étire un objet par un bord : le bord opposé reste en place.
Item stretchItem(Item i, ItemEdge edge, Rational size) {
  final v = maxR(_minItem, size);
  final a = i.angle.toDouble() * math.pi / 180;
  final ux = Pt(fromDouble(math.cos(a)), fromDouble(math.sin(a)));
  final wide = edge == ItemEdge.left || edge == ItemEdge.right;
  final delta = (v - (wide ? i.width : i.depth)) / rat(2);
  final dir = switch (edge) {
    ItemEdge.right => ux,
    ItemEdge.left => -ux,
    ItemEdge.back => ux.left,
    ItemEdge.front => -ux.left,
  };
  return i.copyWith(
    at: _tidy(i.at + dir * delta),
    width: wide ? v : null,
    depth: wide ? null : v,
  );
}

// ------------------------------------------------------------- Ouvertures

final Rational _minOpening = rat('3/10');

/// Portions libres de l'axe d'un mur, entre les coins et les autres
/// ouvertures.
List<(Rational, Rational)> freeSpans(
  Plan plan,
  String wallId, {
  String? except,
}) {
  final w = plan.walls[wallId]!;
  var lo = Rational.zero, hi = plan.wallLength(w);
  for (final r in plan.roomsOf(wallId)) {
    for (final f in plan.interior(r).faces) {
      if (f.wallId != wallId) continue;
      lo = maxR(lo, f.s0);
      hi = minR(hi, f.s1);
    }
  }
  final out = <(Rational, Rational)>[];
  for (final o in plan.openingsOf(wallId)) {
    if (o.id == except) continue;
    if (o.offset > lo) out.add((lo, o.offset));
    lo = maxR(lo, o.end);
  }
  if (hi > lo) out.add((lo, hi));
  return out;
}

/// Plafond le plus bas de part et d'autre du mur.
Rational openingCeiling(Plan plan, String wallId) => plan
    .roomsOf(wallId)
    .fold(plan.walls[wallId]!.height, (h, r) => minR(h, r.ceilingHeight));

/// Position valide la plus proche pour une ouverture centrée vers [centre];
/// `null` si aucun espace n'est assez large.
Rational? fitOpening(
  Plan plan,
  String wallId,
  Rational width,
  Rational centre, {
  required Rational step,
  String? except,
}) {
  Rational? best;
  for (final (lo, hi) in freeSpans(plan, wallId, except: except)) {
    if (hi - lo < width) continue;
    final want = centre - width / rat(2);
    final middle = (lo + hi - width) / rat(2);
    final at = (want - middle).abs() < rat('6/100')
        ? middle
        : maxR(lo, minR(hi - width, lo + snapTo(want - lo, step)));
    if (best == null || (at - want).abs() < (best - want).abs()) best = at;
  }
  return best;
}

EngineException get _noRoom => planError(
  'no_space',
  'Pas assez de place sur ce mur.',
  'Not enough space on this wall.',
);

/// Ajoute une ouverture du modèle [style], centrée vers [centre].
Plan addOpeningAt(
  Plan plan,
  OpeningStyle style,
  String wallId,
  Rational centre, {
  required Rational step,
}) {
  final (w, h, s) = style.inches;
  Rational inch(num v) => Quantity.of('$v', Unit.inch).si;
  final top = openingCeiling(plan, wallId);
  final sill = minR(inch(s), top / rat(2));
  final widest = freeSpans(
    plan,
    wallId,
  ).map((e) => e.$2 - e.$1).fold(Rational.zero, maxR);
  final width = minR(inch(w), widest);
  if (width < _minOpening) throw _noRoom;
  final at = fitOpening(plan, wallId, width, centre, step: step);
  Quantity q(Rational r) => Quantity(r, Dimension.linear);
  return plan.addOpening(
    wallId: wallId,
    kind: style.kind,
    offset: q(at!),
    width: q(width),
    height: q(minR(inch(h), top - sill)),
    sill: q(sill),
    style: style.id,
  );
}

/// Déplace une ouverture vers [centre], éventuellement sur un autre mur.
Plan slideOpening(
  Plan plan,
  String id,
  String wallId,
  Rational centre, {
  required Rational step,
}) {
  final o = plan.openings[id]!;
  final at = fitOpening(plan, wallId, o.width, centre, step: step, except: id);
  if (at == null) throw _noRoom;
  final top = openingCeiling(plan, wallId);
  final height = minR(o.height, top);
  return plan.updateOpening(
    o.copyWith(
      wallId: wallId,
      offset: at,
      height: height,
      sill: minR(o.sill, top - height),
    ),
  );
}

/// Étire une ouverture; chaque bord s'arrête aux coins, aux ouvertures
/// voisines, au plancher et au plafond.
Plan stretchOpening(
  Plan plan,
  String id, {
  Rational? start,
  Rational? end,
  Rational? bottom,
  Rational? top,
}) {
  final o = plan.openings[id]!;
  final (lo, hi) = freeSpans(
    plan,
    o.wallId,
    except: id,
  ).firstWhere((s) => s.$1 <= o.offset && s.$2 >= o.end);
  final a = start == null
      ? o.offset
      : maxR(lo, minR(start, (end ?? o.end) - _minOpening));
  final b = end == null ? o.end : minR(hi, maxR(end, a + _minOpening));
  final z0 = bottom == null
      ? o.sill
      : maxR(Rational.zero, minR(bottom, (top ?? o.top) - _minOpening));
  final z1 = top == null
      ? o.top
      : minR(openingCeiling(plan, o.wallId), maxR(top, z0 + _minOpening));
  return plan.updateOpening(
    o.copyWith(offset: a, width: b - a, sill: z0, height: z1 - z0),
  );
}
