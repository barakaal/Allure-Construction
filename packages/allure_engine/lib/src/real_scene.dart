import 'dart:math' as math;
import 'dart:typed_data';

import 'package:rational/rational.dart';

import 'items.dart';
import 'leaves.dart';
import 'mesh.dart';
import 'placement.dart';
import 'plan.dart';
import 'sculpt.dart';
import 'shell.dart';
import 'stairs.dart';
import 'tracer.dart';

part 'real_cabinets.dart';
part 'real_models.dart';

V3 _unit(V3 v) => v * (1 / math.max(1e-12, v.length));

/// Traduit un plan en scène réaliste : mêmes dimensions que la vue 3D, avec
/// arêtes adoucies, coussins galbés, feuillages, plis et matières.
class RealScene {
  /// Objets du catalogue qui ont une forme sculptée.
  static Iterable<String> get sculpted => _models.keys;

  RealScene._(this.closed);
  final bool closed;
  Map<String, double> _open = const {};
  final _soup = Soup();
  final _known = <(Matter, int, double, int), int>{};
  final _lamps = <Lamp>[], _portals = <Portal>[];
  final _rooms = <Float64List>[];
  final _heights = <(double, double)>[];
  final _boxes = <Float64List>[];

  /// [closed] : plafonds posés, lumière par les fenêtres. Sinon la scène est
  /// ouverte au ciel; chaque vue peut escamoter des murs ([Tracer]).
  ///
  /// [pits] : contours convexes antihoraires sans herbe, sous une maison
  /// montée au-dessus du terrain.
  ///
  /// [open] : portes et fenêtres ouvertes, par [leafRef]. En scène close,
  /// chaque vantail garde un nom ([leafName]) : la puce graphique le déplace
  /// sans rien reconstruire.
  static TraceScene of(
    Plan plan, {
    bool closed = true,
    List<List<(double, double)>> holes = const [],
    List<(List<Face3>, double)> extra = const [],
    List<(Plan, double)> others = const [],
    Mood mood = Mood.day,
    bool? lights,
    double? grade,
    List<List<(double, double)>> pits = const [],
    Map<String, double> open = const {},
  }) {
    final s = RealScene._(closed).._open = open;
    // Le plancher de chaque niveau s'ouvre au-dessus des escaliers du dessous.
    final pile = [(plan, 0.0), ...others]..sort((a, b) => a.$2.compareTo(b.$2));
    final low = grade ?? pile.first.$2;
    // Un sous-sol passe sous le terrain : l'herbe s'ouvre à ses escaliers.
    s._ground(low, [
      ...pits,
      for (final (p, z) in pile)
        if (z < low)
          for (final i in p.items.values)
            if (isStairs(i.type)) ItemFrame(i).around(.25),
    ]);
    List<List<(double, double)>> wells(double z) {
      final under = pile.where((l) => l.$2 < z).lastOrNull;
      return under == null ? const [] : stairWells(under.$1);
    }

    final on = lights ?? mood != Mood.day;
    double? above(double z) => pile.where((l) => l.$2 > z).firstOrNull?.$2;
    s._level(plan, 0, true, holes.isEmpty ? wells(0) : holes, on, above(0));
    for (final (p, z) in others) {
      s._level(p, z, false, wells(z), on, above(z));
    }
    for (final (faces, z) in extra) {
      for (final f in faces) {
        s._face(f, z);
      }
    }
    return TraceScene(
      s._soup,
      lamps: s._lamps,
      portals: s._portals,
      rooms: s._rooms,
      closed: closed,
      mood: mood,
      heights: s._heights,
      boxes: s._boxes,
    );
  }

  int _mat(Matter m, int color, {double scale = .2, int seed = 0}) =>
      _known[(m, color, scale, seed)] ??= _soup.surface(
        Surface(m, color, scale: scale, seed: seed),
      );

  void _ground(double z, List<List<(double, double)>> holes) {
    const r = 1500.0;
    final m = _mat(Matter.grass, 0xFF5E7F45);
    const up = V3(0, 0, 1);
    var parts = [
      [(-r, -r), (r, -r), (r, r), (-r, r)],
    ];
    for (final h in holes) {
      parts = [for (final p in parts) ...outsideOf(p, h)];
    }
    for (final p in parts) {
      V3 at(int i) => V3(p[i].$1, p[i].$2, z - .006);
      for (var i = 1; i + 1 < p.length; i++) {
        final j = i + 1;
        _soup.tri(m, at(0), at(i), at(j), up, up, up, p[0], p[i], p[j]);
      }
    }
  }

