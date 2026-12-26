import 'dart:math' as math;
import 'dart:typed_data';

import 'mesh.dart';
import 'tracer.dart';

/// Carte de lumière : chaque grande face plane (mur, plancher, plafond, dessus
/// de meuble) reçoit sa grille régulière de mesures. La face reste d'un seul
/// morceau et ses dégradés sont lisses, quel que soit son découpage.
class LightMap {
  LightMap._(this.of, this.charts, this.width, this.height);

  /// Largeur de la carte, en mesures.
  static const _wide = 1024;

  /// Grille de chaque triangle de la scène, ou -1.
  final Int32List of;
  final List<LightChart> charts;
  final int width, height;

  /// Par point de la carte : grille à laquelle il appartient, ou -1.
  late final Int32List owner = () {
    final o = Int32List(width * height)..fillRange(0, width * height, -1);
    for (final (k, c) in charts.indexed) {
      for (var y = c.y - 1; y <= c.y + c.rows; y++) {
        o.fillRange(y * width + c.x - 1, y * width + c.x + c.columns + 1, k);
      }
    }
    return o;
  }();

  /// Range les faces de [s] sur la carte. [fine] : écart entre deux mesures,
  /// en mètres, agrandi au besoin pour ne pas dépasser [most] mesures.
  static LightMap build(TraceScene s, {double fine = .075, int most = 90000}) {
    final n = s.triangles, tri = s.tri, of = Int32List(n)..fillRange(0, n, -1);
    final groups = <(int, int, int, int, int, int), List<int>>{};
    for (var i = 0; i < n; i++) {
      final shell = s.shells[i] == 1;
      switch (s.surfaces[s.mats[i]].matter) {
        case Matter.grass ||
            Matter.glass ||
            Matter.glow ||
            Matter.shade ||
            Matter.leaf ||
            Matter.mirror:
          continue;
        // Un tissu n'est plat que par endroits : tout par sommet, sans pièce.
        case Matter.fabric when !shell:
          continue;
        default:
      }
      final o = i * 9;
      final ux = tri[o + 3], uy = tri[o + 4], uz = tri[o + 5];
      final vx = tri[o + 6], vy = tri[o + 7], vz = tri[o + 8];
      final cx = uy * vz - uz * vy, cy = uz * vx - ux * vz;
      final cz = ux * vy - uy * vx;
      final l = math.sqrt(cx * cx + cy * cy + cz * cz);
      if (l < 1e-7) continue;
      final nx = s.normals[o], ny = s.normals[o + 1], nz = s.normals[o + 2];
      // Une face bombée garde sa lumière par sommet.
      if ((cx * nx + cy * ny + cz * nz).abs() < .9995 * l) continue;
      bool same(int c) =>
          nx * s.normals[o + c] +
              ny * s.normals[o + c + 1] +
              nz * s.normals[o + c + 2] >
          .9995;
      if (!same(3) || !same(6)) continue;
      final mx = tri[o] + (ux + vx) / 3, my = tri[o + 1] + (uy + vy) / 3;
      final mz = tri[o + 2] + (uz + vz) / 3;
      final room = shell
          ? s.roomAt(mx + nx * .02, my + ny * .02, mz + nz * .02 - .01)
          : -2;
      final far = tri[o] * nx + tri[o + 1] * ny + tri[o + 2] * nz;
      (groups[(
                (nx * 200).round(),
                (ny * 200).round(),
                (nz * 200).round(),
                (far * 500).round(),
                s.hosts[i],
                room,
              )] ??=
              [])
          .add(i);
    }
    final charts = <LightChart>[];
    for (final MapEntry(:key, :value) in groups.entries) {
      for (final part in _clusters(s, value)) {
        final c = LightChart._of(s, part, key.$6);
        // Un petit meuble ou un cadre mince se contente de ses sommets.
        if (key.$6 == -2 && (c.area < .1 || c.area < c.long * c.high * .3)) {
          continue;
        }
        for (final i in part) {
          of[i] = charts.length;
        }
        charts.add(c);
      }
    }
    // Dehors, les façades demandent moins de finesse.
    double pitch(LightChart c, double k) => k * (c.room == -1 ? 2.2 : 1);
    var step = fine;
    for (var turn = 0; turn < 12; turn++) {
      var total = 0;
      for (final c in charts) {
        c._cut(pitch(c, step));
        total += c.columns * c.rows;
      }
      if (total <= most) break;
      step *= math.max(1.05, math.sqrt(total / most));
    }
    // Rangement en étagères, les plus hautes d'abord.
    final order = List.generate(charts.length, (i) => i)
      ..sort((a, b) {
        final d = charts[b].rows.compareTo(charts[a].rows);
        return d != 0 ? d : a.compareTo(b);
      });
    var x = 0, y = 0, tall = 0;
    for (final i in order) {
      final c = charts[i];
      if (x + c.columns + 2 > _wide) {
        x = 0;
        y += tall;
        tall = 0;
      }
      c
        ..x = x + 1
        ..y = y + 1;
      x += c.columns + 2;
      tall = math.max(tall, c.rows + 2);
    }
    return LightMap._(of, charts, _wide, math.max(4, y + tall));
  }

