import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'plan.dart';
import 'shell.dart';
import 'text.dart';

/// Contours extérieurs finis du niveau : antihoraires, cours en sens horaire.
List<List<Pt>> outlines(Plan plan) {
  // Côtés extérieurs, pièce à gauche.
  final next = <String, List<(String, Wall)>>{};
  for (final r in plan.rooms.values) {
    final ws = plan.wallsOf(r);
    for (var i = 0; i < ws.length; i++) {
      if (plan.roomsOf(ws[i].id).length > 1) continue;
      (next[r.nodeIds[i]] ??= []).add((r.nodeIds[(i + 1) % ws.length], ws[i]));
    }
  }
  final out = <List<Pt>>[];
  while (next.isNotEmpty) {
    final first = next.keys.first;
    var at = first;
    final nodes = <Pt>[], walls = <Wall>[];
    Pt? from;
    do {
      final ways = next[at]!;
      // À un coin partagé par deux boucles, tourner le plus à droite.
      var pick = 0;
      if (ways.length > 1 && from != null) {
        var best = double.infinity;
        for (var k = 0; k < ways.length; k++) {
          final d = plan.nodes[ways[k].$1]! - plan.nodes[at]!;
          final a = math.atan2(
            from.cross(d).toDouble(),
            from.dot(d).toDouble(),
          );
          if (a < best) (best, pick) = (a, k);
        }
      }
      final (to, wall) = ways.removeAt(pick);
      if (ways.isEmpty) next.remove(at);
      nodes.add(plan.nodes[at]!);
      walls.add(wall);
      from = plan.nodes[to]! - plan.nodes[at]!;
      at = to;
    } while (at != first && next.containsKey(at));
    if (nodes.length < 3) continue;
    out.add(
      _simplify(_offset(nodes, [for (final w in walls) w.thickness / rat(2)])),
    );
  }
  return out;
}

/// Décale chaque côté vers sa droite.
List<Pt> _offset(List<Pt> p, List<Rational> by) {
  final n = p.length, out = <Pt>[];
  for (var i = 0; i < n; i++) {
    final h = (i + n - 1) % n;
    final e = p[i] - p[h], f = p[(i + 1) % n] - p[i];
    final a = e.unit.left * -by[h], b = f.unit.left * -by[i];
    if (e.cross(f) == Rational.zero) {
      out.add(p[i] + a);
      if (a != b) out.add(p[i] + b);
    } else {
      out.add(lineIntersection(p[h] + a, e, p[i] + b, f));
    }
  }
  return out;
}

List<Pt> _simplify(List<Pt> p) => [
  for (var i = 0; i < p.length; i++)
    if (orient(p[(i + p.length - 1) % p.length], p[i], p[(i + 1) % p.length]) !=
        Rational.zero)
      p[i],
];

Rational _areaOf(List<List<Pt>> loops) =>
    loops.fold(Rational.zero, (s, l) => s + signedArea(l));

/// Découpe un polygone simple en triangles antihoraires.
List<List<Pt>> triangulate(List<Pt> poly) {
  final p = signedArea(poly).signum < 0
      ? poly.reversed.toList()
      : poly.toList();
  final out = <List<Pt>>[];
  while (p.length > 3) {
    var cut = -1;
    for (var i = 0; i < p.length && cut < 0; i++) {
      final a = p[(i + p.length - 1) % p.length];
      final b = p[i], c = p[(i + 1) % p.length];
      if (orient(a, b, c).signum <= 0) continue;
      final free = !p.any(
        (q) =>
            q != a &&
            q != b &&
            q != c &&
            orient(a, b, q).signum >= 0 &&
            orient(b, c, q).signum >= 0 &&
            orient(c, a, q).signum >= 0,
      );
      if (free) cut = i;
    }
    if (cut < 0) {
      p.removeAt(0);
      continue;
    }
    out.add([
      p[(cut + p.length - 1) % p.length],
      p[cut],
      p[(cut + 1) % p.length],
    ]);
    p.removeAt(cut);
  }
  if (p.length == 3) out.add(p);
  return out;
}

/// Toit d'un niveau. Hauteurs relatives au dessus des murs.
@immutable
class RoofModel {
  const RoofModel._({
    required this.spec,
    required this.faces,
    required this.footprint,
    required this.projected,
    required this.eaves,
    required this.rakes,
    required this.gables,
    required this.height,
    this.notes = const [],
  });
  final RoofSpec spec;
  final List<Face3> faces;

  /// Surface couverte sans débords, puis projetée au sol avec débords.
  final Rational footprint, projected;

  /// Rives basses (gouttières), et rives en pente mesurées sur le versant.
  final Rational eaves, rakes;