  void _level(
    Plan plan,
    double dz,
    bool cut,
    List<List<(double, double)>> holes,
    bool lights,
    double? above,
  ) {
    // Une pièce monte jusqu'au plancher suivant : l'escalier est dedans.
    final base = _rooms.length, index = <String, int>{};
    final inside = closed || dz == 0;
    final stairs = above == null
        ? const <List<(double, double)>>[]
        : stairWells(plan);
    for (final r in plan.rooms.values) {
      final pts = plan.interior(r).points;
      index[r.id] = base + index.length;
      if (inside) {
        _heights.add((dz, above ?? dz + plan.ceiling.toDouble()));
        _rooms.add(
          Float64List.fromList([
            for (final p in pts) ...[p.x.toDouble(), p.y.toDouble()],
          ]),
        );
      }
    }
    if (closed) {
      // Plafonds, puis leur dessus en deux couches pour qu'un joint de l'une
      // soit couvert par l'autre; tous s'ouvrent aux escaliers.
      final cap = _mat(Matter.concrete, 0xFF8A8F95);
      for (final f in floorFaces(plan, holes: stairs)) {
        final z = plan.rooms[f.ref]!.ceilingHeight.toDouble() + dz;
        _polygon(
          [for (final p in f.points.reversed) V3(p.x, p.y, z)],
          _mat(Matter.paint, 0xFFF6F5F1),
          const V3(0, 0, -1),
        );
        for (final up in [.1, .2]) {
          _polygon(
            [for (final p in f.points) V3(p.x, p.y, z + up)],
            cap,
            const V3(0, 0, 1),
          );
        }
      }
      // Le plafond déborde un peu sur les murs : aucun jour dans l'angle.
      for (final r in plan.rooms.values) {
        final z = r.ceilingHeight.toDouble() + dz;
        final p = [
          for (final q in plan.interior(r).points)
            V3(q.x.toDouble(), q.y.toDouble(), z),
        ];
        for (var i = 0; i < p.length; i++) {
          final a = p[i], b = p[(i + 1) % p.length], u = _unit(b - a);
          final out = V3(u.y, -u.x, 0) * .02;
          _polygon(
            [a, b, b + out, a + out],
            _mat(Matter.paint, 0xFFF6F5F1),
            const V3(0, 0, -1),
          );
        }
      }
    }
    for (final f in floorFaces(plan, holes: holes)) {
      final room = plan.rooms[f.ref]!, id = room.floor ?? defaultFloor;
      final finish = floorFinishes[id] ?? floorFinishes[defaultFloor]!;
      final m = switch (finish.pattern) {
        FloorPattern.planks => _mat(Matter.planks, finish.color),
        FloorPattern.herringbone => _mat(Matter.herringbone, finish.color),
        FloorPattern.tiles => _mat(Matter.tiles, finish.color, scale: .4),
        FloorPattern.plain =>
          id == 'carpet'
              ? _mat(Matter.carpet, finish.color)
              : _mat(Matter.concrete, finish.color),
      };
      _polygon(
        [for (final p in f.points) V3(p.x, p.y, dz)],
        m,
        const V3(0, 0, 1),
        grow: .0008,
      );
    }
    // Seuils : le plancher passe sous les portes et les passages.
    V3 at(Wall w, Rational along, double side, double z) {
      final a = plan.start(w), u = (plan.end(w) - a).unit, p = a + u * along;
      final n = u.left;
      return V3(
        p.x.toDouble() + n.x.toDouble() * side,
        p.y.toDouble() + n.y.toDouble() * side,
        z + dz,
      );
    }

    for (final o in plan.openings.values) {
      if (o.kind == OpeningKind.window || o.sill.signum > 0) continue;
      final w = plan.walls[o.wallId]!, h = w.thickness.toDouble() / 2;
      final end = o.offset + o.width;
      _polygon(
        [
          at(w, o.offset, h, -.001),
          at(w, o.offset, -h, -.001),
          at(w, end, -h, -.001),
          at(w, end, h, -.001),
        ],
        _mat(Matter.wood, 0xFFA9764A),
        const V3(0, 0, 1),
      );
    }
    if (closed) {
      // Dessus des murs, sans quoi le soleil filtrerait au ras des cloisons.
      final cap = _mat(Matter.concrete, 0xFF8A8F95);
      _soup.inner = true;
      for (final up in [.1, .2]) {
        for (final w in plan.walls.values) {
          final h = w.thickness.toDouble() / 2, z = w.height.toDouble() + up;
          final l = plan.wallLength(w), e = w.thickness;
          _polygon(
            [
              at(w, -e, h, z),
              at(w, -e, -h, z),
              at(w, l + e, -h, z),
              at(w, l + e, h, z),
            ],
            cap,
            const V3(0, 0, 1),
          );
        }
      }
      _soup.inner = false;
    }
    for (final w in plan.walls.values) {
      for (final f in wallSkin(plan, w)) {
        final ref = f.leaf == null ? '' : leafRef(dz, f.ref!);
        final t = _open[ref];
        _soup
          ..attach(
            closed && f.leaf != null
                ? leafName(ref, f.leaf!)
                : (cut ? f.host : null),
          )
          ..shell = f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge;
        _face(t == null ? f : swung(plan, [f], {f.ref!: t}).single, dz);
      }
    }
    for (final i in plan.items.values) {
      final mount = itemType(i.type).mount;
      // Sans plafond, un luminaire flotterait dans le vide.
      if (!closed && mount == Mount.ceiling && dz == 0) continue;
      _soup.attach(cut ? hangsOn(i) : null);
      _soup.shell = false;
      if (closed || dz == 0) _boxes.add(_boxOf(i, dz));
      final r = plan.roomAt(i.at);
      _item(i, dz, r == null ? -1 : index[r.id]!, lights);
    }
    _soup
      ..attach(null)
      ..shell = true;
    if (!closed) return;
    // Baies : fenêtres et portes vitrées des murs extérieurs.
    for (final o in plan.openings.values) {
      final rooms = plan.roomsOf(o.wallId);
      if (rooms.length != 1) continue;
      final glazed = o.kind == OpeningKind.window || styleOf(o).id == 'patio';
      if (!glazed && o.kind != OpeningKind.passage) continue;
      final w = plan.walls[o.wallId]!, a = plan.start(w);
      final u = (plan.end(w) - a).unit, p = a + u * o.offset;
      final along = V3(u.x.toDouble(), u.y.toDouble(), 0);
      _portals.add(
        Portal(
          V3(p.x.toDouble(), p.y.toDouble(), o.sill.toDouble() + dz),
          along * o.width.toDouble(),
          o.height.toDouble(),
          V3(-along.y, along.x, 0),
          index[rooms.single.id]!,
        ),
      );
    }
    // Une pièce sans fenêtre ni lampe reste lisible.
    for (final r in plan.rooms.values) {
      final k = index[r.id]!;
      if (_portals.any((p) => p.room == k) || _lamps.any((l) => l.room == k)) {
        continue;
      }
      final pts = plan.interior(r).points, n = pts.length;
      _lamps.add(
        Lamp(
          V3(
            pts.fold(0.0, (s, p) => s + p.x.toDouble()) / n,
            pts.fold(0.0, (s, p) => s + p.y.toDouble()) / n,
            r.ceilingHeight.toDouble() - .12 + dz,
          ),
          .1,
          .5,
          down: true,
          room: k,
        ),
      );
    }
  }