  /// Sépare les faces d'un même plan qui ne se touchent pas.
  static List<List<int>> _clusters(TraceScene s, List<int> all) {
    if (all.length < 2 || all.length > 3000) return [all];
    final box = [
      for (final i in all)
        [
          for (var a = 0; a < 3; a++) ...[
            s.tri[i * 9 + a] +
                math.min(
                  0,
                  math.min(s.tri[i * 9 + 3 + a], s.tri[i * 9 + 6 + a]),
                ),
            s.tri[i * 9 + a] +
                math.max(
                  0,
                  math.max(s.tri[i * 9 + 3 + a], s.tri[i * 9 + 6 + a]),
                ),
          ],
        ],
    ];
    final root = List.generate(all.length, (i) => i);
    int top(int i) {
      while (root[i] != i) {
        i = root[i] = root[root[i]];
      }
      return i;
    }

    const gap = .01;
    for (var i = 0; i < all.length; i++) {
      for (var j = 0; j < i; j++) {
        final a = box[i], b = box[j];
        if (a[0] < b[1] + gap &&
            b[0] < a[1] + gap &&
            a[2] < b[3] + gap &&
            b[2] < a[3] + gap &&
            a[4] < b[5] + gap &&
            b[4] < a[5] + gap) {
          root[top(i)] = top(j);
        }
      }
    }
    final out = <int, List<int>>{};
    for (var i = 0; i < all.length; i++) {
      (out[top(i)] ??= []).add(all[i]);
    }
    return out.values.toList();
  }

  /// Place du point (x, y, z) de la grille [k], de 0 à 1 dans la carte.
  (double, double) place(int k, double x, double y, double z) {
    final c = charts[k];
    final (a, b) = c.flat(x, y, z);
    return (
      (c.x + .5 + a / c.stepX) / width,
      (c.y + .5 + b / c.stepY) / height,
    );
  }