  /// Murs au-dessus du dernier plafond : pignons et côtés d'un versant.
  final Rational gables;
  final double height;
  final List<Bi> notes;

  /// Surface réelle des versants. Toutes les pentes d'un même toit sont
  /// égales : la surface vaut la projection multipliée par le facteur.
  Rational get area => projected * spec.factor;
  Rational get soffit => projected - footprint;
  bool get isEmpty => faces.isEmpty;
}

/// Faîtes et arêtiers, puis noues, en mètres mesurés le long de l'arête.
///
/// Deux ailes se dessinent comme deux volumes qui se croisent : les arêtes sont
/// donc cherchées sur la surface visible d'en haut, sans les parties cachées.
({double ridge, double valley}) roofEdges(RoofModel roof) {
  // Versants regroupés par plan z = a·x + b·y + c.
  final planes = <String, _Slope>{};
  for (final f in roof.faces) {
    final n = f.normal;
    if (f.finish == null || n.z <= n.length * .1) continue;
    final p = f.points.first, a = -n.x / n.z, b = -n.y / n.z;
    final c = p.z - a * p.x - b * p.y;
    final key = [a, b, c].map((v) => (v * 500).round()).join(',');
    (planes[key] ??= _Slope(a, b, c)).faces.add(f.points);
  }
  final all = planes.values.toList();
  double? top(double x, double y) {
    double? z;
    for (final s in all) {
      if (!s.covers(x, y)) continue;
      final v = s.z(x, y);
      if (z == null || v > z) z = v;
    }
    return z;
  }

  var ridge = 0.0, valley = 0.0;
  for (var i = 0; i < all.length; i++) {
    for (var j = i + 1; j < all.length; j++) {
      final s = all[i], t = all[j];
      final da = s.a - t.a, db = s.b - t.b, dc = s.c - t.c;
      final norm = math.sqrt(da * da + db * db);
      if (norm < 1e-6) continue;
      // Droite où les deux plans ont la même hauteur, vue de dessus.
      final ox = -dc * da / (norm * norm), oy = -dc * db / (norm * norm);
      final ux = -db / norm, uy = da / norm;
      final climb = s.a * ux + s.b * uy;
      final scale = math.sqrt(1 + climb * climb);
      final cuts = {
        for (final q in all) ...q.cuts(ox, oy, ux, uy, s.z(ox, oy), climb),
      }.toList()..sort();
      for (var k = 0; k + 1 < cuts.length; k++) {
        final len = cuts[k + 1] - cuts[k], m = (cuts[k] + cuts[k + 1]) / 2;
        if (len < 1e-6) continue;
        final x = ox + ux * m, y = oy + uy * m, z = s.z(x, y);
        if (!s.covers(x, y) || !t.covers(x, y)) continue;
        if (top(x, y)! > z + 1e-6) continue;
        final d = math.min(.001, len / 4);
        final l = top(x - uy * d, y + ux * d), r = top(x + uy * d, y - ux * d);
        if (l == null || r == null) continue;
        final bend = l + r - 2 * z;
        if (bend < -1e-9) ridge += len * scale;
        if (bend > 1e-9) valley += len * scale;
      }
    }
  }
  return (ridge: ridge, valley: valley);
}

class _Slope {
  _Slope(this.a, this.b, this.c);
  final double a, b, c;
  final faces = <List<V3>>[];

  double z(double x, double y) => a * x + b * y + c;

  /// Vrai si le point est sous un des morceaux, bords compris. Les versants
  /// sont convexes et antihoraires vus de dessus.
  bool covers(double x, double y) => faces.any((f) {
    for (var i = 0; i < f.length; i++) {
      final p = f[i], q = f[(i + 1) % f.length];
      final ex = q.x - p.x, ey = q.y - p.y;
      final side = ex * (y - p.y) - ey * (x - p.x);
      if (side < -1e-6 * math.sqrt(ex * ex + ey * ey)) return false;
    }
    return true;
  });

  /// Abscisses où la droite traverse un bord de versant ou change de plan.
  Iterable<double> cuts(
    double ox,
    double oy,
    double ux,
    double uy,
    double height,
    double climb,
  ) sync* {
    for (final f in faces) {
      for (var i = 0; i < f.length; i++) {
        final p = f[i], q = f[(i + 1) % f.length];
        final ex = q.x - p.x, ey = q.y - p.y, k = ux * ey - uy * ex;
        if (k.abs() > 1e-9) yield ((p.x - ox) * ey - (p.y - oy) * ex) / k;
      }
    }
    final rise = a * ux + b * uy - climb;
    if (rise.abs() > 1e-9) yield (height - z(ox, oy)) / rise;
  }
}

/// Épaisseur dessinée du bord de toit.
const roofEdge = .16;
final Rational _sliver = rat('3/10');

