import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';

/// Ce qu'un trait dessiné à la main représente.
enum InkKind {
  /// Murs à la suite, pas encore fermés.
  open,

  /// Contour fermé, ou refermé par des murs existants.
  room,

  /// Mur qui divise une pièce.
  partition,
}

/// Lecture d'un trait à main levée : murs droits, alignés et à l'échelle.
@immutable
class InkDraft {
  const InkDraft(this.kind, this.points, {this.roomId});
  final InkKind kind;

  /// Axes des murs; pour une pièce, le contour sans répéter le premier point.
  final List<Pt> points;

  /// Pièce divisée.
  final String? roomId;
}

typedef _P = (double, double);

/// Côté droit reconnu dans un trait. [axis] : 0 le long du repère, 1 en
/// travers, 2 en biais.
class _Side {
  _Side(this.axis, this.ink);
  int axis;
  List<_P> ink;

  _P get from => ink.first;
  _P get to => ink.last;
  double get length => _gap(from, to);

  /// Position du côté, sans les bouts que les coins arrondissent.
  double get place {
    final cut = ink.length ~/ 6;
    final mid = ink.sublist(cut, ink.length - cut);
    double v(_P p) => axis == 0 ? p.$2 : p.$1;
    return mid.fold(0.0, (s, p) => s + v(p)) / mid.length;
  }
}

double _gap(_P a, _P b) {
  final x = b.$1 - a.$1, y = b.$2 - a.$2;
  return math.sqrt(x * x + y * y);
}

/// Distance de [p] au segment [a, b].
double _off(_P p, _P a, _P b) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2, l = dx * dx + dy * dy;
  final t = l == 0
      ? 0.0
      : (((p.$1 - a.$1) * dx + (p.$2 - a.$2) * dy) / l).clamp(0.0, 1.0);
  return _gap(p, (a.$1 + dx * t, a.$2 + dy * t));
}

/// Points régulièrement espacés le long du trait.
List<_P> _even(List<_P> p, int count) {
  var length = 0.0;
  for (var i = 0; i + 1 < p.length; i++) {
    length += _gap(p[i], p[i + 1]);
  }
  final step = length / count, out = [p.first];
  if (step <= 0) return out;
  var left = step;
  for (var i = 0; i + 1 < p.length; i++) {
    final l = _gap(p[i], p[i + 1]);
    var at = 0.0;
    while (l - at >= left) {
      at += left;
      left = step;
      final t = at / l;
      out.add((
        p[i].$1 + (p[i + 1].$1 - p[i].$1) * t,
        p[i].$2 + (p[i + 1].$2 - p[i].$2) * t,
      ));
    }
    left -= l - at;
  }
  if (_gap(out.last, p.last) > step * .5) out.add(p.last);
  return out;
}

/// Coins du trait entre [a] et [b] (Douglas-Peucker).
void _corners(List<_P> p, int a, int b, double slack, List<int> out) {
  var far = -1, most = slack;
  for (var i = a + 1; i < b; i++) {
    final d = _off(p[i], p[a], p[b]);
    if (d > most) (far, most) = (i, d);
  }
  if (far < 0) return;
  _corners(p, a, far, slack, out);
  out.add(far);
  _corners(p, far, b, slack, out);
}

/// Coupe les bouts qui dépassent quand le trait se croise en se fermant.
List<_P> _untangle(List<_P> p) {
  final n = p.length, k = n ~/ 4;
  for (var i = 0; i < k; i++) {
    for (var j = n - 2; j > n - 2 - k && j > i + 1; j--) {
      final (ax, ay) = p[i];
      final (bx, by) = p[i + 1];
      final (cx, cy) = p[j];
      final (dx, dy) = p[j + 1];
      final ux = bx - ax, uy = by - ay, vx = dx - cx, vy = dy - cy;
      final den = ux * vy - uy * vx;
      if (den.abs() < 1e-12) continue;
      final t = ((cx - ax) * vy - (cy - ay) * vx) / den;
      final s = ((cx - ax) * uy - (cy - ay) * ux) / den;
      if (t < 0 || t > 1 || s < 0 || s > 1) continue;
      final x = (ax + ux * t, ay + uy * t);
      return [x, ...p.sublist(i + 1, j + 1), x];
    }
  }
  return p;
}