  /// Lisse la lumière des mesures et remplit celles qui sont enfouies.
  ///
  /// [spot] : place de chaque mesure; [light] : sa lumière (3), à partir de
  /// [first]; [trust] : zéro si enfouie; [grain] : finesse voulue sur place;
  /// [rooms] : pièce qu'elle regarde. Rend la carte en demi-précision.
  Uint16List develop(
    Int32List spot,
    Float32List light,
    int first,
    Float32List trust,
    Float32List grain,
    Int32List rooms,
    Float32List cells, {
    double wide = 1,
  }) {
    final size = width * height, own = owner;
    final cell = Int32List(size)..fillRange(0, size, -1);
    for (var i = 0; i < spot.length; i++) {
      if (trust[first + i] > 0) cell[spot[i]] = first + i;
    }
    final out = Float32List(size * 3), known = Uint8List(size);
    for (var i = 0; i < spot.length; i++) {
      final at = spot[i], c = first + i;
      if (trust[c] <= 0) continue;
      final chart = charts[own[at]];
      // Deux mesures au contact d'un objet, six au milieu d'un mur nu : l'ombre
      // reste nette, le grain disparaît ailleurs.
      final pitch = math.max(chart.stepX, chart.stepY);
      final reach = (grain[c] * 1.7 * wide / pitch).clamp(1.8, 6.5);
      final r = reach.floor(), cut = 1 / ((reach + .5) * (reach + .5));
      final x = at % width, y = at ~/ width;
      final x0 = math.max(chart.x, x - r);
      final x1 = math.min(chart.x + chart.columns - 1, x + r);
      final y0 = math.max(chart.y, y - r);
      final y1 = math.min(chart.y + chart.rows - 1, y + r);
      var w = 0.0, a = 0.0, g = 0.0, b = 0.0;
      for (var q = y0; q <= y1; q++) {
        for (var p = x0; p <= x1; p++) {
          final o = cell[q * width + p];
          if (o < 0 || rooms[o] != rooms[c]) continue;
          final d = ((p - x) * (p - x) + (q - y) * (q - y)) * cut;
          if (d >= 1) continue;
          final k = (1 - d) * (1 - d);
          w += k;
          a += k * light[o * 3];
          g += k * light[o * 3 + 1];
          b += k * light[o * 3 + 2];
        }
      }
      out[at * 3] = a / w;
      out[at * 3 + 1] = g / w;
      out[at * 3 + 2] = b / w;
      known[at] = 1;
    }
    // Une face toute cachée prend une teinte plutôt sombre de ce qui l'entoure :
    // elle peut affleurer d'un pixel au coin d'une pièce.
    final live = Uint8List(charts.length);
    for (var i = 0; i < spot.length; i++) {
      if (known[spot[i]] == 1) live[own[spot[i]]] = 1;
    }
    Map<int, List<int>>? grid;
    int slot(int x, int y, int z) =>
        ((x + 4096) << 28) | ((y + 4096) << 14) | (z + 4096);
    int cut(double v) => (v.clamp(-1000, 1000) * 4).floor();
    final around = <(double, int)>[];
    for (var i = 0; i < spot.length; i++) {
      final at = spot[i];
      if (live[own[at]] == 1) continue;
      final near = grid ??= () {
        final g = <int, List<int>>{};
        for (var c = 0; c < first + spot.length; c++) {
          if (trust[c] <= 0) continue;
          final o = c * 6;
          (g[slot(cut(cells[o]), cut(cells[o + 1]), cut(cells[o + 2]))] ??= [])
              .add(c);
        }
        return g;
      }();
      final o = (first + i) * 6;
      around.clear();
      for (var a = -1; a <= 1; a++) {
        for (var b = -1; b <= 1; b++) {
          for (var d = -1; d <= 1; d++) {
            final list =
                near[slot(
                  cut(cells[o]) + a,
                  cut(cells[o + 1]) + b,
                  cut(cells[o + 2]) + d,
                )];
            if (list == null) continue;
            for (var k = 0; k < list.length; k += 1 + list.length ~/ 12) {
              final j = list[k] * 3;
              around.add((light[j] + light[j + 1] + light[j + 2], j));
            }
          }
        }
      }
      if (around.isEmpty) continue;
      around.sort((a, b) => a.$1.compareTo(b.$1));
      final j = around[around.length ~/ 3].$2;
      out.setRange(at * 3, at * 3 + 3, light, j);
      known[at] = 1;
    }
    // Ce qui est caché prend la teinte de ses voisins, de proche en proche.
    var lost = [
      for (var i = 0; i < size; i++)
        if (own[i] >= 0 && known[i] == 0) i,
    ];
    for (var turn = 0; turn < 96 && lost.isNotEmpty; turn++) {
      final rest = <int>[], done = <int>[];
      for (final i in lost) {
        final x = i % width, y = i ~/ width;
        var w = 0, a = 0.0, g = 0.0, b = 0.0;
        for (var q = math.max(0, y - 1); q <= y + 1 && q < height; q++) {
          for (var p = math.max(0, x - 1); p <= x + 1 && p < width; p++) {
            final j = q * width + p;
            if (known[j] == 0 || own[j] != own[i]) continue;
            w++;
            a += out[j * 3];
            g += out[j * 3 + 1];
            b += out[j * 3 + 2];
          }
        }
        if (w == 0) {
          rest.add(i);
          continue;
        }
        out[i * 3] = a / w;
        out[i * 3 + 1] = g / w;
        out[i * 3 + 2] = b / w;
        done.add(i);
      }
      if (done.isEmpty) break;
      for (final i in done) {
        known[i] = 1;
      }
      lost = rest;
    }
    for (var i = 0; i < spot.length; i++) {
      final c = first + i;
      for (var k = 0; k < 3; k++) {
        light[c * 3 + k] = out[spot[i] * 3 + k];
      }
    }
    final half = Uint16List(size * 4);
    for (var i = 0; i < size; i++) {
      if (own[i] < 0) continue;
      half[i * 4] = toHalf(out[i * 3]);
      half[i * 4 + 1] = toHalf(out[i * 3 + 1]);
      half[i * 4 + 2] = toHalf(out[i * 3 + 2]);
      half[i * 4 + 3] = 0x3C00;
    }
    return half;
  }