const _notRect = Bi(
  'Un toit à deux versants demande des murs à angle droit. Choisissez un toit plat, à un versant ou à quatre versants.',
  'A gable roof needs right-angled walls. Choose a flat, shed or hip roof.',
);
const _notConvex = Bi(
  'Ce contour est trop irrégulier pour un toit à quatre versants. Choisissez un toit plat ou à un versant.',
  'This outline is too irregular for a hip roof. Choose a flat or shed roof.',
);
const _covered = Bi(
  'Le toit de la partie basse demande des murs à angle droit.',
  'The roof over the lower part needs right-angled walls.',
);

/// Construit le toit de [plan] selon son enveloppe, hors de la partie
/// recouverte par le niveau [above]. `null` si aucun toit n'est choisi ou s'il
/// ne reste rien à couvrir; [RoofModel.notes] explique un refus.
RoofModel? roofModel(Plan plan, {Plan? above}) {
  final spec = plan.shell.roof;
  if (spec == null || plan.rooms.isEmpty) return null;
  final loops = outlines(plan);
  final over = above == null ? const <List<Pt>>[] : outlines(above);
  final frame = _Frame.of(loops);
  final grid = frame == null ? null : _Grid.of(frame, loops, over);
  if (grid != null) {
    if (grid.rects.isEmpty) return null;
    return _rectilinear(plan, spec, grid);
  }
  if (over.isNotEmpty) return _refused(spec, _covered);
  if (spec.type == RoofType.gable) return _refused(spec, _notRect);
  if (loops.length != 1) return _refused(spec, _notConvex);
  return _polygon(plan, spec, loops.single);
}

RoofModel _refused(RoofSpec spec, Bi why) => RoofModel._(
  spec: spec,
  faces: const [],
  footprint: Rational.zero,
  projected: Rational.zero,
  eaves: Rational.zero,
  rakes: Rational.zero,
  gables: Rational.zero,
  height: 0,
  notes: [why],
);

/// Repère aligné sur les murs; exact lorsqu'ils suivent les axes.
class _Frame {
  _Frame(this.u, this.exact);
  final Pt u;
  final bool exact;

  static _Frame? of(List<List<Pt>> loops) {
    var best = Rational.zero;
    var dir = Pt.of(1, 0);
    for (final l in loops) {
      for (var i = 0; i < l.length; i++) {
        final d = l[(i + 1) % l.length] - l[i];
        if (d.norm2 > best) (best, dir) = (d.norm2, d);
      }
    }
    final exact = dir.x == Rational.zero || dir.y == Rational.zero;
    final f = _Frame(exact ? Pt.of(1, 0) : dir.unit, exact);
    for (final l in loops) {
      for (var i = 0; i < l.length; i++) {
        final d = f._raw(l[(i + 1) % l.length] - l[i]);
        final low = minR(d.x.abs(), d.y.abs());
        if (low > (exact ? Rational.zero : rat('1/1000'))) return null;
      }
    }
    return f;
  }

  Pt _raw(Pt p) => Pt(p.dot(u), u.cross(p));
  Pt local(Pt p) {
    final q = _raw(p);
    return exact ? q : Pt(roundTo(q.x, 3), roundTo(q.y, 3));
  }

  Pt world(Pt p) => u * p.x + u.left * p.y;
}

class _Rect {
  const _Rect(this.x0, this.x1, this.y0, this.y1);
  final Rational x0, x1, y0, y1;
  Rational get w => x1 - x0;
  Rational get h => y1 - y0;
  Rational get area => w * h;
  _Rect grow(Rational d) => _Rect(x0 - d, x1 + d, y0 - d, y1 + d);
}

/// Région à angles droits découpée selon toutes ses coordonnées.
class _Grid {
  _Grid(this.frame, this.xs, this.ys, this.cells) {
    rects = _cover();
  }

  final _Frame frame;
  final List<Rational> xs, ys;
  final List<List<bool>> cells;
  late final List<_Rect> rects;

  static _Grid? of(_Frame f, List<List<Pt>> loops, List<List<Pt>> over) {
    final a = [
      for (final l in loops) [for (final p in l) f.local(p)],
    ];
    final b = [
      for (final l in over) [for (final p in l) f.local(p)],
    ];
    for (final l in b) {
      for (var i = 0; i < l.length; i++) {
        final d = l[(i + 1) % l.length] - l[i];
        if (minR(d.x.abs(), d.y.abs()) > rat('1/1000')) return null;
      }
    }
    List<Rational> axis(Rational Function(Pt) k) => {
      for (final l in [...a, ...b])
        for (final p in l) k(p),
    }.toList()..sort();
    final xs = axis((p) => p.x), ys = axis((p) => p.y);
    if (xs.length > 32 || ys.length > 32) return null;
    bool inside(Pt q, List<List<Pt>> ls) {
      var odd = false;
      for (final l in ls) {
        if (locate(q, l) == Side.inside) odd = !odd;
      }
      return odd;
    }

    return _Grid(f, xs, ys, [
      for (var i = 0; i + 1 < xs.length; i++)
        [
          for (var j = 0; j + 1 < ys.length; j++)
            () {
              final c = Pt(
                (xs[i] + xs[i + 1]) / rat(2),
                (ys[j] + ys[j + 1]) / rat(2),
              );
              return inside(c, a) && !inside(c, b);
            }(),
        ],
    ]);
  }