/// Reconnaît des murs droits dans un trait à main levée.
///
/// Les côtés presque parallèles ou perpendiculaires aux murs voisins sont
/// redressés, les autres restent en biais. Chaque côté s'aligne sur un mur
/// existant à moins de [reach]; sinon les cotes sont des multiples de [step].
/// Le résultat ne dépend que des arguments. [wallId] : mur extérieur auquel la
/// pièce doit s'appuyer. [chained] : murs dessinés un à un, qu'on ne referme pas
/// avant le dernier. `null` : trait trop court pour être un mur.
InkDraft? readInk(
  Plan plan,
  List<Pt> stroke, {
  required Rational thickness,
  required Rational step,
  required Rational reach,
  String? wallId,
  bool chained = false,
}) {
  if (stroke.length < 2) return null;
  final near = reach.toDouble();
  final raw = [for (final p in stroke) (p.x.toDouble(), p.y.toDouble())];
  // Repère : le mur choisi, sinon le mur voisin, sinon la feuille.
  var origin = Pt.of(0, 0), u = Pt.of(1, 0);
  final guide = wallId ?? _guide(plan, stroke, near);
  if (plan.walls[guide] case final w?) {
    origin = plan.start(w);
    u = (plan.end(w) - origin).unit;
  }
  final v = u.left;
  final ox = origin.x.toDouble(), oy = origin.y.toDouble();
  final ux = u.x.toDouble(), uy = u.y.toDouble();
  final local = [
    for (final (x, y) in raw)
      ((x - ox) * ux + (y - oy) * uy, (y - oy) * ux - (x - ox) * uy),
  ];
  var ink = _even(local, 160);
  if (ink.length < 3) return null;
  final xs = ink.map((p) => p.$1), ys = ink.map((p) => p.$2);
  final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
  final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
  final size = _gap((x0, y0), (x1, y1));
  if (size < math.max(.3, near * 1.5)) return null;
  var length = 0.0;
  for (var i = 0; i + 1 < ink.length; i++) {
    length += _gap(ink[i], ink[i + 1]);
  }

  // Coordonnées exactes dans le repère, et retour dans le plan.
  final known = [
    for (final n in plan.nodes.values)
      Pt((n - origin).dot(u), (n - origin).dot(v)),
  ];
  Pt out(Pt p) {
    final q = origin + u * p.x + v * p.y;
    for (final n in plan.nodes.values) {
      if ((n - q).norm2.toDouble() < 1e-8) return n;
    }
    return q;
  }

  Rational snap(double at, Rational Function(Pt) k, Rational? base) {
    final r = fromDouble(at, decimals: 5);
    Rational? best;
    for (final n in known.map(k)) {
      final d = (n - r).abs();
      if (d <= reach && (best == null || d < (best - r).abs())) best = n;
    }
    if (best != null) return best;
    if (base == null) return snapTo(r, step);
    // La cote intérieure est un nombre rond, comme pour une pièce tracée.
    final span = snapTo((r - base).abs() - thickness, step) + thickness;
    if (span <= thickness) return base + snapTo(r - base, step);
    return r >= base ? base + span : base - span;
  }

  List<Pt> box(double x0, double y0, double x1, double y1) {
    final a = snap(x0, (p) => p.x, null), b = snap(y0, (p) => p.y, null);
    final c = snap(x1, (p) => p.x, a), d = snap(y1, (p) => p.y, b);
    return [Pt(a, b), Pt(c, b), Pt(c, d), Pt(a, d)];
  }

  // Pièce où se trouve la plus grande part du trait.
  final inside = <String, int>{};
  for (var i = 0; i < raw.length; i += math.max(1, raw.length ~/ 40)) {
    final r = plan.roomAt(stroke[i]);
    if (r != null) inside[r.id] = (inside[r.id] ?? 0) + 1;
  }
  final tried = (raw.length / math.max(1, raw.length ~/ 40)).ceil();
  final own = wallId != null
      ? null
      : inside.entries.where((e) => e.value * 2 > tried).firstOrNull?.key;

  final gap = _gap(ink.first, ink.last);
  final clean = _untangle(ink);
  final closed =
      clean.length < ink.length && _gap(clean.first, clean.last) < 1e-9 ||
      (size > near * 3 && gap <= math.max(near * 2, length * .13));
  if (closed) ink = clean;

  final (sides, round) = _sides(ink, near, size, closed);

  /// Sommets des côtés [s] prolongés jusqu'à leur croisement.
  List<Pt> meet(List<_Side> s, {required bool loop}) {
    Rational? bx, by;
    final place = <_Side, Rational>{};
    for (final e in s) {
      if (e.axis == 0) {
        place[e] = snap(e.place, (p) => p.y, by);
        by ??= place[e];
      } else if (e.axis == 1) {
        place[e] = snap(e.place, (p) => p.x, bx);
        bx ??= place[e];
      }
    }
    Pt corner(_Side a, _Side b) {
      final flat = a.axis == 0 ? a : (b.axis == 0 ? b : null);
      final tall = a.axis == 1 ? a : (b.axis == 1 ? b : null);
      final (x, y) = ((a.to.$1 + b.from.$1) / 2, (a.to.$2 + b.from.$2) / 2);
      return Pt(
        tall == null ? snap(x, (p) => p.x, bx) : place[tall]!,
        flat == null ? snap(y, (p) => p.y, by) : place[flat]!,
      );
    }

    Pt end(_Side a, _P p) => Pt(
      a.axis == 1 ? place[a]! : snap(p.$1, (p) => p.x, bx),
      a.axis == 0 ? place[a]! : snap(p.$2, (p) => p.y, by),
    );

    final n = s.length;
    return [
      if (!loop) end(s.first, s.first.from),
      for (var i = 0; i < (loop ? n : n - 1); i++) corner(s[i], s[(i + 1) % n]),
      if (!loop) end(s.last, s.last.to),
    ];
  }

  List<Pt> loop() {
    final straight = sides.length > 2 && !round;
    final p = straight ? meet(sides, loop: true) : box(x0, y0, x1, y1);
    return [for (final q in p) out(q)];
  }

  if (wallId != null) {
    return _onWall(
          plan,
          wallId,
          closed ? null : [for (final p in meet(sides, loop: false)) out(p)],
          near,
        ) ??
        InkDraft(
          InkKind.room,
          draftOnWall(
            plan,
            wallId,
            out(Pt(fromDouble(x0), fromDouble(y0))),
            out(Pt(fromDouble(x1), fromDouble(y1))),
            thickness: thickness,
            step: step,
            reach: reach,
          ),
        );
  }

  if (closed) {
    final p = loop();
    return (own == null ? null : _nook(plan, own, p)) ??
        InkDraft(InkKind.room, p);
  }

  final ends = meet(sides, loop: false);
  if (ends.length > 3) {
    // Le dernier bout s'aligne sur le premier : on peut fermer d'équerre.
    Rational level(Rational a, Rational b) => (a - b).abs() <= reach ? a : b;
    ends.last = Pt(
      level(ends.first.x, ends.last.x),
      level(ends.first.y, ends.last.y),
    );
  }
  final path = [for (final p in ends) out(p)];
  if (own != null) {
    if (path.length == 2) {
      final cut = draftPartition(
        plan,
        own,
        path.first,
        path.last,
        thickness: thickness,
        step: step,
      );
      return cut == null
          ? null
          : InkDraft(InkKind.partition, [cut.$1, cut.$2], roomId: own);
    }
    // Les bouts vont jusqu'aux murs de la pièce.
    final poly = plan.axisPolygon(plan.rooms[own]!);
    final a = _ray(path[1], path.first, poly);
    final b = _ray(path[path.length - 2], path.last, poly);
    if (a == null || b == null) return InkDraft(InkKind.open, path);
    return InkDraft(InkKind.partition, [
      a,
      ...path.sublist(1, path.length - 1),
      b,
    ], roomId: own);
  }
  final hung = _between(plan, path, near);
  if (hung != null) return hung;
  // Presque refermé, loin de tout mur : c'est une pièce.
  if (!chained && sides.length > 2 && gap < length * .3) {
    if (sides.first.axis == sides.last.axis) {
      final a = sides.last.to, b = sides.first.from;
      sides.add(
        _Side((b.$1 - a.$1).abs() > (b.$2 - a.$2).abs() ? 0 : 1, [a, b]),
      );
    }
    return InkDraft(InkKind.room, loop());
  }
  return InkDraft(InkKind.open, path);
}

