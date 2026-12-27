import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'light_cache.dart';
import 'mesh.dart';

/// Matières du rendu réaliste. Procédurales : aucune image embarquée.
enum Matter {
  paint,
  lacquer,
  wood,
  fabric,
  carpet,
  metal,
  ceramic,
  stone,
  glass,
  glow,
  leaf,
  planks,
  tiles,
  herringbone,
  concrete,
  bricks,
  blocks,
  laps,
  boards,
  shingles,
  seams,
  grass,
  mirror,
  screen,
  art,
  water,
  stucco,

  /// Tissu d'abat-jour : la lumière le traverse quand la lampe est allumée.
  shade,
}

double _linear(int v) {
  final c = v / 255;
  return c <= .04045 ? c / 12.92 : math.pow((c + .055) / 1.055, 2.4).toDouble();
}

@immutable
class Surface {
  Surface(this.matter, int argb, {this.scale = .2, this.seed = 0})
    : r = _linear(argb >> 16 & 255),
      g = _linear(argb >> 8 & 255),
      b = _linear(argb & 255);
  final Matter matter;

  /// Réflectance linéaire.
  final double r, g, b;

  /// Trame en mètres, pour les matières répétées.
  final double scale;
  final int seed;
}

/// Lampe : sphère de rayon [radius]; [down] : éclaire surtout vers le bas.
@immutable
class Lamp {
  const Lamp(
    this.at,
    this.radius,
    this.power, {
    this.down = false,
    this.room = -1,
  });
  final V3 at;
  final double radius, power;
  final bool down;
  final int room;
}

/// Baie vitrée par laquelle entre la lumière du ciel.
@immutable
class Portal {
  const Portal(this.origin, this.across, this.height, this.normal, this.room);
  final V3 origin, across, normal;
  final double height;
  final int room;
  double get area => across.length * height;
}

enum Mood { day, evening, night }

/// Triangles en construction.
class Soup {
  final p = <double>[], n = <double>[], uv = <double>[];
  final m = <int>[];
  final surfaces = <Surface>[];

  /// Mur porteur de chaque triangle : rang dans [names], 0 = aucun.
  final hosts = <int>[];
  final names = <String>[];
  int _host = 0;

  /// Vrai pour les murs, planchers et plafonds; faux pour les objets.
  bool shell = true;
  final shells = <bool>[];

  /// Vrai pour une face noyée dans la construction (bout ou dessus de mur),
  /// que la vue ne montre que si ce qui la couvre est escamoté.
  bool inner = false;
  final inners = <bool>[];

  /// Rattache les prochains triangles au mur [id], qu'une vue peut escamoter.
  void attach(String? id) {
    if (id == null) {
      _host = 0;
      return;
    }
    if (!names.contains(id)) names.add(id);
    _host = names.indexOf(id) + 1;
  }

  int surface(Surface s) {
    surfaces.add(s);
    return surfaces.length - 1;
  }

  void tri(
    int mat,
    V3 a,
    V3 b,
    V3 c,
    V3 na,
    V3 nb,
    V3 nc,
    (double, double) ua,
    (double, double) ub,
    (double, double) uc,
  ) {
    for (final v in [a, b, c]) {
      p
        ..add(v.x)
        ..add(v.y)
        ..add(v.z);
    }
    for (final v in [na, nb, nc]) {
      n
        ..add(v.x)
        ..add(v.y)
        ..add(v.z);
    }
    for (final (u, v) in [ua, ub, uc]) {
      uv
        ..add(u)
        ..add(v);
    }
    m.add(mat);
    hosts.add(_host);
    shells.add(shell);
    inners.add(inner);
  }
}

/// Scène prête à calculer : triangles, arbre de volumes, lumières.
class TraceScene {
  TraceScene(
    Soup s, {
    this.lamps = const [],
    this.portals = const [],
    this.rooms = const [],
    this.closed = false,
    this.mood = Mood.day,
    this.heights = const [],
    this.boxes = const [],
  }) : surfaces = s.surfaces,
       names = s.names {
    _build(s);
  }

  final List<Surface> surfaces;
  final List<Lamp> lamps;
  final List<Portal> portals;

  /// Contours intérieurs (x, y alternés), pour savoir où l'on se trouve.
  final List<Float64List> rooms;

  /// Vrai si des plafonds ferment les pièces.
  final bool closed;
  final Mood mood;

  /// Bas et haut de chaque pièce; vide = au sol, sur 3 m.
  final List<(double, double)> heights;

  /// Encombrement des objets, pour affiner la lumière à leur contact :
  /// centre (2), axe (2), demi-côtés (2), bas et haut.
  final List<Float64List> boxes;

  /// 1 pour les murs, planchers et plafonds, 0 pour les objets.
  late final Uint8List shells, inners;

  /// Par triangle : sommet (3), arêtes (6), puis normales (9) et trame (6).
  late final Float64List tri, normals, uvs;
  late final Int32List mats, hosts;

  /// Murs qu'une vue peut escamoter.
  final List<String> names;

  /// Par nœud : boîte (6); enfant gauche ou premier triangle, et nombre.
  late final Float64List nodes;
  late final Int32List first, count;

  int get triangles => mats.length;

  /// Pièce qui contient un point, ou -1.
  int roomAt(double x, double y, double z) {
    for (var r = 0; r < rooms.length; r++) {
      final (low, high) = heights.elementAtOrNull(r) ?? (0.0, 3.0);
      if (z > high || z < low - .02) continue;
      final p = rooms[r], n = p.length;
      var odd = false;
      for (var i = 0, j = n - 2; i < n; j = i, i += 2) {
        if ((p[i + 1] > y) != (p[j + 1] > y) &&
            x < (p[j] - p[i]) * (y - p[i + 1]) / (p[j + 1] - p[i + 1]) + p[i]) {
          odd = !odd;
        }
      }
      if (odd) return r;
    }
    return -1;
  }

  void _build(Soup s) {
    final n = s.m.length;
    final cen = Float64List(n * 3), lo = Float64List(n * 3);
    final hi = Float64List(n * 3);
    for (var i = 0; i < n; i++) {
      for (var a = 0; a < 3; a++) {
        final x = s.p[i * 9 + a],
            y = s.p[i * 9 + 3 + a],
            z = s.p[i * 9 + 6 + a];
        lo[i * 3 + a] = math.min(x, math.min(y, z));
        hi[i * 3 + a] = math.max(x, math.max(y, z));
        cen[i * 3 + a] = (lo[i * 3 + a] + hi[i * 3 + a]) / 2;
      }
    }
    final order = Int32List(n);
    for (var i = 0; i < n; i++) {
      order[i] = i;
    }
    final box = <double>[], fst = <int>[], cnt = <int>[];
    int node(int from, int to) {
      final id = fst.length;
      final b = [1e30, 1e30, 1e30, -1e30, -1e30, -1e30];
      for (var k = from; k < to; k++) {
        final i = order[k] * 3;
        for (var a = 0; a < 3; a++) {
          if (lo[i + a] < b[a]) b[a] = lo[i + a];
          if (hi[i + a] > b[a + 3]) b[a + 3] = hi[i + a];
        }
      }
      box.addAll(b);
      fst.add(from);
      cnt.add(to - from);
      return id;
    }

    if (n > 0) {
      const bins = 12;
      final work = [node(0, n)];
      final bc = Int32List(bins), bl = Float64List(bins * 3);
      final bh = Float64List(bins * 3), right = Float64List(bins);
      double half(Float64List l, Float64List h) {
        final x = h[0] - l[0], y = h[1] - l[1], z = h[2] - l[2];
        return x * y + y * z + z * x;
      }

      while (work.isNotEmpty) {
        final id = work.removeLast(), from = fst[id], size = cnt[id];
        if (size <= 3) continue;
        final to = from + size;
        var best = 1e30, axis = -1, cut = 0, c0 = 0.0, ck = 0.0;
        for (var a = 0; a < 3; a++) {
          var l = 1e30, h = -1e30;
          for (var k = from; k < to; k++) {
            final v = cen[order[k] * 3 + a];
            if (v < l) l = v;
            if (v > h) h = v;
          }
          if (h - l < 1e-9) continue;
          final k0 = bins * .9999 / (h - l);
          bc.fillRange(0, bins, 0);
          bl.fillRange(0, bins * 3, 1e30);
          bh.fillRange(0, bins * 3, -1e30);
          for (var k = from; k < to; k++) {
            final i = order[k] * 3, q = ((cen[i + a] - l) * k0).toInt();
            bc[q]++;
            for (var x = 0; x < 3; x++) {
              if (lo[i + x] < bl[q * 3 + x]) bl[q * 3 + x] = lo[i + x];
              if (hi[i + x] > bh[q * 3 + x]) bh[q * 3 + x] = hi[i + x];
            }
          }
          final al = Float64List(3)..fillRange(0, 3, 1e30);
          final ah = Float64List(3)..fillRange(0, 3, -1e30);
          var c = 0;
          for (var q = bins - 1; q > 0; q--) {
            c += bc[q];
            for (var x = 0; x < 3; x++) {
              if (bl[q * 3 + x] < al[x]) al[x] = bl[q * 3 + x];
              if (bh[q * 3 + x] > ah[x]) ah[x] = bh[q * 3 + x];
            }
            right[q] = c == 0 ? 1e30 : half(al, ah) * c;
          }
          al.fillRange(0, 3, 1e30);
          ah.fillRange(0, 3, -1e30);
          c = 0;
          for (var q = 0; q < bins - 1; q++) {
            c += bc[q];
            for (var x = 0; x < 3; x++) {
              if (bl[q * 3 + x] < al[x]) al[x] = bl[q * 3 + x];
              if (bh[q * 3 + x] > ah[x]) ah[x] = bh[q * 3 + x];
            }
            if (c == 0 || right[q + 1] >= 1e30) continue;
            final cost = half(al, ah) * c + right[q + 1];
            if (cost < best) (best, axis, cut, c0, ck) = (cost, a, q, l, k0);
          }
        }
        var mid = from;
        if (axis >= 0) {
          for (var k = from; k < to; k++) {
            final i = order[k];
            if (((cen[i * 3 + axis] - c0) * ck).toInt() <= cut) {
              order[k] = order[mid];
              order[mid++] = i;
            }
          }
        }
        if (mid == from || mid == to) mid = (from + to) >> 1;
        final l = node(from, mid);
        final r = node(mid, to);
        assert(r == l + 1);
        fst[id] = l;
        cnt[id] = 0;
        work
          ..add(l)
          ..add(r);
      }
    }
    nodes = Float64List.fromList(box);
    first = Int32List.fromList(fst);
    count = Int32List.fromList(cnt);
    tri = Float64List(n * 9);
    normals = Float64List(n * 9);
    uvs = Float64List(n * 6);
    mats = Int32List(n);
    hosts = Int32List(n);
    shells = Uint8List(n);
    inners = Uint8List(n);
    for (var k = 0; k < n; k++) {
      final i = order[k];
      for (var a = 0; a < 3; a++) {
        final o = s.p[i * 9 + a];
        tri[k * 9 + a] = o;
        tri[k * 9 + 3 + a] = s.p[i * 9 + 3 + a] - o;
        tri[k * 9 + 6 + a] = s.p[i * 9 + 6 + a] - o;
      }
      for (var a = 0; a < 9; a++) {
        normals[k * 9 + a] = s.n[i * 9 + a];
      }
      for (var a = 0; a < 6; a++) {
        uvs[k * 6 + a] = s.uv[i * 6 + a];
      }
      mats[k] = s.m[i];
      hosts[k] = s.hosts[i];
      shells[k] = s.shells[i] ? 1 : 0;
      inners[k] = s.inners[i] ? 1 : 0;
    }
  }
}