  static _Grid union(_Frame f, List<_Rect> rs) {
    List<Rational> sorted(Iterable<Rational> v) => v.toSet().toList()..sort();
    final xs = sorted([
      for (final r in rs) ...[r.x0, r.x1],
    ]);
    final ys = sorted([
      for (final r in rs) ...[r.y0, r.y1],
    ]);
    return _Grid(f, xs, ys, [
      for (var i = 0; i + 1 < xs.length; i++)
        [
          for (var j = 0; j + 1 < ys.length; j++)
            rs.any(
              (r) =>
                  r.x0 <= xs[i] &&
                  xs[i + 1] <= r.x1 &&
                  r.y0 <= ys[j] &&
                  ys[j + 1] <= r.y1,
            ),
        ],
    ]);
  }

  bool at(int i, int j) =>
      i >= 0 &&
      j >= 0 &&
      i < cells.length &&
      j < cells[i].length &&
      cells[i][j];

  bool full(int i0, int i1, int j0, int j1, [List<List<bool>>? m]) {
    for (var i = i0; i < i1; i++) {
      for (var j = j0; j < j1; j++) {
        if (!(m ?? cells)[i][j]) return false;
      }
    }
    return true;
  }

  /// Plus grand rectangle plein de [m], contenant [must] au besoin.
  (int, int, int, int)? largest(
    List<List<bool>> m, [
    (int, int, int, int)? must,
  ]) {
    (int, int, int, int)? best;
    var area = Rational.zero;
    for (var i0 = 0; i0 < cells.length; i0++) {
      for (var j0 = 0; j0 + 1 < ys.length; j0++) {
        if (!m[i0][j0]) continue;
        var top = ys.length - 1;
        for (var i1 = i0 + 1; i1 < xs.length && m[i1 - 1][j0]; i1++) {
          var j = j0;
          while (j < top && m[i1 - 1][j]) {
            j++;
          }
          top = j;
          if (must != null &&
              (i0 > must.$1 || i1 < must.$2 || j0 > must.$3 || top < must.$4)) {
            continue;
          }
          final a = (xs[i1] - xs[i0]) * (ys[top] - ys[j0]);
          if (a > area) (area, best) = (a, (i0, i1, j0, top));
        }
      }
    }
    return best;
  }

  _Rect rect((int, int, int, int) r) =>
      _Rect(xs[r.$1], xs[r.$2], ys[r.$3], ys[r.$4]);

  /// Rectangles maximaux recouvrant la région, filets négligés.
  List<_Rect> _cover() {
    final left = [
          for (final c in cells) [...c],
        ],
        out = <_Rect>[];
    while (true) {
      final seed = largest(left);
      if (seed == null) break;
      final whole = largest(cells, seed)!;
      for (var i = whole.$1; i < whole.$2; i++) {
        for (var j = whole.$3; j < whole.$4; j++) {
          left[i][j] = false;
        }
      }
      final r = rect(whole);
      if (r.w >= _sliver && r.h >= _sliver) out.add(r);
    }
    return out;
  }

  Rational get area {
    var s = Rational.zero;
    for (var i = 0; i < cells.length; i++) {
      for (var j = 0; j < cells[i].length; j++) {
        if (cells[i][j]) s += (xs[i + 1] - xs[i]) * (ys[j + 1] - ys[j]);
      }
    }
    return s;
  }

  /// Bandes disjointes.
  List<_Rect> get strips {
    final out = <_Rect>[];
    for (var i = 0; i < cells.length; i++) {
      var j = 0;
      while (j < cells[i].length) {
        if (!cells[i][j]) {
          j++;
          continue;
        }
        final from = j;
        while (j < cells[i].length && cells[i][j]) {
          j++;
        }
        out.add(_Rect(xs[i], xs[i + 1], ys[from], ys[j]));
      }
    }
    return out;
  }