/// Ajoute au plan ce que le trait représente.
Plan applyInk(
  Plan plan,
  InkDraft ink, {
  required String name,
  required Quantity height,
  required Quantity thickness,
}) => switch (ink.kind) {
  InkKind.partition => plan.splitRoom(
    ink.roomId!,
    ink.points.first,
    ink.points.last,
    via: ink.points.sublist(1, ink.points.length - 1),
    newName: name,
    thickness: thickness,
  ),
  InkKind.room => plan.addPolygon(
    name: name,
    axis: ink.points,
    height: height,
    thickness: thickness,
  ),
  InkKind.open => throw planError(
    'open_outline',
    'Continuez le trait jusqu’à fermer la pièce ou rejoindre un mur.',
    'Keep drawing until the room closes or reaches a wall.',
  ),
};

/// Pièce tracée contre le mur extérieur [wallId] : elle s'étend de [from] à
/// [to] le long du mur, et jusqu'au plus éloigné des deux. Un trait qui
/// s'éloigne tout droit prend le mur entier.
List<Pt> draftOnWall(
  Plan plan,
  String wallId,
  Pt from,
  Pt to, {
  required Rational thickness,
  required Rational step,
  required Rational reach,
}) {
  final w = plan.walls[wallId]!, r = plan.roomsOf(wallId).first;
  final i = plan.wallsOf(r).indexWhere((x) => x.id == wallId);
  final p = plan.nodes[r.nodeIds[i]]!;
  final q = plan.nodes[r.nodeIds[(i + 1) % r.nodeIds.length]]!;
  final u = (q - p).unit, away = -u.left, length = (q - p).dot(u);
  final a = (from - p).dot(u), b = (to - p).dot(u);
  var lo = maxR(Rational.zero, minR(a, b)), hi = minR(length, maxR(a, b));
  if (hi - lo < rat('3/5')) (lo, hi) = (Rational.zero, length);
  final side = minR(reach, length / rat(5));
  if (lo <= side) lo = Rational.zero;
  if (length - hi <= side) hi = length;
  if (lo != Rational.zero) lo = snapTo(lo, step);
  if (hi != length) {
    hi = lo + snapTo(hi - lo - thickness, step) + thickness;
    if (hi > length) hi = length;
  }
  final far = maxR((from - p).dot(away), (to - p).dot(away));
  final skin = (w.thickness + thickness) / rat(2);
  var deep = snapTo(far - skin, step) + skin;
  // S'aligne sur un mur déjà là, au fond.
  for (final n in plan.nodes.values) {
    final d = (n - p).dot(away);
    if (d > skin + rat('3/10') && (d - far).abs() <= reach) {
      deep = d;
      break;
    }
  }
  final start = lo == Rational.zero ? p : p + u * lo;
  final end = hi == length ? q : p + u * hi;
  return [end, start, start + away * deep, end + away * deep];
}