/// Point de vue : [right], [up] et [ahead] sont unitaires; [focal] est en
/// largeurs d'image.
@immutable
class TraceView {
  const TraceView(this.eye, this.right, this.up, this.ahead, this.focal);
  final V3 eye, right, up, ahead;
  final double focal;
}

/// Lumière accumulée, additionnable d'un processus à l'autre.
class TraceFrame {
  TraceFrame(this.width, this.height)
    : light = Float32List(width * height * 3),
      albedo = Float32List(width * height * 3),
      normal = Float32List(width * height * 3),
      depth = Float32List(width * height);
  final int width, height;
  final Float32List light, albedo, normal, depth;
  int samples = 0;

  void add(TraceFrame o) {
    void sum(Float32List a, Float32List b) {
      for (var i = 0; i < a.length; i++) {
        a[i] += b[i];
      }
    }

    sum(light, o.light);
    sum(albedo, o.albedo);
    sum(normal, o.normal);
    sum(depth, o.depth);
    samples += o.samples;
  }
}

/// Lancer de chemins : chaque passe ajoute un échantillon par pixel.
class Tracer {
  /// [hidden] : murs retirés de l'image, sans reconstruire la scène.
  Tracer(
    this.scene,
    this.view,
    int width,
    int height, {
    Set<String> hidden = const {},
  }) : frame = TraceFrame(width, height) {
    for (var i = 0; i < scene.names.length; i++) {
      if (hidden.contains(scene.names[i])) {
        (_mask ??= Uint8List(scene.names.length + 1))[i + 1] = 1;
      }
    }
    final (e, h) = switch (scene.mood) {
      Mood.day => (3.0, .82),
      Mood.evening => (1.3, .2),
      Mood.night => (0.0, .6),
    };
    _sun = e;
    final c = math.sqrt(1 - h * h);
    _sx = -.62 * c;
    _sy = -.785 * c;
    _sz = h;
    if (_sun > 0 && scene.closed) _patches();
  }

  /// Taches de soleil dans les pièces : point, normale, puissance (rgb) et
  /// pièce. Elles éclairent le reste de la pièce comme des lampes; les
  /// trouver au hasard des rebonds donnerait une image tachetée.
  final _spots = <(V3, V3, V3, int)>[];

  void _patches() {
    const side = 10;
    final warm = scene.mood == Mood.evening;
    for (final w in scene.portals) {
      final face = (w.normal.x * _sx + w.normal.y * _sy).abs();
      final flux = _sun * w.area * face / (side * side);
      for (var i = 0; i < side * side; i++) {
        final a = (i % side + .5) / side, b = (i ~/ side + .5) / side;
        final x = w.origin.x + w.across.x * a;
        final y = w.origin.y + w.across.y * a;
        final z = w.origin.z + w.height * b;
        // Le soleil doit atteindre la baie, puis entrer.
        if (_cast(x, y, z, _sx, _sy, _sz, 1e9, any: true)) continue;
        var ox = x, oy = y, oz = z;
        for (var step = 0; step < 6; step++) {
          if (!_cast(ox, oy, oz, -_sx, -_sy, -_sz, 1e9)) break;
          final k = _hit * 9, m = scene.surfaces[scene.mats[_hit]];
          ox -= _sx * (_t + 1e-4);
          oy -= _sy * (_t + 1e-4);
          oz -= _sz * (_t + 1e-4);
          if (m.matter == Matter.glass) continue;
          final e = scene.tri;
          var n = V3(
            e[k + 3],
            e[k + 4],
            e[k + 5],
          ).cross(V3(e[k + 6], e[k + 7], e[k + 8]));
          n = n * (1 / math.max(1e-20, n.length));
          if (n.x * _sx + n.y * _sy + n.z * _sz < 0) n = n * -1;
          final at = V3(ox + _sx * 2e-4, oy + _sy * 2e-4, oz + _sz * 2e-4);
          final room = _roomAt(at.x, at.y, at.z);
          if (room < 0) break;
          _spots.add((
            at,
            n,
            V3(
              flux * m.r,
              flux * m.g * (warm ? .62 : .94),
              flux * m.b * (warm ? .3 : .84),
            ),
            room,
          ));
          break;
        }
      }
    }
  }

  final TraceScene scene;
  final TraceView view;
  TraceFrame frame;
  Uint8List? _mask;

  late final double _sun;
  late final double _sx, _sy, _sz;

  /// Force du soleil et direction vers lui.
  (double, V3) get sun => (_sun, V3(_sx, _sy, _sz));

  // ---------------------------------------------------------------- Hasard
  int _seed = 1;
  double _rand() {
    var x = _seed;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _seed = x;
    return x / 4294967296.0;
  }

  double _ux = 0, _uy = 0, _uz = 0;

  /// Direction uniforme, par rejet : bien plus rapide que sinus et cosinus.
  void _ball() {
    while (true) {
      final x = 2 * _rand() - 1, y = 2 * _rand() - 1, z = 2 * _rand() - 1;
      final l = x * x + y * y + z * z;
      if (l > 1 || l < 1e-6) continue;
      final k = 1 / math.sqrt(l);
      _ux = x * k;
      _uy = y * k;
      _uz = z * k;
      return;
    }
  }

  // ------------------------------------------------------------ Intersection
  double _t = 0, _bu = 0, _bv = 0;
  int _hit = -1;
  final _stack = Int32List(96);

  /// Entrée d'un rayon dans une boîte, au-delà de 1e30 s'il la manque.
  @pragma('vm:prefer-inline')
  double _enter(
    Float64List box,
    int b,
    double ox,
    double oy,
    double oz,
    double ix,
    double iy,
    double iz,
  ) {
    double lo, hi;
    if (ix >= 0) {
      lo = (box[b] - ox) * ix;
      hi = (box[b + 3] - ox) * ix;
    } else {
      lo = (box[b + 3] - ox) * ix;
      hi = (box[b] - ox) * ix;
    }
    final double y0, y1;
    if (iy >= 0) {
      y0 = (box[b + 1] - oy) * iy;
      y1 = (box[b + 4] - oy) * iy;
    } else {
      y0 = (box[b + 4] - oy) * iy;
      y1 = (box[b + 1] - oy) * iy;
    }
    if (y0 > lo) lo = y0;
    if (y1 < hi) hi = y1;
    if (lo > hi) return 1e31;
    final double z0, z1;
    if (iz >= 0) {
      z0 = (box[b + 2] - oz) * iz;
      z1 = (box[b + 5] - oz) * iz;
    } else {
      z0 = (box[b + 5] - oz) * iz;
      z1 = (box[b + 2] - oz) * iz;
    }
    if (z0 > lo) lo = z0;
    if (z1 < hi) hi = z1;
    return hi >= lo && hi >= 0 && lo < _t ? lo : 1e31;
  }