  /// Côtés du contour, région à gauche.
  List<(Pt, Pt)> get edges {
    final out = <(Pt, Pt)>[];
    for (var i = 0; i < cells.length; i++) {
      for (var j = 0; j < cells[i].length; j++) {
        if (!cells[i][j]) continue;
        final a = Pt(xs[i], ys[j]), b = Pt(xs[i + 1], ys[j]);
        final c = Pt(xs[i + 1], ys[j + 1]), d = Pt(xs[i], ys[j + 1]);
        if (!at(i, j - 1)) out.add((a, b));
        if (!at(i + 1, j)) out.add((b, c));
        if (!at(i, j + 1)) out.add((c, d));
        if (!at(i - 1, j)) out.add((d, a));
      }
    }
    return out;
  }
}

/// Un corps de toit à faîte : [alongX] donne le sens du faîte.
class _Wing {
  const _Wing(this.r, this.alongX, {this.open0 = true, this.open1 = true});
  final _Rect r;
  final bool alongX;

  /// Bouts libres; sinon le corps se fond dans un autre.
  final bool open0, open1;
}

class _Faces {
  _Faces(this.frame, this.plan, this.spec)
    : roof = roofings[spec.covering] ?? roofings[defaultRoofing]!,
      wall = claddings[plan.shell.cladding] ?? claddings[defaultCladding]!,
      wallColor = claddingColor(plan.shell);
  final _Frame? frame;
  final Plan plan;
  final RoofSpec spec;
  final SurfaceFinish roof, wall;
  final int wallColor;
  final list = <Face3>[];

  int get roofColor => spec.color == null ? roof.color : argb(spec.color!);
  static const trim = 0xFFF1F0EC;

  void add(List<V3> local, int color, [SurfaceFinish? finish]) {
    final f = frame;
    final pts = f == null
        ? local
        : [
            for (final p in local)
              () {
                final ux = f.u.x.toDouble(), uy = f.u.y.toDouble();
                return V3(p.x * ux - p.y * uy, p.x * uy + p.y * ux, p.z);
              }(),
          ];
    list.add(
      Face3(FaceKind.wall, pts, ref: 'roof', color: color, finish: finish),
    );
  }

  void slope(List<V3> p) => add(p, roofColor, roof);
  void band((double, double) a, (double, double) b, double z0, double z1) =>
      add([
        V3(a.$1, a.$2, z0),
        V3(b.$1, b.$2, z0),
        V3(b.$1, b.$2, z1),
        V3(a.$1, a.$2, z1),
      ], trim);
}