  /// Encombrement d'un objet : centre, axe, demi-côtés, bas et haut.
  static Float64List _boxOf(Item i, double dz) {
    final f = ItemFrame(i), z = i.elevation.toDouble() + dz;
    return Float64List.fromList([
      f.x, f.y, f.c, f.s, f.w / 2, f.d / 2, z, z + i.height.toDouble(), //
    ]);
  }

  void _face(Face3 f, double dz) {
    _soup.inner = f.kind == FaceKind.wallEdge;
    final n = _unit(f.normal), s = f.finish;
    final color = f.color ?? 0xFF3C4B5A;
    final int m;
    if (s != null) {
      m = _mat(
        switch (s.texture) {
          Texture.laps => Matter.laps,
          Texture.boards => Matter.boards,
          Texture.bricks =>
            s.pitch < .15
                ? Matter.bricks
                : (n.z > .1 ? Matter.shingles : Matter.blocks),
          Texture.shingles => Matter.shingles,
          Texture.seams => Matter.seams,
          Texture.plain => n.z > .1 ? Matter.concrete : Matter.stucco,
        },
        color,
        scale: s.pitch,
      );
    } else {
      m = switch (f.kind) {
        FaceKind.glass => _mat(Matter.glass, 0xFFFFFFFF),
        FaceKind.door =>
          color == 0xFF4A4F55
              ? _mat(Matter.metal, 0xFF8A8F95)
              : _mat(Matter.lacquer, color),
        FaceKind.trim => _mat(Matter.lacquer, color),
        _ => _mat(Matter.paint, color),
      };
    }
    _polygon(
      [for (final p in f.points) V3(p.x, p.y, p.z + dz)],
      m,
      n,
      grow: f.kind == FaceKind.wall ? .0008 : 0,
    );
    _soup.inner = false;
  }