/// Mur le plus proche du trait, assez près pour lui donner sa direction.
String? _guide(Plan plan, List<Pt> stroke, double near) {
  String? id;
  var best = near * 3;
  for (final p in [stroke.first, stroke.last, stroke[stroke.length ~/ 2]]) {
    final w = nearestWall(plan, p);
    if (w == null) continue;
    final d = plan.roomAt(p) != null ? 0.0 : w.distance;
    if (d < best || id == null && d <= best) (id, best) = (w.wallId, d);
  }
  return id;
}

/// Côtés droits du trait, et s'il est plutôt rond.
(List<_Side>, bool) _sides(
  List<_P> ink,
  double near,
  double size,
  bool closed,
) {
  var p = ink;
  if (closed) {
    // Le trait commence n'importe où; on le reprend à un coin.
    if (_gap(p.first, p.last) < size * .02) p = p.sublist(0, p.length - 1);
    final cx = p.fold(0.0, (s, q) => s + q.$1) / p.length;
    final cy = p.fold(0.0, (s, q) => s + q.$2) / p.length;
    var k = 0;
    for (var i = 1; i < p.length; i++) {
      if (_gap(p[i], (cx, cy)) > _gap(p[k], (cx, cy))) k = i;
    }
    p = [...p.sublist(k), ...p.sublist(0, k), p[k]];
  }
  final slack = math.max(near * .7, size * .06);
  final at = <int>[0];
  if (closed) {
    var k = 0;
    for (var i = 1; i < p.length; i++) {
      if (_gap(p[i], p.first) > _gap(p[k], p.first)) k = i;
    }
    _corners(p, 0, k, slack, at);
    at.add(k);
    _corners(p, k, p.length - 1, slack, at);
  } else {
    _corners(p, 0, p.length - 1, slack, at);
  }
  at.add(p.length - 1);
  var stray = 0.0;
  for (var i = 0; i + 1 < at.length; i++) {
    for (var j = at[i]; j < at[i + 1]; j++) {
      final d = _off(p[j], p[at[i]], p[at[i + 1]]);
      stray += d * d;
    }
  }
  final bent = math.sqrt(stray / p.length) > slack * .25;

  final lean = math.sin(24 * math.pi / 180);
  final sides = <_Side>[
    for (var i = 0; i + 1 < at.length; i++)
      if (at[i + 1] > at[i])
        () {
          final a = p[at[i]], b = p[at[i + 1]], l = _gap(a, b);
          final axis = (b.$2 - a.$2).abs() < l * lean
              ? 0
              : (b.$1 - a.$1).abs() < l * lean
              ? 1
              : 2;
          return _Side(axis, p.sublist(at[i], at[i + 1] + 1));
        }(),
  ];
  bool same(_Side a, _Side b) {
    if (a.axis != b.axis) return false;
    if (a.axis < 2) return true;
    final x = (b.to.$1 - b.from.$1) * (a.to.$1 - a.from.$1);
    final y = (b.to.$2 - b.from.$2) * (a.to.$2 - a.from.$2);
    return x + y > a.length * b.length * math.cos(18 * math.pi / 180);
  }

  // Un crochet ou un tremblement n'est pas un mur.
  final least = math.max(math.max(near, .25), size * .07);
  void merge() {
    for (var i = 0; sides.length > 1 && i < sides.length;) {
      final j = (i + 1) % sides.length;
      if ((j == 0 && !closed) || !same(sides[i], sides[j])) {
        i++;
        continue;
      }
      sides[i] = _Side(sides[i].axis, [...sides[i].ink, ...sides[j].ink]);
      sides.removeAt(j);
      if (j == 0) break;
    }
  }

  merge();
  while (sides.length > 1) {
    final small = sides.reduce((a, b) => a.length <= b.length ? a : b);
    if (small.length >= least) break;
    sides.remove(small);
    merge();
  }
  // Un pan coupé entre deux murs d'équerre est souvent un coin arrondi.
  for (var i = sides.length - 1; i >= 0 && sides.length > 3; i--) {
    if (sides[i].axis != 2 || sides[i].length > size * .16) continue;
    if (!closed && (i == 0 || i == sides.length - 1)) continue;
    final a = sides[(i + sides.length - 1) % sides.length].axis;
    final b = sides[(i + 1) % sides.length].axis;
    if (a < 2 && b < 2 && a != b) sides.removeAt(i);
  }
  merge();
  return (sides, bent && sides.any((s) => s.axis == 2));
}