RoofModel _rectilinear(Plan plan, RoofSpec spec, _Grid grid) {
  final o = spec.overhang, out = _Faces(grid.frame, plan, spec);
  final region = grid.area;
  final wide = _Grid.union(grid.frame, [for (final r in grid.rects) r.grow(o)]);
  final edges = wide.edges;
  Rational length(Iterable<(Pt, Pt)> es) =>
      es.fold(Rational.zero, (s, e) => s + (e.$2 - e.$1).norm);
  (double, double) d(Pt p) => (p.x.toDouble(), p.y.toDouble());

  if (spec.type == RoofType.flat || spec.type == RoofType.shed) {
    return _single(
      plan,
      spec,
      out,
      region,
      wide.area,
      [
        for (final r in wide.strips)
          [Pt(r.x0, r.y0), Pt(r.x1, r.y0), Pt(r.x1, r.y1), Pt(r.x0, r.y1)],
      ],
      edges,
      grid.edges,
    );
  }

  final p = spec.slope.toDouble(), over = o.toDouble();
  var height = 0.0;
  if (spec.type == RoofType.hip) {
    for (final r in grid.rects) {
      final g = r.grow(o);
      final x0 = g.x0.toDouble(), x1 = g.x1.toDouble();
      final y0 = g.y0.toDouble(), y1 = g.y1.toDouble();
      final h = math.min(x1 - x0, y1 - y0) / 2, z = roofEdge + p * h;
      height = math.max(height, z);
      const e = roofEdge;
      if (x1 - x0 >= y1 - y0) {
        final a = V3(x0 + h, y0 + h, z), b = V3(x1 - h, y0 + h, z);
        out
          ..slope([V3(x0, y0, e), V3(x1, y0, e), b, a])
          ..slope([V3(x1, y1, e), V3(x0, y1, e), a, b])
          ..slope([V3(x0, y1, e), V3(x0, y0, e), a])
          ..slope([V3(x1, y0, e), V3(x1, y1, e), b]);
      } else {
        final a = V3(x0 + h, y0 + h, z), b = V3(x0 + h, y1 - h, z);
        out
          ..slope([V3(x0, y1, e), V3(x0, y0, e), a, b])
          ..slope([V3(x1, y0, e), V3(x1, y1, e), b, a])
          ..slope([V3(x0, y0, e), V3(x1, y0, e), a])
          ..slope([V3(x1, y1, e), V3(x0, y1, e), b]);
      }
    }
    for (final (a, b) in edges) {
      out.band(d(a), d(b), 0, roofEdge);
    }
    _soffit(out, wide.strips, over);
    return RoofModel._(
      spec: spec,
      faces: out.list,
      footprint: region,
      projected: wide.area,
      eaves: length(edges),
      rakes: Rational.zero,
      gables: Rational.zero,
      height: height,
    );
  }

  // ---------------------------------------------------------- Deux versants
  final wings = _wings(grid, spec.turn.isOdd);
  final rakes = <(Pt, Pt)>[], low = <(Pt, Pt)>[];
  bool within(Rational v, Rational a, Rational b) => v >= a && v <= b;
  for (final e in edges) {
    final (a, b) = e;
    final m = Pt((a.x + b.x) / rat(2), (a.y + b.y) / rat(2));
    final rake = wings.any((w) {
      final g = w.r.grow(o);
      if (w.alongX) {
        return within(m.y, g.y0, g.y1) &&
            ((w.open0 && m.x == g.x0) || (w.open1 && m.x == g.x1)) &&
            a.x == b.x;
      }
      return within(m.x, g.x0, g.x1) &&
          ((w.open0 && m.y == g.y0) || (w.open1 && m.y == g.y1)) &&
          a.y == b.y;
    });
    (rake ? rakes : low).add(e);
  }

  var gables = Rational.zero;
  for (final w in wings) {
    // Repère (t le long du faîte, s en travers).
    final r = w.r;
    final (t0, t1) = w.alongX ? (r.x0, r.x1) : (r.y0, r.y1);
    final (s0, s1) = w.alongX ? (r.y0, r.y1) : (r.x0, r.x1);
    V3 v(double t, double s, double z) => w.alongX ? V3(t, s, z) : V3(s, t, z);
    // Le repère transposé change d'orientation.
    List<V3> o3(List<V3> f) => w.alongX ? f : f.reversed.toList();
    final a = t0.toDouble(), b = t1.toDouble();
    final l = s0.toDouble() - over, h = s1.toDouble() + over;
    final m = (l + h) / 2, z = roofEdge + p * (h - l) / 2;
    height = math.max(height, z);
    final ta = a - (w.open0 ? over : 0), tb = b + (w.open1 ? over : 0);
    const e = roofEdge;
    out
      ..slope(o3([v(ta, l, e), v(tb, l, e), v(tb, m, z), v(ta, m, z)]))
      ..slope(o3([v(tb, h, e), v(ta, h, e), v(ta, m, z), v(tb, m, z)]));
    // Bas de pente et dessous plat jusqu'au mur.
    final wl = s0.toDouble(), wh = s1.toDouble();
    out
      ..add(
        o3([v(ta, l, 0), v(tb, l, 0), v(tb, l, e), v(ta, l, e)]),
        _Faces.trim,
      )
      ..add(
        o3([v(tb, h, 0), v(ta, h, 0), v(ta, h, e), v(tb, h, e)]),
        _Faces.trim,
      );
    if (over > 0) {
      out
        ..add(
          o3([v(ta, wl, 0), v(tb, wl, 0), v(tb, l, 0), v(ta, l, 0)]),
          _Faces.trim,
        )
        ..add(
          o3([v(ta, h, 0), v(tb, h, 0), v(tb, wh, 0), v(ta, wh, 0)]),
          _Faces.trim,
        );
    }
    for (final (free, at, edge, back) in [
      (w.open0, a, ta, true),
      (w.open1, b, tb, false),
    ]) {
      if (!free) continue;
      List<V3> side(List<V3> f) => o3(back ? f.reversed.toList() : f);
      final lift = e + p * over;
      out.add(
        side([
          v(at, wl, 0),
          v(at, wh, 0),
          v(at, wh, lift),
          v(at, m, z),
          v(at, wl, lift),
        ]),
        out.wallColor,
        out.wall,
      );
      for (final (q, sign) in [(l, 1.0), (h, -1.0)]) {
        // Bordure de rive, puis dessous du débord.
        final f = [
          v(edge, q, 0),
          v(edge, m, z - e),
          v(edge, m, z),
          v(edge, q, e),
        ];
        out.add(side(sign > 0 ? f : f.reversed.toList()), _Faces.trim);
        if (over == 0) continue;
        final g = [
          v(at, q, 0),
          v(edge, q, 0),
          v(edge, m, z - e),
          v(at, m, z - e),
        ];
        final up = o3(back == (sign > 0) ? g.reversed.toList() : g);
        out.add(
          Face3(FaceKind.wall, up).normal.z > 0 ? up.reversed.toList() : up,
          _Faces.trim,
        );
      }
      // Pignon : intégrale exacte de la hauteur sur la partie libre du bout.
      final end = back ? t0 : t1, mid = (s0 + s1) / rat(2);
      final base = spec.slope * o + _edgeR;
      Rational rise(Rational s) =>
          base + spec.slope * (s <= mid ? s - s0 : s1 - s);
      for (final (p0, p1) in grid.edges) {
        final along = w.alongX ? p0.x == p1.x : p0.y == p1.y;
        if (!along || (w.alongX ? p0.x : p0.y) != end) continue;
        final u0 = w.alongX ? p0.y : p0.x, u1 = w.alongX ? p1.y : p1.x;
        final lo = maxR(minR(u0, u1), s0), hi = minR(maxR(u0, u1), s1);
        if (hi <= lo) continue;
        final cuts = [lo, if (mid > lo && mid < hi) mid, hi];
        for (var k = 0; k + 1 < cuts.length; k++) {
          gables +=
              (cuts[k + 1] - cuts[k]) *
              (rise(cuts[k]) + rise(cuts[k + 1])) /
              rat(2);
        }
      }
    }
  }
  return RoofModel._(
    spec: spec,
    faces: out.list,
    footprint: region,
    projected: wide.area,
    eaves: length(low),
    rakes: length(rakes) * spec.factor,
    gables: gables,
    height: height,
  );
}