  /// Contour de [p] repoussé de [by] vers l'extérieur, dans son plan.
  static List<V3> _grown(List<V3> p, V3 n, double by) {
    final k = p.length, out = <V3>[];
    for (var i = 0; i < k; i++) {
      final a = _unit(p[i] - p[(i + k - 1) % k]);
      final b = _unit(p[(i + 1) % k] - p[i]);
      final u = a.cross(n), v = b.cross(n), c = 1 + u.dot(v);
      // Pointe très aiguë : on s'en tient à un débord droit.
      out.add(p[i] + (u + v) * (c < .3 ? by : by / c));
    }
    return out;
  }

  /// Polygone plan, concave au besoin; trame en mètres dans son plan.
  ///
  /// [grow] : débord en mètres, pour qu'aucun jour ne perce entre deux faces
  /// voisines dont les sommets ne coïncident pas.
  void _polygon(List<V3> p, int mat, V3 n, {double grow = 0}) {
    if (grow > 0) p = _grown(p, n, grow);
    // u horizontal, v vers le haut de la face.
    final flat = n.z.abs() > .999;
    final u = flat ? const V3(1, 0, 0) : _unit(const V3(0, 0, 1).cross(n));
    final v = flat ? const V3(0, 1, 0) : n.cross(u);
    (double, double) uv(V3 q) => (q.dot(u), q.dot(v));
    void out(V3 a, V3 b, V3 c) =>
        _soup.tri(mat, a, b, c, n, n, n, uv(a), uv(b), uv(c));
    final left = [...p];
    while (left.length > 3) {
      var cut = -1;
      for (var i = 0; i < left.length && cut < 0; i++) {
        final a = left[(i + left.length - 1) % left.length];
        final b = left[i], c = left[(i + 1) % left.length];
        double turn(V3 x, V3 y, V3 z) => (y - x).cross(z - x).dot(n);
        if (turn(a, b, c) <= 1e-10) continue;
        final free = !left.any(
          (q) =>
              !identical(q, a) &&
              !identical(q, b) &&
              !identical(q, c) &&
              turn(a, b, q) > 1e-10 &&
              turn(b, c, q) > 1e-10 &&
              turn(c, a, q) > 1e-10,
        );
        if (free) cut = i;
      }
      if (cut < 0) {
        left.removeAt(0);
        continue;
      }
      out(
        left[(cut + left.length - 1) % left.length],
        left[cut],
        left[(cut + 1) % left.length],
      );
      left.removeAt(cut);
    }
    if (left.length == 3) out(left[0], left[1], left[2]);
  }

  // ------------------------------------------------------------------ Objets