/// Premier point du contour [poly] touché en allant de [from] vers [to].
Pt? _ray(Pt from, Pt to, List<Pt> poly) {
  final d = to - from;
  if (d.norm2 == Rational.zero) return null;
  Pt? best;
  Rational? least;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    if (d.cross(b - a) == Rational.zero) continue;
    final x = lineIntersection(from, d, a, b - a);
    if (!onSegment(x, a, b)) continue;
    final t = (x - from).dot(d);
    if (t.signum <= 0 || (least != null && t >= least)) continue;
    (best, least) = (x, t);
  }
  return best;
}

/// Contour fermé dessiné contre les murs d'une pièce : seuls les côtés libres
/// deviennent des murs, comme un placard dans un coin.
InkDraft? _nook(Plan plan, String roomId, List<Pt> p) {
  final poly = plan.axisPolygon(plan.rooms[roomId]!), n = p.length;
  final free = [
    for (var i = 0; i < n; i++)
      locate((p[i] + p[(i + 1) % n]) * rat('1/2'), poly) == Side.inside,
  ];
  final starts = [
    for (var i = 0; i < n; i++)
      if (free[i] && !free[(i + n - 1) % n]) i,
  ];
  if (starts.length != 1) return null;
  final path = [p[starts.single]];
  for (var i = starts.single; free[i % n]; i++) {
    path.add(p[(i + 1) % n]);
  }
  return InkDraft(InkKind.partition, path, roomId: roomId);
}