final Rational _edgeR = rat('16/100');

/// Dessous de toit : bandes de la projection, vues d'en bas.
void _soffit(_Faces out, List<_Rect> strips, double over) {
  if (over <= 0) return;
  for (final r in strips) {
    final x0 = r.x0.toDouble(), x1 = r.x1.toDouble();
    final y0 = r.y0.toDouble(), y1 = r.y1.toDouble();
    out.add([
      V3(x0, y1, 0),
      V3(x1, y1, 0),
      V3(x1, y0, 0),
      V3(x0, y0, 0),
    ], _Faces.trim);
  }
}

/// Corps principal, puis ailes dont le faîte vient mourir dans le premier.
List<_Wing> _wings(_Grid g, bool turned) {
  final left = [
    for (final c in g.cells) [...c],
  ];
  final wings = <_Wing>[];
  void take((int, int, int, int) r) {
    for (var i = r.$1; i < r.$2; i++) {
      for (var j = r.$3; j < r.$4; j++) {
        left[i][j] = false;
      }
    }
  }

  while (true) {
    final seed = g.largest(left);
    if (seed == null) break;
    final r = g.rect(seed);
    if (r.w < _sliver || r.h < _sliver) {
      take(seed);
      continue;
    }
    if (wings.isEmpty) {
      wings.add(_Wing(r, (r.w >= r.h) != turned));
      take(seed);
      continue;
    }
    _Wing? wing;
    for (final m in wings) {
      final n = m.r;
      final mid = m.alongX ? (n.y0 + n.y1) / rat(2) : (n.x0 + n.x1) / rat(2);
      final span = m.alongX ? n.h : n.w;
      final inX = r.x0 >= n.x0 && r.x1 <= n.x1;
      final inY = r.y0 >= n.y0 && r.y1 <= n.y1;
      if (inX && r.w <= span && (r.y0 == n.y1 || r.y1 == n.y0)) {
        final above = r.y0 == n.y1;
        final to = m.alongX ? mid : (above ? n.y1 : n.y0);
        wing = _Wing(
          _Rect(r.x0, r.x1, above ? to : r.y0, above ? r.y1 : to),
          false,
          open0: !above,
          open1: above,
        );
      } else if (inY && r.h <= span && (r.x0 == n.x1 || r.x1 == n.x0)) {
        final right = r.x0 == n.x1;
        final to = m.alongX ? (right ? n.x1 : n.x0) : mid;
        wing = _Wing(
          _Rect(right ? to : r.x0, right ? r.x1 : to, r.y0, r.y1),
          true,
          open0: !right,
          open1: right,
        );
      }
      if (wing != null) break;
    }
    if (wing != null) {
      wings.add(wing);
      take(seed);
      continue;
    }
    final whole = g.largest(g.cells, seed)!;
    final q = g.rect(whole);
    wings.add(_Wing(q, q.w >= q.h));
    take(whole);
  }
  return wings;
}