  /// Triangle le plus proche; avec [any], s'arrête au premier obstacle opaque.
  bool _cast(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
    double far, {
    bool any = false,
  }) {
    final s = scene, box = s.nodes, tri = s.tri;
    final mask = _mask, hosts = s.hosts;
    _t = far;
    _hit = -1;
    if (s.count.isEmpty) return false;
    final ix = 1 / (dx.abs() < 1e-12 ? 1e-12 : dx);
    final iy = 1 / (dy.abs() < 1e-12 ? 1e-12 : dy);
    final iz = 1 / (dz.abs() < 1e-12 ? 1e-12 : dz);
    if (_enter(box, 0, ox, oy, oz, ix, iy, iz) > 1e30) return false;
    var top = 0, node = 0;
    while (true) {
      final c = s.count[node];
      if (c > 0) {
        final f = s.first[node];
        for (var k = f; k < f + c; k++) {
          final i = k * 9;
          final ax = tri[i + 3], ay = tri[i + 4], az = tri[i + 5];
          final bx = tri[i + 6], by = tri[i + 7], bz = tri[i + 8];
          final px = dy * bz - dz * by, py = dz * bx - dx * bz;
          final pz = dx * by - dy * bx;
          final det = ax * px + ay * py + az * pz;
          if (det.abs() < 1e-14) continue;
          final inv = 1 / det;
          final tx = ox - tri[i], ty = oy - tri[i + 1], tz = oz - tri[i + 2];
          final u = (tx * px + ty * py + tz * pz) * inv;
          if (u < 0 || u > 1) continue;
          final qx = ty * az - tz * ay, qy = tz * ax - tx * az;
          final qz = tx * ay - ty * ax;
          final v = (dx * qx + dy * qy + dz * qz) * inv;
          if (v < 0 || u + v > 1) continue;
          final t = (bx * qx + by * qy + bz * qz) * inv;
          if (t < 1e-5 || t >= _t) continue;
          if (mask != null && mask[hosts[k]] != 0) continue;
          if (any) {
            final m = s.surfaces[s.mats[k]].matter;
            if (m == Matter.glass || m == Matter.glow || m == Matter.shade) {
              continue;
            }
            return true;
          }
          _t = t;
          _hit = k;
          _bu = u;
          _bv = v;
        }
      } else {
        final l = s.first[node];
        final a = _enter(box, l * 6, ox, oy, oz, ix, iy, iz);
        final b = _enter(box, l * 6 + 6, ox, oy, oz, ix, iy, iz);
        if (a < 1e30 || b < 1e30) {
          if (a <= b) {
            if (b < 1e30) _stack[top++] = l + 1;
            node = l;
          } else {
            if (a < 1e30) _stack[top++] = l;
            node = l + 1;
          }
          continue;
        }
      }
      if (top == 0) break;
      node = _stack[--top];
    }
    return _hit >= 0;
  }

  // -------------------------------------------------------------------- Ciel
  double _kr = 0, _kg = 0, _kb = 0;

  void _sky(double x, double y, double z, bool detail) {
    if (scene.mood == Mood.night) {
      final k = z > 0 ? .012 : .004;
      _kr = k * .5;
      _kg = k * .7;
      _kb = k * 1.4;
      return;
    }
    final evening = scene.mood == Mood.evening;
    if (z < 0) {
      final k = evening ? .1 : .3;
      _kr = .5 * k;
      _kg = .48 * k;
      _kb = .42 * k;
      return;
    }
    final h = (1 - z) * (1 - z) * (1 - z) * (1 - z);
    if (evening) {
      final s = math.max(0, x * _sx + y * _sy + z * _sz);
      final g = s * s * s;
      _kr = .16 + .75 * h + .7 * g * h;
      _kg = .2 + .4 * h + .25 * g * h;
      _kb = .42 + .22 * h;
    } else {
      _kr = .38 + .56 * h;
      _kg = .54 + .42 * h;
      _kb = .86 + .14 * h;
    }
    if (detail && z < .11) {
      // Lisière d'arbres au loin, voilée par la distance.
      final l = 1 / math.sqrt(x * x + y * y), a = x * l, b = y * l;
      final top =
          .012 +
          .055 * _fbm(a * 5 + 3, b * 5 + 7, 3) +
          .02 * _fbm(a * 60, b * 60, 3);
      if (z < top) {
        final k = (evening ? .28 : .8) * (.8 + .4 * _noise(a * 90, z * 160));
        _kr = .16 * k + .07 * _kr;
        _kg = .22 * k + .08 * _kg;
        _kb = .15 * k + .1 * _kb;
        return;
      }
    }
    if (detail && z > .02) {
      final u = x / (z + .12) * 1.6, v = y / (z + .12) * 1.6;
      final c = _fbm(u, v, 5);
      final a = ((c - .5) * 3.4).clamp(0.0, 1.0) * math.min(1, z * 6);
      final l = evening ? .75 : 1.35;
      _kr += (l * (evening ? 1.1 : 1) - _kr) * a * .8;
      _kg += (l * (evening ? .75 : 1) - _kg) * a * .8;
      _kb += (l * (evening ? .7 : 1.02) - _kb) * a * .8;
    }
  }

  // ----------------------------------------------------------------- Matière
  static double _hash(int x, int y) {
    var h = (x * 374761393 + y * 668265263) & 0x7FFFFFFF;
    h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF;
    return ((h ^ (h >> 16)) & 0xFFFFFF) / 16777216.0;
  }

  static double _noise(double x, double y) {
    var i = x.toInt(), j = y.toInt();
    if (x < i) i--;
    if (y < j) j--;
    var u = x - i, v = y - j;
    u = u * u * (3 - 2 * u);
    v = v * v * (3 - 2 * v);
    final a = _hash(i, j), b = _hash(i + 1, j);
    final c = _hash(i, j + 1), d = _hash(i + 1, j + 1);
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
  }

  static double _fbm(double x, double y, int n) {
    var s = 0.0, a = .5, t = 0.0;
    for (var i = 0; i < n; i++) {
      s += a * _noise(x, y);
      t += a;
      a *= .5;
      x = x * 2.03 + 17.1;
      y = y * 2.01 + 9.7;
    }
    return s / t;
  }

  double _r = 0, _g = 0, _b = 0; // réflectance
  double _rough = .5, _coat = 0, _height = 0;

  void _tone(double k) {
    _r *= k;
    _g *= k;
    _b *= k;
  }

  void _grain(double u, double v, int seed, double strong) {
    // Cernes serrés d'un côté, étirés dans le sens du fil; fibres et pores.
    final w = _fbm(u * .9 + seed * 7.3, v * 6 + seed * 3.1, 3);
    final t = _part(v * 30 + w * 6 + seed);
    final ring = t < .82 ? t / .82 * t / .82 : (1 - t) / .18;
    final fine = _noise(u * 9 + seed, v * 420);
    final pore = ((_noise(u * 26, v * 900 + seed) - .66) * 5).clamp(0.0, 1.0);
    final k =
        1 -
        strong *
            (.2 * ring * (.35 + w) +
                .16 * (fine - .5) +
                .16 * pore +
                .2 * (w - .45));
    _r *= k;
    _g *= k * (1 - .05 * strong * ring);
    _b *= k * (1 - .1 * strong * ring);
    _height += (fine - .5) * .00006 * strong;
  }