  static final _f = Float32List(1), _u = Uint32List.sublistView(_f);

  /// Nombre positif en virgule flottante sur 16 bits.
  static int toHalf(double v) {
    if (!(v > 6e-5)) return 0;
    if (v >= 65504) return 0x7BFF;
    _f[0] = v;
    return (_u[0] - 0x38000000 + 0x1000) >> 13;
  }
}

/// Une face plane et sa grille de mesures.
class LightChart {
  LightChart._(this.parts, this.room, this.ax, this.at);

  /// Triangles de la face.
  final List<int> parts;

  /// Pièce qu'elle regarde, -1 dehors, -2 pour un objet.
  final int room;

  /// Axes de la grille : le long (3), en hauteur (3), normale (3).
  final Float64List ax;

  /// Coin de départ, le long des deux axes.
  final Float64List at;
  double long = 0, high = 0, area = 0;
  double stepX = 1, stepY = 1;
  int columns = 2, rows = 2, x = 0, y = 0;

  V3 get normal => V3(ax[6], ax[7], ax[8]);

  static LightChart _of(TraceScene s, List<int> parts, int room) {
    final t = s.tri, i = parts.first * 9;
    final nx = s.normals[i], ny = s.normals[i + 1], nz = s.normals[i + 2];
    // Le long du plancher si possible, sinon le long de la plus grande arête.
    var ux = -ny, uy = nx, uz = 0.0;
    if (nz.abs() > .999) {
      var best = 0.0;
      for (final p in parts) {
        for (final (a, b) in const [(3, -1), (6, -1), (6, 3)]) {
          double e(int k) => t[p * 9 + a + k] - (b < 0 ? 0 : t[p * 9 + b + k]);
          final x = e(0), y = e(1), l = x * x + y * y;
          if (l > best + 1e-6) (best, ux, uy) = (l, x, y);
        }
      }
    }
    final l = math.sqrt(ux * ux + uy * uy + uz * uz);
    ux /= l;
    uy /= l;
    uz /= l;
    final c = LightChart._(
      parts,
      room,
      Float64List.fromList([
        ux, uy, uz, //
        ny * uz - nz * uy, nz * ux - nx * uz, nx * uy - ny * ux,
        nx, ny, nz,
      ]),
      Float64List(3),
    );
    var x0 = 1e30, x1 = -1e30, y0 = 1e30, y1 = -1e30;
    for (final p in parts) {
      final o = p * 9;
      final q = c._corners(t, p);
      for (var k = 0; k < 6; k += 2) {
        x0 = math.min(x0, q[k]);
        x1 = math.max(x1, q[k]);
        y0 = math.min(y0, q[k + 1]);
        y1 = math.max(y1, q[k + 1]);
      }
      c.area +=
          ((q[2] - q[0]) * (q[5] - q[1]) - (q[4] - q[0]) * (q[3] - q[1]))
              .abs() /
          2;
      if (p == parts.first) {
        c.at[2] = t[o] * nx + t[o + 1] * ny + t[o + 2] * nz;
      }
    }
    c.at[0] = x0;
    c.at[1] = y0;
    c.long = math.max(1e-4, x1 - x0);
    c.high = math.max(1e-4, y1 - y0);
    return c;
  }

  void _cut(double pitch) {
    columns = math.min(1000, math.max(2, (long / pitch).ceil() + 1));
    rows = math.min(1000, math.max(2, (high / pitch).ceil() + 1));
    stepX = long / (columns - 1);
    stepY = high / (rows - 1);
  }