  void _item(Item i, double dz, int room, bool lights) {
    final t = itemType(i.type), f = ItemFrame(i);
    final h = i.height.toDouble(), z0 = i.elevation.toDouble() + dz;
    final main = i.color == null ? t.color : argb(i.color!);
    final id = i.id.hashCode & 1023;

    /// Point du monde pour (x, y, z) locaux en mètres, centrés au sol.
    V3 at(double x, double y, double z) =>
        V3(f.x + x * f.c - y * f.s, f.y + x * f.s + y * f.c, z0 + z);
    V3 dir(V3 n) => V3(n.x * f.c - n.y * f.s, n.x * f.s + n.y * f.c, n.z);

    final model = _models[i.type];
    if (model != null) {
      model(
        _Make(
          this,
          i,
          Sculpt(_soup, at, dir),
          main,
          f.w,
          f.d,
          h,
          id,
          (ok) => _parts(i, f, h, main, id, room, lights, at, dir, ok),
          (p, radius, power, {down = false}) {
            if (!lights) return;
            _lamps.add(
              Lamp(at(p.x, p.y, p.z), radius, power, down: down, room: room),
            );
          },
        ),
      );
      return;
    }
    if (i.type == 'curtains') {
      _curtains(f, h, _mat(Matter.fabric, main, seed: id), at, dir);
    }
    _parts(i, f, h, main, id, room, lights, at, dir, (_, _) => true);
  }

  /// Volumes simples du catalogue, arêtes adoucies.
  void _parts(
    Item i,
    ItemFrame f,
    double h,
    int main,
    int id,
    int room,
    bool lights,
    V3 Function(double, double, double) at,
    V3 Function(V3) dir,
    bool Function(int rank, ItemPart part) keep,
  ) {
    final t = itemType(i.type), parts = partsOf(i);
    var k = 0;
    for (final p in parts) {
      final seed = id * 7 + k++;
      if (!keep(k - 1, p)) continue;
      if (i.type == 'curtains' && p.color == null) continue;
      if (i.type == 'art' && k > 2) break;
      final color = p.color ?? main;
      var m = matterOf(t, p);
      if (i.type == 'art' && k == 2) m = Matter.art;
      final cx = ((p.x0 + p.x1) / 2 - .5) * f.w;
      final cy = ((p.y0 + p.y1) / 2 - .5) * f.d;
      final cz = (p.z0 + p.z1) / 2 * h;
      final hx = (p.x1 - p.x0) / 2 * f.w, hy = (p.y1 - p.y0) / 2 * f.d;
      final hz = (p.z1 - p.z0) / 2 * h;
      if (hx <= 0 || hy <= 0 || hz <= 0) continue;
      if (m == Matter.glow && k <= parts.length) {
        final wide = math.max(hx, hy);
        if (lights || t.category == ItemCategory.comfort) {
          _lamps.add(
            Lamp(
              at(cx, cy, t.mount == Mount.ceiling ? cz - hz - .01 : cz),
              math.max(.02, wide * .8),
              t.category == ItemCategory.comfort
                  ? .15
                  : (t.mount == Mount.ceiling ? .55 : .28),
              down: t.mount == Mount.ceiling,
              room: room,
            ),
          );
        }
      }
      if (m == Matter.leaf) {
        _leaves(at(cx, cy, cz), hx, hy, hz, color, seed, hz > .5 ? 2600 : 150);
        continue;
      }
      final mat = _mat(m, color, seed: seed & 31, scale: .3);
      final o = p.outline;
      if (o != null) {
        _prism(
          [for (final (x, y) in o) ((x - .5) * f.w, (y - .5) * f.d)],
          p.z0 * h,
          p.z1 * h,
          mat,
          at,
          dir,
        );
      } else if (p.round) {
        _lathe(cx, cy, cz, hx, hy, hz, p.top, mat, at, dir);
      } else {
        final soft = m == Matter.fabric;
        final least = math.min(hx, math.min(hy, hz));
        final most = math.max(hx, math.max(hy, hz));
        _box(
          cx,
          cy,
          cz,
          hx,
          hy,
          hz,
          soft ? math.min(least * .85, .055) : math.min(least * .4, .0035),
          mat,
          at,
          dir,
          top: p.top,
          lift: (p.lift.$1 * h, p.lift.$2 * h),
          puff: soft && least > .03 && p.lift.$1 == 0 && p.lift.$2 == 0
              ? math.min(.022, least * .3)
              : 0,
          plain: most < .05 || (m == Matter.art),
          art: m == Matter.art,
        );
      }
    }
  }