/// Côté extérieur d'une pièce, parcouru pièce à gauche.
typedef _Edge = ({String wall, String a, String b});

List<_Edge> _outer(Plan plan) => [
  for (final r in plan.rooms.values)
    for (final (i, w) in plan.wallsOf(r).indexed)
      if (plan.roomsOf(w.id).length == 1)
        (wall: w.id, a: r.nodeIds[i], b: r.nodeIds[(i + 1) % r.nodeIds.length]),
];

/// Mur extérieur touché en suivant [from]→[to], sans trop dépasser [to].
(_Edge, Pt)? _hit(Plan plan, Pt from, Pt to, double near, {String? only}) {
  final d = to - from;
  if (d.norm2 == Rational.zero) return null;
  (_Edge, Pt)? best;
  Rational? least;
  for (final e in _outer(plan)) {
    if (only != null && e.wall != only) continue;
    final a = plan.nodes[e.a]!, b = plan.nodes[e.b]!;
    if (d.cross(b - a) == Rational.zero) continue;
    final x = lineIntersection(from, d, a, b - a);
    if (!onSegment(x, a, b)) continue;
    final t = (x - from).dot(d);
    if (t.signum < 0 || (least != null && t >= least)) continue;
    if (only == null &&
        math.sqrt((x - to).norm2.toDouble()) > math.max(near * 2.5, .5)) {
      continue;
    }
    (best, least) = ((e, x), t);
  }
  return best;
}

/// Trait dont les deux bouts rejoignent des murs extérieurs : ils ferment la
/// pièce.
InkDraft? _between(Plan plan, List<Pt> path, double near) {
  final mid = (path.first + path.last) * rat('1/2');
  final a = _hit(plan, path.length == 2 ? mid : path[1], path.first, near);
  final b = _hit(
    plan,
    path.length == 2 ? mid : path[path.length - 2],
    path.last,
    near,
  );
  if (a == null || b == null || a.$2 == b.$2) return null;
  final way = [a.$2, ...path.sublist(1, path.length - 1), b.$2];
  if (a.$1 == b.$1) {
    return way.length < 4 ? null : InkDraft(InkKind.room, way);
  }
  // Retour par les murs, dans un sens puis dans l'autre; celui qui ne fait
  // pas le tour de la maison.
  final next = {for (final e in _outer(plan)) e.a: e};
  List<Pt>? along(_Edge from, _Edge to) {
    final out = <Pt>[];
    var e = from;
    for (var i = 0; i <= next.length; i++) {
      out.add(plan.nodes[e.b]!);
      final n = next[e.b];
      if (n == null) return null;
      e = n;
      if (e == to) return out;
    }
    return null;
  }

  final loops = <List<Pt>>[
    if (along(b.$1, a.$1) case final r?) [...way, ...r],
    if (along(a.$1, b.$1) case final r?) [...way, ...r.reversed],
  ];
  List<Pt> tidy(List<Pt> p) => [
    for (var i = 0; i < p.length; i++)
      if (p[i] != p[(i + 1) % p.length]) p[i],
  ];
  final good = [
    for (final l in loops.map(tidy))
      if (isSimplePolygon(l) &&
          !plan.rooms.values.any(
            (r) => locate(interiorPoint(plan.axisPolygon(r)), l) == Side.inside,
          ))
        l,
  ]..sort((x, y) => signedArea(x).abs().compareTo(signedArea(y).abs()));
  return good.isEmpty ? null : InkDraft(InkKind.room, good.first);
}

/// Trait qui part du mur choisi et y revient.
InkDraft? _onWall(Plan plan, String wallId, List<Pt>? path, double near) {
  if (path == null || path.length < 4) return null;
  final a = _hit(plan, path[1], path.first, near, only: wallId);
  final b = _hit(plan, path[path.length - 2], path.last, near, only: wallId);
  if (a == null || b == null || a.$2 == b.$2) return null;
  return InkDraft(InkKind.room, [
    a.$2,
    ...path.sublist(1, path.length - 1),
    b.$2,
  ]);
}