/// Toit d'un seul plan, horizontal ou incliné, sur un contour quelconque.
RoofModel _single(
  Plan plan,
  RoofSpec spec,
  _Faces out,
  Rational region,
  Rational projected,
  List<List<Pt>> tops,
  List<(Pt, Pt)> edges,
  List<(Pt, Pt)> walls,
) {
  final slope = spec.slope;
  final dir = [
    Pt.of(0, 1),
    Pt.of(1, 0),
    Pt.of(0, -1),
    Pt.of(-1, 0),
  ][spec.turn % 4];
  final low = tops.expand((t) => t).map((p) => p.dot(dir)).reduce(minR);
  Rational z(Pt p) => slope * (p.dot(dir) - low);
  V3 at(Pt p, double dz) =>
      V3(p.x.toDouble(), p.y.toDouble(), z(p).toDouble() + dz);
  var height = 0.0;
  for (final t in tops) {
    out.slope([for (final p in t) at(p, roofEdge)]);
    out.add([for (final p in t.reversed) at(p, 0)], _Faces.trim);
    for (final p in t) {
      height = math.max(height, at(p, roofEdge).z);
    }
  }
  var eaves = Rational.zero, rakes = Rational.zero, sides = Rational.zero;
  for (final (a, b) in edges) {
    out.add([
      at(a, 0),
      at(b, 0),
      at(b, roofEdge),
      at(a, roofEdge),
    ], _Faces.trim);
    final l = (b - a).norm, dz = z(b) - z(a);
    if (slope.signum == 0) {
      eaves += l;
    } else if (dz == Rational.zero && z(a) == Rational.zero) {
      eaves += l;
    } else {
      rakes += sqrtRational(l * l + dz * dz);
    }
  }
  if (slope.signum > 0) {
    for (final (a, b) in walls) {
      final za = z(a), zb = z(b);
      sides += (b - a).norm * (za + zb) / rat(2);
      out.add(
        [
          V3(a.x.toDouble(), a.y.toDouble(), 0),
          V3(b.x.toDouble(), b.y.toDouble(), 0),
          at(b, 0),
          at(a, 0),
        ],
        out.wallColor,
        out.wall,
      );
    }
  }
  return RoofModel._(
    spec: spec,
    faces: out.list,
    footprint: region,
    projected: projected,
    eaves: eaves,
    rakes: rakes,
    gables: sides,
    height: height,
  );
}

RoofModel _polygon(Plan plan, RoofSpec spec, List<Pt> loop) {
  final out = _Faces(null, plan, spec), n = loop.length;
  final wide = _offset(loop, List.filled(n, spec.overhang));
  List<(Pt, Pt)> sides(List<Pt> p) => [
    for (var i = 0; i < p.length; i++) (p[i], p[(i + 1) % p.length]),
  ];
  if (!isSimplePolygon(wide)) return _refused(spec, _notConvex);
  final area = _areaOf([wide]);
  if (spec.type != RoofType.hip) {
    return _single(
      plan,
      spec,
      out,
      _areaOf([loop]),
      area,
      triangulate(wide),
      sides(wide),
      sides(loop),
    );
  }
  for (var i = 0; i < n; i++) {
    if (orient(wide[i], wide[(i + 1) % n], wide[(i + 2) % n]).signum <= 0) {
      return _refused(spec, _notConvex);
    }
  }
  // Chaque versant est la zone la plus proche de son côté.
  final p = [for (final q in wide) (q.x.toDouble(), q.y.toDouble())];
  final slope = spec.slope.toDouble();
  double dist(int i, (double, double) q) {
    final (ax, ay) = p[i];
    final (bx, by) = p[(i + 1) % n];
    final l = math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
    return ((bx - ax) * (q.$2 - ay) - (by - ay) * (q.$1 - ax)) / l;
  }

  var height = 0.0;
  for (var i = 0; i < n; i++) {
    var part = [...p];
    for (var k = 0; k < n && part.isNotEmpty; k++) {
      if (k == i) continue;
      double side((double, double) q) => dist(k, q) - dist(i, q);
      final kept = <(double, double)>[];
      for (var m = 0; m < part.length; m++) {
        final a = part[m], b = part[(m + 1) % part.length];
        final da = side(a), db = side(b);
        if (da >= -1e-9) kept.add(a);
        if ((da > 1e-9 && db < -1e-9) || (da < -1e-9 && db > 1e-9)) {
          final t = da / (da - db);
          kept.add((a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t));
        }
      }
      part = kept;
    }
    if (part.length < 3) continue;
    final f = [
      for (final q in part) V3(q.$1, q.$2, roofEdge + slope * dist(i, q)),
    ];
    for (final v in f) {
      height = math.max(height, v.z);
    }
    out.slope(f);
    out.band(p[i], p[(i + 1) % n], 0, roofEdge);
  }
  if (spec.overhang.signum > 0) {
    out.add([for (final q in p.reversed) V3(q.$1, q.$2, 0)], _Faces.trim);
  }
  return RoofModel._(
    spec: spec,
    faces: out.list,
    footprint: _areaOf([loop]),
    projected: area,
    eaves: perimeterOf(wide),
    rakes: Rational.zero,
    gables: Rational.zero,
    height: height,
  );
}