  /// Évalue la matière au point (u, v); relief dans [_height].
  void _matter(Surface s, double u, double v) {
    _r = s.r;
    _g = s.g;
    _b = s.b;
    _height = 0;
    _rough = .5;
    _coat = 1;
    final seed = s.seed;
    switch (s.matter) {
      case Matter.paint:
        _rough = .55;
        _coat = .35;
        _height = _fbm(u * 260, v * 260, 2) * .00009;
      case Matter.stucco:
        _coat = .1;
        _height = _fbm(u * 60, v * 60, 3) * .0022;
        _tone(.94 + .1 * _noise(u * 3, v * 3));
      case Matter.lacquer:
        _rough = .22;
        _height = _noise(u * 120, v * 120) * .00002;
      case Matter.wood:
        _rough = .3;
        _coat = .8;
        _grain(u, v, seed, 1);
      case Matter.fabric || Matter.shade:
        _coat = 0;
        // Fils de chaîne et de trame, un peu irréguliers.
        final a = _noise(u * 90 + seed, v * 760);
        final c = _noise(u * 760, v * 90 + seed), b = _fbm(u * 9, v * 9, 2);
        final weave = math.sin(u * 1900) * math.sin(v * 1900);
        _tone(.82 + .16 * a + .16 * c + .06 * b + .07 * weave);
        _height = (a + c) * .00022 + weave * .00012;
      case Matter.carpet:
        _coat = 0;
        final a = _fbm(u * 170, v * 170, 2), b = _fbm(u * 4, v * 4, 3);
        _tone(.6 + .5 * a + .2 * b);
        _height = a * .004;
      case Matter.metal:
        _rough = .2;
        _height = _noise(u * 3, v * 900) * .00001;
      case Matter.mirror:
        _rough = 0;
      case Matter.ceramic:
        _rough = .05;
      case Matter.water:
        _rough = .02;
        _height = _fbm(u * 5, v * 5, 3) * .006;
      case Matter.stone:
        _rough = .12;
        final a = _fbm(u * 3 + seed, v * 3, 5);
        final vein = (1 - (2 * _fbm(u * 1.7 + 4, v * 1.7 + seed, 4) - 1).abs());
        _tone(.88 + .16 * a - .26 * math.pow(vein, 14).toDouble());
        _tone(.96 + .08 * _hash((u * 500).floor(), (v * 500).floor()));
      case Matter.concrete:
        _rough = .4;
        _coat = .5;
        final a = _fbm(u * 1.5, v * 1.5, 5), b = _noise(u * 90, v * 90);
        _tone(.76 + .4 * a + .06 * b);
        _height = b * .0002;
      case Matter.planks || Matter.boards:
        final w = s.matter == Matter.planks ? .14 : s.scale;
        // Une lame court selon u; les planches murales sont verticales.
        final (a, c) = s.matter == Matter.planks ? (u, v) : (v, u);
        final row = (c / w).floor();
        const l = 1.8;
        final shift = a + _hash(row, 7 + seed) * l;
        final col = (shift / l).floor();
        final k = row * 31 + col;
        _grain(a + _hash(k, 3) * 9, c - row * w + _hash(k, 5), k & 63, .9);
        _tone(.82 + .3 * _hash(k, 11));
        final e = math.min(c - row * w, (row + 1) * w - c);
        final f = s.matter == Matter.planks
            ? math.min(shift - col * l, (col + 1) * l - shift)
            : 1.0;
        final gap = math.min(e, f);
        final deep = s.matter == Matter.planks ? .0016 : .004;
        if (gap < deep) {
          _tone(.3 + .5 * gap / deep);
          _height -= (deep - gap) * .5;
        }
        _rough = s.matter == Matter.planks ? .27 : .6;
        _coat = s.matter == Matter.planks ? .9 : .3;
      case Matter.herringbone:
        // Chevrons : bandes de 45 cm, lames de 9 cm à 45°.
        const band = .42, w = .13;
        final col = (u / band).floor();
        final x = u - col * band;
        final a = col.isEven ? v + x : v - x + band;
        final row = (a / w).floor();
        final k = row * 17 + col;
        final along = col.isEven ? x - v : x + v;
        _grain(along * .7 + _hash(k, 3) * 5, a - row * w + k, k & 63, .9);
        _tone(.8 + .32 * _hash(k, 11));
        final gap = math.min(
          math.min(a - row * w, (row + 1) * w - a) * .7,
          math.min(x, band - x),
        );
        if (gap < .0014) _tone(.45);
        _rough = .27;
      case Matter.tiles:
        final w = s.scale;
        final i = (u / w).floor(), j = (v / w).floor();
        final e = math.min(
          math.min(u - i * w, (i + 1) * w - u),
          math.min(v - j * w, (j + 1) * w - v),
        );
        if (e < .0018) {
          _r = _g = _b = .42;
          _rough = .8;
          _coat = 0;
          _height = -.0012;
        } else {
          _tone(.9 + .08 * _hash(i, j) + .1 * _fbm(u * 5 + i * 3, v * 5, 4));
          _rough = .1;
          _height = -math.max(0, .005 - e) * .25;
        }
      case Matter.bricks || Matter.blocks:
        final block = s.matter == Matter.blocks;
        final h = block ? .19 : .067, l = block ? .42 : .21;
        final row = (v / h).floor();
        final sh =
            u + (row.isOdd ? l / 2 : 0) + (block ? _hash(row, 2) * l : 0);
        final col = (sh / l).floor();
        final e = math.min(
          math.min(v - row * h, (row + 1) * h - v),
          math.min(sh - col * l, (col + 1) * l - sh),
        );
        _coat = .1;
        _rough = .8;
        final n = _fbm(u * 45, v * 45, 3);
        if (e < .005) {
          _r = _g = _b = .4 + .1 * n;
          _height = -.006;
        } else {
          _tone(.68 + .42 * _hash(row, col) + .3 * (n - .5));
          _height = n * .002 - math.max(0, .009 - e) * .3;
        }
      case Matter.laps:
        final w = s.scale, f = v / w - (v / w).floor();
        _rough = .5;
        _coat = .4;
        _height = f * -.012;
        if (f > .94) _tone(.42);
        _tone(.96 + .08 * _fbm(u * 2, v * 60, 2));
      case Matter.shingles:
        final h = s.scale, row = (v / h).floor(), l = h * 1.6;
        final sh = u + _hash(row, 5) * l, col = (sh / l).floor();
        final f = v / h - row, g = (sh - col * l) / l;
        _coat = .05;
        _rough = .9;
        _tone(
          .68 + .5 * _hash(row, col) + .3 * (_noise(u * 300, v * 300) - .5),
        );
        if (f < .07 || g < .03) _tone(.45);
        _height = -f * .008;
      case Matter.seams:
        final w = s.scale, f = (u / w - (u / w).floor()) * w;
        _rough = .3;
        _coat = 2;
        if (f < .03) {
          _tone(f < .015 ? 1.25 : .55);
          _height = .015;
        }
      case Matter.grass:
        _coat = 0;
        final a = _fbm(u * .35, v * .35, 4), b = _noise(u * 70, v * 70);
        _r = .05 + .045 * a + .03 * b;
        _g = .072 + .04 * a + .038 * b;
        _b = .026 + .01 * a + .018 * b;
        _height = b * .02;
      case Matter.leaf:
        _coat = .5;
        _rough = .35;
        final id = u.floor(), t = u - id;
        // Nervures claires et teinte propre à chaque feuille.
        final vein =
            math.max(0.0, 1 - v.abs() * 14) +
            .35 * math.max(0.0, math.sin((t * 9 - v.abs() * 1.6) * 6.28) - .8);
        _tone(.78 + .4 * _hash(seed, id) + .35 * vein);
      case Matter.screen:
        _rough = .06;
        _tone(.12);
      case Matter.art:
        _coat = .1;
        _painting(u, v, seed);
      case Matter.glass || Matter.glow:
        break;
    }
  }

  /// Toile abstraite : collines superposées et un disque.
  void _painting(double u, double v, int seed) {
    const hues = [
      (.76, .24, .1),
      (.86, .52, .18),
      (.12, .27, .33),
      (.05, .12, .2),
      (.62, .42, .3),
      (.3, .4, .28),
    ];
    var (r, g, b) = (.86, .78, .66);
    final cx = .3 + .4 * _hash(seed, 1), d = u - cx, e = v - .7;
    if (d * d + e * e < .012) (r, g, b) = hues[seed % 2];
    for (var i = 0; i < 4; i++) {
      final h =
          .62 -
          i * .15 +
          .22 * (_fbm(u * (1.6 + i) + seed + i * 9, i * 5.0, 2) - .5);
      if (v < h) (r, g, b) = hues[(seed + i * 2 + 1) % hues.length];
    }
    final k = .85 + .3 * _fbm(u * 40, v * 9, 3);
    _r = r * k;
    _g = g * k;
    _b = b * k;
    _height = _noise(u * 60, v * 14) * .0006;
  }

  // ----------------------------------------------------------------- Chemins
  int _roomAt(double x, double y, double z) => scene.roomAt(x, y, z);

  /// Pièce que regarde une surface; une porte ou un cadre est dans l'épaisseur
  /// du mur, la pièce est un peu plus loin.
  int _roomBefore(V3 p, V3 n) {
    if (scene.rooms.isEmpty) return -1;
    for (final d in const [0.0, .07, .16]) {
      final r = _roomAt(p.x + n.x * d, p.y + n.y * d, p.z + n.z * d);
      if (r >= 0 || !scene.closed) return r;
    }
    return -1;
  }

  double _lr = 0, _lg = 0, _lb = 0;

  /// Vrai si le soleil peut entrer par une baie jusqu'à ce point : évite la
  /// plupart des rayons d'ombre à l'intérieur.
  bool _sunlit(double x, double y, double z, double jx, double jy) {
    for (final w in scene.portals) {
      final n = w.normal, q = n.x * jx + n.y * jy;
      if (q.abs() < 1e-9) continue;
      final t = ((w.origin.x - x) * n.x + (w.origin.y - y) * n.y) / q;
      if (t <= 0) continue;
      final up = z + _sz * t - w.origin.z;
      if (up < 0 || up > w.height) continue;
      final a = w.across, px = x + jx * t - w.origin.x;
      final s = px * a.x + (y + jy * t - w.origin.y) * a.y;
      if (s >= 0 && s <= a.x * a.x + a.y * a.y) return true;
    }
    return false;
  }