  void _box(
    double cx,
    double cy,
    double cz,
    double hx,
    double hy,
    double hz,
    double r,
    int mat,
    V3 Function(double, double, double) at,
    V3 Function(V3) dir, {
    double top = 1,
    (double, double) lift = (0, 0),
    double puff = 0,
    bool plain = false,
    bool art = false,
  }) {
    final h = [hx, hy, hz];
    // Fil du bois dans le sens de la plus grande dimension.
    final long = hx >= hy && hx >= hz ? 0 : (hy >= hz ? 1 : 2);
    List<double> cuts(double e) {
      if (plain) return [-e, e];
      final out = <double>[];
      final n = puff > 0 ? 3 : 1;
      for (var k = 0; k < n; k++) {
        out.add(-e + r * k / n);
      }
      final mid = puff > 0 ? 6 : 1;
      for (var k = 0; k <= mid; k++) {
        out.add(-e + r + 2 * (e - r) * k / mid);
      }
      for (var k = n - 1; k >= 0; k--) {
        out.add(e - r * k / n);
      }
      return out;
    }

    for (var a = 0; a < 3; a++) {
      final b = (a + 1) % 3, c = (a + 2) % 3;
      final us = cuts(h[b]), vs = cuts(h[c]);
      for (final sign in [-1.0, 1.0]) {
        (V3, V3, (double, double)) vertex(double u, double v) {
          final q = List.filled(3, 0.0);
          q[a] = sign * h[a];
          q[b] = u;
          q[c] = v;
          final n = List.filled(3, 0.0);
          if (plain) {
            n[a] = sign;
          } else {
            var l = 0.0;
            final inner = List.filled(3, 0.0);
            for (var k = 0; k < 3; k++) {
              final m = math.max(0.0, h[k] - r);
              inner[k] = q[k].clamp(-m, m);
              n[k] = q[k] - inner[k];
              l += n[k] * n[k];
            }
            l = math.sqrt(l);
            for (var k = 0; k < 3; k++) {
              n[k] /= l;
              q[k] = inner[k] + n[k] * r;
            }
            if (puff > 0) {
              // Galbe du coussin, plus fort au centre de chaque face.
              final x = u / h[b], y = v / h[c];
              final g = (1 - x * x) * (1 - y * y);
              q[a] += sign * puff * g;
              n[b] += sign * n[a] * puff * 2 * x * (1 - y * y) / h[b];
              n[c] += sign * n[a] * puff * 2 * y * (1 - x * x) / h[c];
            }
          }
          final tz = (q[2] / hz + 1) / 2;
          final k = 1 + (top - 1) * tz;
          final x = q[0] * k, y = q[1] * k;
          final up =
              lift.$1 * (q[0] / hx + 1) / 2 + lift.$2 * (q[1] / hy + 1) / 2;
          final uv = art
              ? ((q[0] / hx + 1) / 2, (q[2] / hz + 1) / 2)
              : b == long
              ? (q[b] + cx * 3.1, q[c] + cy * 1.7)
              : c == long
              ? (q[c] + cz * 2.3, q[b] + cx * 1.3)
              : (q[b] + cx, q[c] + cz);
          return (
            at(cx + x, cy + y, cz + q[2] + up),
            dir(_unit(V3(n[0], n[1], n[2]))),
            uv,
          );
        }

        for (var i = 0; i + 1 < us.length; i++) {
          for (var j = 0; j + 1 < vs.length; j++) {
            final p = [
              vertex(us[i], vs[j]),
              vertex(us[i + 1], vs[j]),
              vertex(us[i + 1], vs[j + 1]),
              vertex(us[i], vs[j + 1]),
            ];
            for (final (x, y, z) in [(0, 1, 2), (0, 2, 3)]) {
              _soup.tri(
                mat,
                p[x].$1,
                p[y].$1,
                p[z].$1,
                p[x].$2,
                p[y].$2,
                p[z].$2,
                p[x].$3,
                p[y].$3,
                p[z].$3,
              );
            }
          }
        }
      }
    }
  }