  /// Coins d'un triangle dans la grille, en mètres.
  Float64List _corners(Float64List t, int p) {
    final o = p * 9, out = Float64List(6);
    for (var k = 0; k < 3; k++) {
      final x = t[o] + (k == 0 ? 0 : t[o + k * 3]);
      final y = t[o + 1] + (k == 0 ? 0 : t[o + k * 3 + 1]);
      final z = t[o + 2] + (k == 0 ? 0 : t[o + k * 3 + 2]);
      final (a, b) = flat(x, y, z);
      out[k * 2] = a;
      out[k * 2 + 1] = b;
    }
    return out;
  }

  /// Coordonnées dans la face, en mètres depuis son coin.
  (double, double) flat(double x, double y, double z) => (
    x * ax[0] + y * ax[1] + z * ax[2] - at[0],
    x * ax[3] + y * ax[4] + z * ax[5] - at[1],
  );

  /// Appelle [found] pour chaque mesure utile : colonne, rangée, et le point
  /// de la face qui en est le plus proche, un peu à l'écart de ses bords.
  void measures(TraceScene s, void Function(int column, int row, V3 at) found) {
    final n = columns * rows;
    final near = Float64List(n)..fillRange(0, n, 1e30);
    final px = Float64List(n), py = Float64List(n);
    final reach = math.max(stepX, stepY) * 1.1;
    for (final p in parts) {
      final q = _corners(s.tri, p);
      double low(int k) => math.min(q[k], math.min(q[k + 2], q[k + 4]));
      double top(int k) => math.max(q[k], math.max(q[k + 2], q[k + 4]));
      final i0 = math.max(0, ((low(0) - reach) / stepX).ceil());
      final i1 = math.min(columns - 1, ((top(0) + reach) / stepX).floor());
      final j0 = math.max(0, ((low(1) - reach) / stepY).ceil());
      final j1 = math.min(rows - 1, ((top(1) + reach) / stepY).floor());
      final mx = (q[0] + q[2] + q[4]) / 3, my = (q[1] + q[3] + q[5]) / 3;
      final turn =
          (q[2] - q[0]) * (q[5] - q[1]) - (q[4] - q[0]) * (q[3] - q[1]);
      for (var j = j0; j <= j1; j++) {
        for (var i = i0; i <= i1; i++) {
          final x = i * stepX, y = j * stepY;
          var inside = true, best = 1e30, bx = x, by = y;
          for (var e = 0; e < 6; e += 2) {
            final f = (e + 2) % 6;
            final ex = q[f] - q[e], ey = q[f + 1] - q[e + 1];
            final wx = x - q[e], wy = y - q[e + 1];
            if ((ex * wy - ey * wx) * turn < 0) inside = false;
            final l = ex * ex + ey * ey;
            final u = l < 1e-14
                ? 0.0
                : ((wx * ex + wy * ey) / l).clamp(0.0, 1.0);
            final cx = q[e] + ex * u, cy = q[e + 1] + ey * u;
            final d = (cx - x) * (cx - x) + (cy - y) * (cy - y);
            if (d < best) (best, bx, by) = (d, cx, cy);
          }
          final k = j * columns + i;
          final d = inside ? 0.0 : best;
          if (d >= near[k] || d > reach * reach) continue;
          near[k] = d;
          if (inside) {
            px[k] = x;
            py[k] = y;
          } else {
            // Un peu en dedans du bord, sans sortir d'une face étroite.
            final dx = mx - bx, dy = my - by;
            final l = math.sqrt(dx * dx + dy * dy);
            final m = l < 1e-9 ? 0.0 : math.min(.01, l * .4) / l;
            px[k] = bx + dx * m;
            py[k] = by + dy * m;
          }
        }
      }
    }
    // Les bords de la face touchent souvent un mur : on s'en écarte.
    final ex = math.min(.012, long * .3), ey = math.min(.012, high * .3);
    for (var k = 0; k < n; k++) {
      if (near[k] > 1e29) continue;
      final a = px[k].clamp(ex, long - ex) + at[0];
      final b = py[k].clamp(ey, high - ey) + at[1];
      final c = at[2] + .004;
      found(
        k % columns,
        k ~/ columns,
        V3(
          a * ax[0] + b * ax[3] + c * ax[6],
          a * ax[1] + b * ax[4] + c * ax[7],
          a * ax[2] + b * ax[5] + c * ax[8],
        ),
      );
    }
  }
}