  void _first(
    int px,
    double far,
    double r,
    double g,
    double b,
    double nx,
    double ny,
    double nz,
  ) {
    frame.albedo[px * 3] += r;
    frame.albedo[px * 3 + 1] += g;
    frame.albedo[px * 3 + 2] += b;
    frame.normal[px * 3] += nx;
    frame.normal[px * 3 + 1] += ny;
    frame.normal[px * 3 + 2] += nz;
    frame.depth[px] += far;
  }

  /// Lumière reçue directement : soleil, ciel par les baies, lampes.
  void _direct(
    (double, double, double) from,
    (double, double, double) normal,
    (double, double, double) face,
    (double, double, double) tint,
    int room,
    bool indoors, {
    bool sun = true,
  }) {
    final s = scene;
    final (ox, oy, oz) = from;
    final (nx, ny, nz) = normal;
    final (gx, gy, gz) = face;
    final (tr, tg, tb) = tint;
    // Soleil, légèrement diffus.
    if (sun && _sun > 0) {
      final jx = _sx + (_rand() - .5) * .02, jy = _sy + (_rand() - .5) * .02;
      final c = nx * jx + ny * jy + nz * _sz;
      if (c > 0 &&
          gx * jx + gy * jy + gz * _sz > 0 &&
          (!indoors || _sunlit(ox, oy, oz, jx, jy)) &&
          !_cast(ox, oy, oz, jx, jy, _sz, 1e9, any: true)) {
        final l = _sun * c, warm = s.mood == Mood.evening;
        _add(tr * l, tg * l * (warm ? .62 : .94), tb * l * (warm ? .3 : .84));
      }
    }
    if (indoors && _spots.isNotEmpty) {
      var n = 0, pick = -1;
      for (var i = 0; i < _spots.length; i++) {
        if (_spots[i].$4 == room) {
          n++;
          if (pick < 0) pick = i;
        }
      }
      // Les taches d'une même pièce se suivent rarement : on tire au rang.
      if (n > 0) {
        var rank = (_rand() * n).toInt();
        for (var i = pick; i < _spots.length; i++) {
          if (_spots[i].$4 == room && rank-- == 0) {
            pick = i;
            break;
          }
        }
      } else {
        n = _spots.length;
        pick = (_rand() * n).toInt();
      }
      final (at, up, power, _) = _spots[pick];
      final wx = at.x - ox, wy = at.y - oy, wz = at.z - oz;
      final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2) + 1e-9;
      final lx = wx / d, ly = wy / d, lz = wz / d;
      final c = nx * lx + ny * ly + nz * lz;
      final o = -(up.x * lx + up.y * ly + up.z * lz);
      if (c > 0 &&
          o > 0 &&
          !_cast(ox, oy, oz, lx, ly, lz, d - .002, any: true)) {
        final l = c * o * n / math.max(.06, d2) / math.pi;
        _add(tr * power.x * l, tg * power.y * l, tb * power.z * l);
      }
    }
    // Ciel vu par une baie.
    if (indoors && s.portals.isNotEmpty) {
      var n = 0, pick = -1;
      for (var i = 0; i < s.portals.length; i++) {
        if (s.portals[i].room == room && _rand() * ++n < 1) pick = i;
      }
      if (pick < 0) {
        n = s.portals.length;
        pick = (_rand() * n).toInt();
      }
      final w = s.portals[pick], a = _rand(), b = _rand();
      final wx = w.origin.x + w.across.x * a - ox;
      final wy = w.origin.y + w.across.y * a - oy;
      final wz = w.origin.z + w.height * b - oz;
      final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2);
      final lx = wx / d, ly = wy / d, lz = wz / d;
      final c = nx * lx + ny * ly + nz * lz;
      final o = (w.normal.x * lx + w.normal.y * ly).abs();
      if (c > 0 && !_cast(ox, oy, oz, lx, ly, lz, d + .5, any: true)) {
        _sky(lx, ly, lz, false);
        final l = c * o * w.area * n / math.max(.12, d2) / math.pi;
        _add(tr * _kr * l, tg * _kg * l, tb * _kb * l);
      }
    }
    if (s.lamps.isNotEmpty) {
      var n = 0, pick = -1;
      for (var i = 0; i < s.lamps.length; i++) {
        if (s.lamps[i].room == room && _rand() * ++n < 1) pick = i;
      }
      // Pièce sans lampe : celles des autres pièces, par les portes. Dehors,
      // la lumière des fenêtres est négligée.
      if (pick < 0 && (indoors || !s.closed)) {
        n = s.lamps.length;
        pick = (_rand() * n).toInt();
      }
      if (pick < 0) n = pick = 0;
      final w = s.lamps[pick];
      _ball();
      final wx = w.at.x + _ux * w.radius - ox;
      final wy = w.at.y + _uy * w.radius - oy;
      final wz = w.at.z + _uz * w.radius - oz;
      final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2);
      final lx = wx / d, ly = wy / d, lz = wz / d;
      final c = nx * lx + ny * ly + nz * lz;
      final cone = w.down ? math.max(0.0, lz) : 1.0;
      if (c > 0 && cone > 0 && !_cast(ox, oy, oz, lx, ly, lz, d, any: true)) {
        final l = c * cone * w.power * n / math.max(.04, d2);
        _add(tr * l, tg * l * .8, tb * l * .56);
      }
    }
  }

  /// Part du soleil reçue au point [p], ombres comprises : 0 à 1.
  double sunAt(V3 p, V3 n) {
    final c = n.x * _sx + n.y * _sy + n.z * _sz;
    if (_sun <= 0 || c <= 0) return 0;
    return _cast(p.x, p.y, p.z, _sx, _sy, _sz, 1e9, any: true) ? 0 : c;
  }

  bool _behind(double dx, double dy, double dz) {
    final k = _hit * 9, n = scene.normals;
    final m = scene.surfaces[scene.mats[_hit]].matter;
    if (m == Matter.glass ||
        m == Matter.leaf ||
        m == Matter.shade ||
        m == Matter.grass) {
      return false;
    }
    return n[k] * dx + n[k + 1] * dy + n[k + 2] * dz > 0;
  }

  double buried = 0;

  /// Lumière diffuse reçue au point [p] d'une surface de normale [n], hors
  /// soleil direct : ciel, lampes et rebonds. Moyenne de [samples] tirages.
  ///
  /// [buried] reçoit la part des rayons qui touchent l'envers d'une surface :
  /// élevée, le point est enfoui dans un mur ou un meuble et ne vaut rien.
  /// [most] borne chaque tirage : un éclat rare tacherait la surface.
  V3 gather(V3 p, V3 n, int samples, int seed, {double most = 4}) {
    buried = 0;
    var z = (seed * 2654435761 + 1) & 0xFFFFFFFF;
    z = ((z ^ (z >> 15)) * 2246822519) & 0xFFFFFFFF;
    _seed = z ^ (z >> 13);
    if (_seed == 0) _seed = 1;
    final at = (p.x, p.y, p.z), up = (n.x, n.y, n.z);
    final room = _roomBefore(p, n);
    final indoors = scene.closed && room >= 0;
    var r = 0.0, g = 0.0, b = 0.0;
    for (var i = 0; i < samples; i++) {
      _lr = _lg = _lb = 0;
      _direct(at, up, up, (1, 1, 1), room, indoors, sun: false);
      _ball();
      var dx = n.x + _ux * .999, dy = n.y + _uy * .999, dz = n.z + _uz * .999;
      final l = 1 / math.sqrt(dx * dx + dy * dy + dz * dz);
      dx *= l;
      dy *= l;
      dz *= l;
      if (_cast(p.x, p.y, p.z, dx, dy, dz, 1e9) && _behind(dx, dy, dz)) {
        buried += 1 / samples;
        continue;
      }
      _path(at, dx, dy, dz, -1, indoors: indoors);
      final top = math.max(_lr, math.max(_lg, _lb));
      if (top.isNaN) continue;
      final k = top > most ? most / top : 1.0;
      r += _lr * k;
      g += _lg * k;
      b += _lb * k;
    }
    return V3(r, g, b) * (1 / samples);
  }

  static double _part(double v) => v - v.floorToDouble();

  /// Même mesure que [gather], en relisant dans [cache] la lumière de ce que
  /// touche chaque rayon. Les tirages se suivent régulièrement à partir du
  /// rang [from] : ils couvrent l'hémisphère sans amas ni trou.
  V3 collect(
    V3 p,
    V3 n,
    int samples,
    int seed,
    LightCache cache, {
    int from = 0,
    double most = 4,
  }) {
    buried = 0;
    var z = (seed * 2654435761 + 1) & 0xFFFFFFFF;
    z = ((z ^ (z >> 15)) * 2246822519) & 0xFFFFFFFF;
    _seed = z ^ (z >> 13);
    if (_seed == 0) _seed = 1;
    final s = scene, room = _roomBefore(p, n);
    final indoors = s.closed && room >= 0, warm = s.mood == Mood.evening;
    final doors = [
      if (indoors)
        for (var i = 0; i < s.portals.length; i++)
          if (s.portals[i].room == room) i,
    ];
    if (indoors && doors.isEmpty) {
      doors.addAll([for (var i = 0; i < s.portals.length; i++) i]);
    }
    final lamps = [
      for (var i = 0; i < s.lamps.length; i++)
        if (s.lamps[i].room == room) i,
    ];
    if (lamps.isEmpty && (indoors || !s.closed)) {
      lamps.addAll([for (var i = 0; i < s.lamps.length; i++) i]);
    }
    final spots = [
      if (indoors)
        for (var i = 0; i < _spots.length; i++)
          if (_spots[i].$4 == room) i,
    ];
    if (indoors && spots.isEmpty) {
      spots.addAll([for (var i = 0; i < _spots.length; i++) i]);
    }
    // Repère de la surface.
    final flat = n.z.abs() < .9;
    final tl = flat
        ? 1 / math.sqrt(n.x * n.x + n.y * n.y)
        : 1 / math.sqrt(n.z * n.z + n.y * n.y);
    final tx = flat ? -n.y * tl : 0.0;
    final ty = flat ? n.x * tl : -n.z * tl;
    final tz = flat ? 0.0 : n.y * tl;
    final bx = n.y * tz - n.z * ty, by = n.z * tx - n.x * tz;
    final bz = n.x * ty - n.y * tx;
    final o1 = _rand(), o2 = _rand(), o3 = _rand(), o4 = _rand();
    final o5 = _rand(), o6 = _rand(), o7 = _rand();
    final e = s.tri;
    var r = 0.0, g = 0.0, b = 0.0;
    for (var q = 0; q < samples; q++) {
      final i = from + q;
      _lr = _lg = _lb = 0;
      final a1 = _part(o3 + i * .7548776662466927);
      final a2 = _part(o4 + i * .5698402909980532);
      if (doors.isNotEmpty) {
        // Jusqu'à trois baies à la fois, chacune à son tour au-delà.
        final all = math.min(3, doors.length);
        for (var k = 0; k < all; k++) {
          final w = s.portals[doors[(i * all + k) % doors.length]];
          final wx = w.origin.x + w.across.x * a1 - p.x;
          final wy = w.origin.y + w.across.y * a1 - p.y;
          final wz = w.origin.z + w.height * a2 - p.z;
          final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2);
          final lx = wx / d, ly = wy / d, lz = wz / d;
          final c = n.x * lx + n.y * ly + n.z * lz;
          if (c <= 0) continue;
          final o = (w.normal.x * lx + w.normal.y * ly).abs();
          if (_cast(p.x, p.y, p.z, lx, ly, lz, d + .5, any: true)) continue;
          _sky(lx, ly, lz, false);
          final l =
              c * o * w.area * doors.length / all / math.max(.12, d2) / math.pi;
          _add(_kr * l, _kg * l, _kb * l);
        }
      }
      if (spots.isNotEmpty) {
        final (at, up, power, _) =
            _spots[spots[(_part(o5 + i * .6180339887498949) * spots.length)
                .toInt()]];
        final wx = at.x - p.x, wy = at.y - p.y, wz = at.z - p.z;
        final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2) + 1e-9;
        final lx = wx / d, ly = wy / d, lz = wz / d;
        final c = n.x * lx + n.y * ly + n.z * lz;
        final o = -(up.x * lx + up.y * ly + up.z * lz);
        if (c > 0 &&
            o > 0 &&
            !_cast(p.x, p.y, p.z, lx, ly, lz, d - .002, any: true)) {
          final l = c * o * spots.length / math.max(.06, d2) / math.pi;
          _add(power.x * l, power.y * l, power.z * l);
        }
      }
      if (lamps.isNotEmpty) {
        final w = s.lamps[lamps[i % lamps.length]];
        // Point régulier sur la sphère de la lampe.
        final h = 2 * _part(o6 + i * .7548776662466927) - 1;
        final a = 2 * math.pi * _part(o7 + i * .5698402909980532);
        final f = math.sqrt(math.max(0.0, 1 - h * h)) * w.radius;
        final wx = w.at.x + math.cos(a) * f - p.x;
        final wy = w.at.y + math.sin(a) * f - p.y;
        final wz = w.at.z + h * w.radius - p.z;
        final d2 = wx * wx + wy * wy + wz * wz, d = math.sqrt(d2);
        final lx = wx / d, ly = wy / d, lz = wz / d;
        final c = n.x * lx + n.y * ly + n.z * lz;
        final cone = w.down ? math.max(0.0, lz) : 1.0;
        if (c > 0 &&
            cone > 0 &&
            !_cast(p.x, p.y, p.z, lx, ly, lz, d, any: true)) {
          final l = c * cone * w.power * lamps.length / math.max(.04, d2);
          _add(l, l * .8, l * .56);
        }
      }
      // Rebond : direction pesée par le cosinus.
      final u = _part(o1 + i * .7548776662466927);
      final a = 2 * math.pi * _part(o2 + i * .5698402909980532);
      final h = math.sqrt(1 - u), f = math.sqrt(u);
      final cx = f * math.cos(a), cy = f * math.sin(a);
      final dx = tx * cx + bx * cy + n.x * h;
      final dy = ty * cx + by * cy + n.y * h;
      final dz = tz * cx + bz * cy + n.z * h;
      var ox = p.x, oy = p.y, oz = p.z;
      for (var step = 0; step < 5; step++) {
        if (!_cast(ox, oy, oz, dx, dy, dz, 1e9)) {
          if (!indoors) {
            _sky(dx, dy, dz, false);
            _add(_kr, _kg, _kb);
          }
          break;
        }
        final m = s.surfaces[s.mats[_hit]], t = _t;
        if (step == 0 && _behind(dx, dy, dz)) {
          buried += 1 / samples;
          _lr = _lg = _lb = 0;
          break;
        }
        ox += dx * t;
        oy += dy * t;
        oz += dz * t;
        if (m.matter == Matter.glass) {
          ox += dx * 1e-4;
          oy += dy * 1e-4;
          oz += dz * 1e-4;
          continue;
        }
        if (m.matter == Matter.glow || m.matter == Matter.shade) break;
        if (indoors && m.matter == Matter.grass) break;
        final k = _hit * 9;
        var gx = e[k + 4] * e[k + 8] - e[k + 5] * e[k + 7];
        var gy = e[k + 5] * e[k + 6] - e[k + 3] * e[k + 8];
        var gz = e[k + 3] * e[k + 7] - e[k + 4] * e[k + 6];
        var l = 1 / math.sqrt(gx * gx + gy * gy + gz * gz + 1e-40);
        if (gx * dx + gy * dy + gz * dz > 0) l = -l;
        gx *= l;
        gy *= l;
        gz *= l;
        ox += gx * 1e-4;
        oy += gy * 1e-4;
        oz += gz * 1e-4;
        final there = s.rooms.isEmpty ? -1 : _roomAt(ox, oy, oz);
        cache.read(ox, oy, oz, gx, gy, gz, there);
        var er = cache.r, eg = cache.g, eb = cache.b;
        if (_sun > 0 && !(s.closed && there >= 0)) {
          final c = gx * _sx + gy * _sy + gz * _sz;
          if (c > 0 && !_cast(ox, oy, oz, _sx, _sy, _sz, 1e9, any: true)) {
            er += _sun * c;
            eg += _sun * c * (warm ? .62 : .94);
            eb += _sun * c * (warm ? .3 : .84);
          }
        }
        final metal = m.matter == Matter.metal || m.matter == Matter.mirror;
        final j = m.matter == Matter.grass ? .7 : (metal ? .8 : .88);
        _add(m.r * j * er, m.g * j * eg, m.b * j * eb);
        break;
      }
      final top = math.max(_lr, math.max(_lg, _lb));
      if (top.isNaN) continue;
      final k = top > most ? most / top : 1.0;
      r += _lr * k;
      g += _lg * k;
      b += _lb * k;
    }
    return V3(r, g, b) * (1 / samples);
  }

  /// Suit un rayon depuis [from]. [px] : pixel visé, ou -1 pour un rebond
  /// diffus parti d'une surface, dont la lumière s'ajoute au total en cours.
  void _path(
    (double, double, double) from,
    double dx,
    double dy,
    double dz,
    int px, {
    bool indoors = false,
  }) {
    final s = scene;
    var (ox, oy, oz) = from;
    var tr = 1.0, tg = 1.0, tb = 1.0;
    var sharp = px >= 0;
    var bounces = 0;
    var far = 0.0;
    var seen = px < 0;
    for (var step = 0; step < 12 && bounces < 5; step++) {
      if (!_cast(ox, oy, oz, dx, dy, dz, 1e9)) {
        if (!seen) {
          far += 200;
          _first(px, far, 1, 1, 1, 0, 0, 0);
          seen = true;
        }
        if (sharp || !indoors) {
          _sky(dx, dy, dz, sharp);
          // Dehors est bien plus clair que la pièce : on le retient un peu.
          if (s.closed && sharp) {
            _kr *= .6;
            _kg *= .6;
            _kb *= .6;
          }
          _lr += tr * _kr;
          _lg += tg * _kg;
          _lb += tb * _kb;
        }
        break;
      }
      final k = _hit, t = _t, bu = _bu, bv = _bv, bw = 1 - bu - bv;
      if (!seen) far += t;
      final i9 = k * 9, i6 = k * 6, m = s.surfaces[s.mats[k]];
      final e = s.tri, nn = s.normals, uv = s.uvs;
      var gx = e[i9 + 4] * e[i9 + 8] - e[i9 + 5] * e[i9 + 7];
      var gy = e[i9 + 5] * e[i9 + 6] - e[i9 + 3] * e[i9 + 8];
      var gz = e[i9 + 3] * e[i9 + 7] - e[i9 + 4] * e[i9 + 6];
      var q = 1 / math.sqrt(gx * gx + gy * gy + gz * gz + 1e-40);
      if (gx * dx + gy * dy + gz * dz > 0) q = -q;
      gx *= q;
      gy *= q;
      gz *= q;
      final hx = ox + dx * t, hy = oy + dy * t, hz = oz + dz * t;
      ox = hx + gx * 1e-4;
      oy = hy + gy * 1e-4;
      oz = hz + gz * 1e-4;

      if (m.matter == Matter.glass) {
        final c = -(gx * dx + gy * dy + gz * dz), a = 1 - c;
        final f = .05 + .95 * a * a * a * a * a;
        if (_rand() < f && sharp) {
          final d2 = 2 * c;
          dx += gx * d2;
          dy += gy * d2;
          dz += gz * d2;
        } else {
          ox = hx - gx * 1e-4;
          oy = hy - gy * 1e-4;
          oz = hz - gz * 1e-4;
          tr *= .95;
          tg *= .975;
          tb *= .97;
        }
        continue;
      }
      // Le dehors vu d'une pièce est déjà compté par ses baies : le recompter
      // ici ajouterait surtout du bruit.
      if (indoors && !sharp && m.matter == Matter.grass) break;
      if (m.matter == Matter.glow ||
          (m.matter == Matter.shade && s.lamps.isNotEmpty)) {
        if (!seen) _first(px, far, 1, 1, 1, gx, gy, gz);
        if (sharp) {
          final on = s.lamps.isNotEmpty;
          var l = on ? (s.mood == Mood.day ? 2.2 : 1.9) : .7;
          if (m.matter == Matter.shade) {
            // Plus clair à hauteur de l'ampoule.
            final h = uv[i6] * bw + uv[i6 + 2] * bu + uv[i6 + 4] * bv - .45;
            l *= .3 + .75 * math.exp(-h * h * 9);
          }
          _lr += tr * m.r * l;
          _lg += tg * m.g * l;
          _lb += tb * m.b * l;
        }
        break;
      }

      var nx = nn[i9] * bw + nn[i9 + 3] * bu + nn[i9 + 6] * bv;
      var ny = nn[i9 + 1] * bw + nn[i9 + 4] * bu + nn[i9 + 7] * bv;
      var nz = nn[i9 + 2] * bw + nn[i9 + 5] * bu + nn[i9 + 8] * bv;
      if (nx * gx + ny * gy + nz * gz < 0) {
        nx = -nx;
        ny = -ny;
        nz = -nz;
      }
      final u = uv[i6] * bw + uv[i6 + 2] * bu + uv[i6 + 4] * bv;
      final v = uv[i6 + 1] * bw + uv[i6 + 3] * bu + uv[i6 + 5] * bv;
      if (bounces < 2) {
        _matter(m, u, v);
        final h0 = _height;
        final fine = far < 14 && bounces == 0;
        if (h0 != 0 && fine) {
          // Relief : pente de la hauteur le long des axes de la trame.
          final r = _r, g = _g, b = _b, ro = _rough, co = _coat;
          const d = .0007;
          _matter(m, u + d, v);
          final hu = ((_height - h0) / d).clamp(-.9, .9);
          _matter(m, u, v + d);
          final hv = ((_height - h0) / d).clamp(-.9, .9);
          _r = r;
          _g = g;
          _b = b;
          _rough = ro;
          _coat = co;
          final du1 = uv[i6 + 2] - uv[i6], dv1 = uv[i6 + 3] - uv[i6 + 1];
          final du2 = uv[i6 + 4] - uv[i6], dv2 = uv[i6 + 5] - uv[i6 + 1];
          final det = du1 * dv2 - du2 * dv1;
          if (det.abs() > 1e-14) {
            final z = 1 / det;
            // Combinaison des arêtes qui donne le gradient dans l'espace.
            final ka = z * (hu * dv2 - hv * du2);
            final kb = z * (hv * du1 - hu * dv1);
            nx -= e[i9 + 3] * ka + e[i9 + 6] * kb;
            ny -= e[i9 + 4] * ka + e[i9 + 7] * kb;
            nz -= e[i9 + 5] * ka + e[i9 + 8] * kb;
          }
        }
      } else {
        _r = m.r;
        _g = m.g;
        _b = m.b;
        _rough = .5;
        _coat = 0;
      }
      q = 1 / math.sqrt(nx * nx + ny * ny + nz * nz + 1e-40);
      nx *= q;
      ny *= q;
      nz *= q;
      var cos = -(nx * dx + ny * dy + nz * dz);
      if (cos < .05) {
        // Normale adoucie tournée au-delà du profil : celle de la face.
        nx = gx;
        ny = gy;
        nz = gz;
        cos = math.max(.02, -(gx * dx + gy * dy + gz * dz));
      }
      _r = _r.clamp(0.0, .92);
      _g = _g.clamp(0.0, .92);
      _b = _b.clamp(0.0, .92);

      final metal = m.matter == Matter.metal || m.matter == Matter.mirror;
      if (!seen) {
        seen = true;
        metal
            ? _first(px, far, 1, 1, 1, nx, ny, nz)
            : _first(px, far, _r, _g, _b, nx, ny, nz);
      }
      final a = 1 - cos;
      final fr = metal
          ? 1.0
          : _coat * (.04 + .96 * a * a * a * a * a * (1 - _rough * .8));
      bounces++;
      // Au premier impact, les reflets discrets sont tirés plus souvent et
      // pesés en conséquence : bien moins de points brillants isolés.
      final odds = metal
          ? 1.0
          : _coat <= 0
          ? 0.0
          : bounces == 1 && _rough < .4
          ? math.max(fr, .22)
          : fr;
      final mirror = odds >= 1 || (odds > 0 && _rand() < odds);
      if (odds > 0 && odds < 1) {
        final k = mirror ? fr / odds : (1 - fr) / (1 - odds);
        tr *= k;
        tg *= k;
        tb *= k;
      }
      if (mirror) {
        // Reflet autour de la direction miroir, élargi par la rugosité.
        final w = _rough * _rough;
        _ball();
        final l = w * math.sqrt(_rand());
        final mx = nx + _ux * l, my = ny + _uy * l, mz = nz + _uz * l;
        final n = 1 / math.sqrt(mx * mx + my * my + mz * mz);
        final c2 = -2 * (dx * mx + dy * my + dz * mz) * n * n;
        dx += mx * c2;
        dy += my * c2;
        dz += mz * c2;
        final under = dx * gx + dy * gy + dz * gz;
        if (under <= 0) {
          dx -= 2 * under * gx;
          dy -= 2 * under * gy;
          dz -= 2 * under * gz;
        }
        if (metal) {
          tr *= _r;
          tg *= _g;
          tb *= _b;
        }
        sharp = true;
        continue;
      }
      tr *= _r;
      tg *= _g;
      tb *= _b;

      final room = s.rooms.isEmpty ? -1 : _roomAt(ox, oy, oz);
      indoors = s.closed && room >= 0;
      _direct(
        (ox, oy, oz),
        (nx, ny, nz),
        (gx, gy, gz),
        (tr, tg, tb),
        room,
        indoors,
        // Après un rebond, le soleil des pièces vient déjà de ses taches.
        sun: sharp || !indoors,
      );

      // Rebond diffus.
      if (bounces > 1) {
        final p = (math.max(tr, math.max(tg, tb)) * 1.1).clamp(.05, .9);
        if (_rand() > p) break;
        tr /= p;
        tg /= p;
        tb /= p;
      }
      _ball();
      dx = nx + _ux * .999;
      dy = ny + _uy * .999;
      dz = nz + _uz * .999;
      final n = 1 / math.sqrt(dx * dx + dy * dy + dz * dz);
      dx *= n;
      dy *= n;
      dz *= n;
      final under = dx * gx + dy * gy + dz * gz;
      if (under <= 0) {
        dx -= 2 * under * gx;
        dy -= 2 * under * gy;
        dz -= 2 * under * gz;
      }
      sharp = false;
    }
  }

  void _add(double r, double g, double b) {
    _lr += r;
    _lg += g;
    _lb += b;
  }

  /// Ajoute un échantillon par pixel. [index] : numéro unique de la passe.
  void pass(int index) {
    rows(index, 0, frame.height);
    frame.samples++;
  }

  /// Calcule les lignes de [from] à [to] de la passe [index].
  void rows(int index, int from, int to) {
    final w = frame.width, h = frame.height, f = view.focal * w;
    final eye = (view.eye.x, view.eye.y, view.eye.z);
    // Suite R2 : bonne répartition des points dans le pixel.
    final jx = (.5 + index * .7548776662) % 1,
        jy = (.5 + index * .5698402910) % 1;
    for (var y = from; y < to; y++) {
      for (var x = 0; x < w; x++) {
        final px = y * w + x;
        var z = (px * 2654435761 + index * 40503 + 1) & 0xFFFFFFFF;
        z = ((z ^ (z >> 15)) * 2246822519) & 0xFFFFFFFF;
        z = ((z ^ (z >> 13)) * 3266489917) & 0xFFFFFFFF;
        _seed = z ^ (z >> 16);
        if (_seed == 0) _seed = 1;
        final a = (x + jx - w / 2) / f, b = (h / 2 - y - jy) / f;
        var dx = view.ahead.x + view.right.x * a + view.up.x * b;
        var dy = view.ahead.y + view.right.y * a + view.up.y * b;
        var dz = view.ahead.z + view.right.z * a + view.up.z * b;
        final n = 1 / math.sqrt(dx * dx + dy * dy + dz * dz);
        dx *= n;
        dy *= n;
        dz *= n;
        _lr = _lg = _lb = 0;
        _path(eye, dx, dy, dz, px);
        // Les éclats isolés sont bornés.
        final top = math.max(_lr, math.max(_lg, _lb));
        final k = top > 6 ? 6 / top : 1.0;
        if (top.isNaN) continue;
        frame.light[px * 3] += _lr * k;
        frame.light[px * 3 + 1] += _lg * k;
        frame.light[px * 3 + 2] += _lb * k;
      }
    }
  }
}