  void _lathe(
    double cx,
    double cy,
    double cz,
    double rx,
    double ry,
    double hz,
    double top,
    int mat,
    V3 Function(double, double, double) at,
    V3 Function(V3) dir,
  ) {
    final n = math.max(rx, ry) < .03 ? 10 : 36;
    final slant = (1 - top) * math.max(rx, ry) / (2 * hz);
    // Petit congé en haut et en bas.
    final e = math.min(hz * .3, math.min(rx, ry) * .12).clamp(0.0, .012);
    final rings = <(double, double, double, double)>[
      // z, échelle, retrait, inclinaison de la normale
      (-hz, 1, e, -1),
      (-hz + e, 1, 0, slant),
      (hz - e, top, 0, slant),
      (hz, top, e, 1),
    ];
    (V3, V3, (double, double)) v(int ring, int k) {
      final (z, s, inset, tilt) = rings[ring];
      final a = 2 * math.pi * k / n, c = math.cos(a), d = math.sin(a);
      return (
        at(cx + c * (rx * s - inset), cy + d * (ry * s - inset), cz + z),
        dir(_unit(V3(c, d, tilt))),
        (z, a * math.max(rx, ry)),
      );
    }

    for (var r = 0; r < 3; r++) {
      for (var k = 0; k < n; k++) {
        final q = [v(r, k), v(r, k + 1), v(r + 1, k + 1), v(r + 1, k)];
        for (final (x, y, z) in [(0, 1, 2), (0, 2, 3)]) {
          _soup.tri(
            mat,
            q[x].$1,
            q[y].$1,
            q[z].$1,
            q[x].$2,
            q[y].$2,
            q[z].$2,
            q[x].$3,
            q[y].$3,
            q[z].$3,
          );
        }
      }
    }
    for (final (ring, sign) in [(0, -1.0), (3, 1.0)]) {
      final (z, s, inset, _) = rings[ring];
      final m = V3(0, 0, sign), c = at(cx, cy, cz + z);
      for (var k = 0; k < n; k++) {
        final a = v(ring, k).$1, b = v(ring, k + 1).$1;
        (double, double) uv(int k) => (
          (rx * s - inset) * math.cos(2 * math.pi * k / n),
          (ry * s - inset) * math.sin(2 * math.pi * k / n),
        );
        _soup.tri(mat, c, a, b, m, m, m, (0, 0), uv(k), uv(k + 1));
      }
    }
  }

  void _prism(
    List<(double, double)> o,
    double z0,
    double z1,
    int mat,
    V3 Function(double, double, double) at,
    V3 Function(V3) dir,
  ) {
    void quad(List<V3> p) {
      final n = _unit((p[1] - p[0]).cross(p[2] - p[0]));
      _polygon(p, mat, n);
    }

    for (var k = 0; k < o.length; k++) {
      final (ax, ay) = o[k];
      final (bx, by) = o[(k + 1) % o.length];
      quad([at(ax, ay, z0), at(bx, by, z0), at(bx, by, z1), at(ax, ay, z1)]);
    }
    quad([for (final (x, y) in o) at(x, y, z1)]);
    quad([for (final (x, y) in o.reversed) at(x, y, z0)]);
  }

  /// Feuillage : feuilles pliées réparties dans un ellipsoïde.
  void _leaves(
    V3 c,
    double rx,
    double ry,
    double rz,
    int color,
    int seed,
    int count,
  ) {
    final rng = math.Random(seed + 1);
    final size = math.min(rx, rz) > .4 ? .085 : math.min(.11, rx * .55);
    double r() => rng.nextDouble() * 2 - 1;
    final mats = [
      for (var k = 0; k < 4; k++) _mat(Matter.leaf, color, seed: 90 + k),
    ];
    for (var k = 0; k < count; k++) {
      final d = _unit(V3(r(), r(), r()));
      final far = .55 + .45 * math.sqrt(rng.nextDouble());
      final p = V3(
        c.x + d.x * rx * far,
        c.y + d.y * ry * far,
        c.z + d.z * rz * 1.15 * far,
      );
      // La feuille part vers l'extérieur et retombe un peu.
      final out = _unit(d + V3(r() * .6, r() * .6, r() * .4 - .15));
      final side = _unit(out.cross(_unit(V3(r(), r(), 1.2))));
      final up = side.cross(out), l = size * (.7 + .6 * rng.nextDouble());
      final a = p, tip = p + out * l * 1.9 - V3(0, 0, l * .3);
      final m = p + out * l * .9 - up * (l * .08);
      final w = l * .42;
      final b = m + side * w + up * (w * .35);
      final e = m - side * w + up * (w * .35);
      final mat = mats[k & 3];
      void t(V3 x, V3 y, V3 z) {
        final n = _unit((y - x).cross(z - x));
        final q = _unit(n + up * .6);
        final id = (k % 97).toDouble();
        _soup.tri(mat, x, y, z, n, q, n, (id, 0), (id + .4, .5), (id + .8, 0));
      }

      t(a, b, m);
      t(b, tip, m);
      t(a, m, e);
      t(m, tip, e);
    }
  }