/// Ramène un point isolé trop brillant au niveau de ses voisins.
void _calm(Float32List a, int w, int h) {
  final y = Float32List(w * h);
  for (var i = 0; i < y.length; i++) {
    y[i] = a[i * 3] + a[i * 3 + 1] + a[i * 3 + 2];
  }
  for (var j = 1; j < h - 1; j++) {
    for (var i = 1; i < w - 1; i++) {
      final k = j * w + i;
      var s = 0.0, first = 0.0;
      for (final o in [-w - 1, -w, -w + 1, -1, 1, w - 1, w, w + 1]) {
        final v = y[k + o];
        s += v;
        if (v > first) first = v;
      }
      final top = math.max((s - first) / 7 * 2.2, .02);
      if (y[k] <= top) continue;
      final q = top / y[k];
      a[k * 3] *= q;
      a[k * 3 + 1] *= q;
      a[k * 3 + 2] *= q;
    }
  }
}

/// Développe l'image : débruitage guidé par la matière, le relief et la
/// distance, exposition automatique, courbe de contraste. Renvoie du RGBA.
///
/// [mood] borne l'éclaircissement : une nuit reste une nuit.
Uint8List develop(
  TraceFrame f, {
  bool smooth = true,
  double exposure = 1,
  Mood mood = Mood.day,
}) {
  final w = f.width, h = f.height, n = w * h;
  final s = 1 / math.max(1, f.samples);
  final al = Float32List(n * 3), nr = Float32List(n * 3), z = Float32List(n);
  var a = Float32List(n * 3), b = Float32List(n * 3);
  for (var i = 0; i < n * 3; i++) {
    al[i] = f.albedo[i] * s;
    nr[i] = f.normal[i] * s;
    a[i] = f.light[i] * s / math.max(.02, al[i]);
  }
  for (var i = 0; i < n; i++) {
    z[i] = f.depth[i] * s;
  }
  if (smooth) {
    // Moins de flou à mesure que les échantillons s'accumulent.
    _calm(a, w, h);
    final sc = 2.4 / math.sqrt(math.max(1, f.samples)) + .05;
    final rounds = f.samples < 24 ? 5 : (f.samples < 96 ? 4 : 3);
    const kernel = [.375, .25, .0625];
    final lone = Uint8List(n);
    for (var r = 0; r < rounds; r++) {
      final step = 1 << r, ks = 1 / (sc / (1 << r) * 1.5 + .02);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = y * w + x, i3 = i * 3;
          final cr = a[i3], cg = a[i3 + 1], cb = a[i3 + 2];
          final nx = nr[i3], ny = nr[i3 + 1], nz = nr[i3 + 2], zi = z[i];
          final bright = 1 / (cr + cg + cb + .15);
          var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0;
          for (var v = -2; v <= 2; v++) {
            final yy = y + v * step;
            if (yy < 0 || yy >= h) continue;
            for (var u = -2; u <= 2; u++) {
              final xx = x + u * step;
              if (xx < 0 || xx >= w) continue;
              final j = yy * w + xx, j3 = j * 3;
              final dn =
                  (nx - nr[j3]).abs() +
                  (ny - nr[j3 + 1]).abs() +
                  (nz - nr[j3 + 2]).abs();
              if (dn > .5) continue;
              final dz = (zi - z[j]).abs() / (zi * .02 * step + .02);
              if (dz > 3) continue;
              final dc =
                  ((cr - a[j3]).abs() +
                      (cg - a[j3 + 1]).abs() +
                      (cb - a[j3 + 2]).abs()) *
                  bright *
                  ks;
              final g =
                  kernel[u.abs()] *
                  kernel[v.abs()] /
                  (1 + dc * dc) /
                  (1 + dz * dz) /
                  (1 + dn * dn * 60);
              sr += a[j3] * g;
              sg += a[j3 + 1] * g;
              sb += a[j3 + 2] * g;
              sw += g;
            }
          }
          if (r == 0 && sw < .4) lone[i] = 1;
          b[i3] = sr / sw;
          b[i3 + 1] = sg / sw;
          b[i3 + 2] = sb / sw;
        }
      }
      (a, b) = (b, a);
    }
    // Un pixel de contour mêle deux surfaces : aucun voisin ne lui ressemble.
    // Il prend l'éclairement moyen de ses voisins lissés.
    for (var i = 0; i < n; i++) {
      if (lone[i] == 0) continue;
      final x = i % w, y = i ~/ w;
      var r = 0.0, g = 0.0, c = 0.0, t = 0;
      for (var v = math.max(0, y - 1); v <= math.min(h - 1, y + 1); v++) {
        for (var u = math.max(0, x - 1); u <= math.min(w - 1, x + 1); u++) {
          final j = v * w + u;
          if (lone[j] == 1) continue;
          r += a[j * 3];
          g += a[j * 3 + 1];
          c += a[j * 3 + 2];
          t++;
        }
      }
      if (t == 0) continue;
      const own = .25;
      a[i * 3] = a[i * 3] * own + r / t * (1 - own);
      a[i * 3 + 1] = a[i * 3 + 1] * own + g / t * (1 - own);
      a[i * 3 + 2] = a[i * 3 + 2] * own + c / t * (1 - own);
    }
  }
  // Exposition : moyenne logarithmique, sans se laisser aveugler.
  var log = 0.0;
  final tint = [1e-6, 1e-6, 1e-6];
  for (var i = 0; i < n; i++) {
    if (z[i] > 100) continue;
    for (var c = 0; c < 3; c++) {
      tint[c] += math.min(4, a[i * 3 + c]);
    }
  }
  final grey = (tint[0] + tint[1] + tint[2]) / 3;
  // Correction partielle de la dominante, comme un appareil photo.
  final white = [for (final t in tint) math.pow(grey / t, .6).toDouble()];
  final bright = <double>[];
  for (var i = 0; i < n; i++) {
    final i3 = i * 3;
    if (z[i] <= 100) {
      for (var c = 0; c < 3; c++) {
        a[i3 + c] *= white[c];
      }
    }
    var l = 0.0;
    for (var c = 0; c < 3; c++) {
      a[i3 + c] *= math.max(.02, al[i3 + c]);
      l += a[i3 + c] * const [.2126, .7152, .0722][c];
    }
    log += math.log(l.clamp(.0004, 3) + .0002);
    if (i % 7 == 0) bright.add(l);
  }
  final most = switch (mood) {
    Mood.day => 60.0,
    Mood.evening => 40.0,
    Mood.night => 9.0,
  };
  // Une façade au soleil ne doit pas brûler parce que l'herbe est sombre.
  bright.sort();
  final peak = bright[(bright.length * .92).toInt()] + 1e-6;
  var k = exposure * (.21 / math.exp(log / math.max(1, n))).clamp(.25, most);
  k = math.min(k, math.max(k * .45, 1.0 / peak));
  double tone(double x) =>
      ((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14)).clamp(0.0, 1.0);
  // Moitié par canal, moitié sur la luminance : contraste sans sursaturer.
  double film(int i, int c) {
    final y = .2126 * a[i] + .7152 * a[i + 1] + .0722 * a[i + 2];
    final x = a[i + c], v = tone(x * k);
    final g = tone(y * k), l = y <= 0 ? 0.0 : (x / y * g).clamp(0.0, 1.0);
    return .55 * v + .45 * (l + (g - l) * .25);
  }

  final out = Uint8List(n * 4);
  for (var i = 0; i < n; i++) {
    for (var c = 0; c < 3; c++) {
      final t = film(i * 3, c);
      final v = t <= .0031308 ? 12.92 * t : 1.055 * math.pow(t, 1 / 2.4) - .055;
      out[i * 4 + c] = (v * 255 + .5).toInt().clamp(0, 255);
    }
    out[i * 4 + 3] = 255;
  }
  return out;
}