  /// Deux pans plissés de chaque côté.
  void _curtains(
    ItemFrame f,
    double h,
    int mat,
    V3 Function(double, double, double) at,
    V3 Function(V3) dir,
  ) {
    const n = 72;
    for (final (x0, x1) in [(-.51, -.27), (.27, .51)]) {
      (V3, V3, (double, double)) v(int k, double z) {
        final t = k / n, a = t * math.pi * 11;
        final amp = f.d * .34 * (.75 + .25 * math.sin(t * 9 + 1));
        final x = (x0 + (x1 - x0) * t) * f.w, w = (x1 - x0) * f.w;
        final slope = amp * math.cos(a) * math.pi * 11 / w;
        final fall = 1 + .15 * (1 - z / h);
        return (
          at(x, amp * math.sin(a) * fall, z),
          dir(_unit(V3(slope, -1, 0))),
          (x * 3, z),
        );
      }

      for (var k = 0; k < n; k++) {
        final q = [v(k, 0), v(k + 1, 0), v(k + 1, h * .985), v(k, h * .985)];
        for (final (x, y, z) in [(0, 1, 2), (0, 2, 3)]) {
          _soup.tri(
            mat,
            q[x].$1,
            q[y].$1,
            q[z].$1,
            q[x].$2,
            q[y].$2,
            q[z].$2,
            q[x].$3,
            q[y].$3,
            q[z].$3,
          );
        }
      }
    }
  }
}

const _soft = {
  'sofa',
  'loveseat',
  'sectional',
  'armchair',
  'bed_queen',
  'bed_king',
  'bed_double',
  'bed_single',
  'dining_chair',
  'office_chair',
  'curtains',
  'chaise',
  'ottoman',
  'beanbag',
  'cushions',
  'outdoor_sofa',
  'bed_bench',
  'towel_stack',
  'lounger',
  'ironing_board',
  'tapestry',
  'pet_bed',
  'umbrella',
};

/// Matière d'une partie d'objet, déduite du modèle et de sa couleur.
Matter matterOf(ItemType t, ItemPart p) {
  final c = p.color ?? t.color;
  if (c >>> 24 < 255) return Matter.glass;
  if (p.color == null) {
    if (_soft.contains(t.id)) return Matter.fabric;
    if (t.id.startsWith('rug')) return Matter.carpet;
    if (isStairs(t.id) && t.id != 'stairs_spiral') return Matter.wood;
  }
  switch (c) {
    case 0xFFA9764A || 0xFFD2AC78 || 0xFF8A5F41:
      return Matter.wood;
    case 0xFFBFC6CC || 0xFF8E979E || 0xFFC9A24B:
      return Matter.metal;
    case 0xFFCFE3EC:
      return Matter.mirror;
    case 0xFFFDFDFD:
      return Matter.ceramic;
    case 0xFFDAD6CE:
      return Matter.stone;
    case 0xFF9FD0E2:
      return Matter.water;
    case 0xFFF1ECE2:
      return t.id.startsWith('rug') ? Matter.carpet : Matter.fabric;
    case 0xFFFFE9B0 || 0xFFFF9A3C:
      return Matter.glow;
    case 0xFF5E8F57 || 0xFF6FA367 || 0xFF82B577 || 0xFFE08A9B:
      return p.round ? Matter.leaf : Matter.lacquer;
    case 0xFF2F3E4C || 0xFF3D5872:
      return Matter.screen;
    case 0xFFD8D3CA:
      return Matter.stucco;
  }
  if (_soft.contains(t.id) && c == 0xFFF7F7F5) return Matter.fabric;
  if (t.id == 'vase') return Matter.ceramic;
  return Matter.lacquer;
}
