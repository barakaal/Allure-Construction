import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'mesh.dart';
import 'tracer.dart';

/// Suite de triangles à dessiner d'un trait. [host] : mur porteur, qu'une vue
/// peut escamoter.
@immutable
class MeshRange {
  const MeshRange(this.first, this.count, {this.host, this.glass = false});
  final int first, count;
  final String? host;
  final bool glass;
}

/// Scène réaliste mise en forme pour la puce graphique : grands triangles
/// découpés, sommets partagés, lumière indirecte à calculer par cellule.
class RealMesh {
  RealMesh._(
    this.vertices,
    this.index,
    this.ranges,
    this.cellOf,
    this.cells,
    this.keys,
    this.low,
    this.high,
  );

  /// Par sommet : position (3), normale repliée, trame (2), couleur repliée,
  /// matière repliée, pas de la trame.
  static const stride = 9;
  final Float32List vertices;
  final Uint32List index;
  final List<MeshRange> ranges;

  /// Cellule de lumière de chaque sommet.
  final Int32List cellOf;

  /// Par cellule : point de mesure (3) et normale (3).
  final Float32List cells;

  /// Repère stable de chaque cellule, d'une version du plan à la suivante.
  final Int64List keys;

  /// Boîte de la maison, sans le terrain.
  final V3 low, high;

  int get triangles => index.length ~/ 3;
  int get cellCount => cells.length ~/ 6;

  /// [step] : plus grande arête près de la maison, en mètres.
  static RealMesh of(TraceScene s, {double step = .3}) {
    final n = s.triangles, tri = s.tri;
    bool land(int i) => s.surfaces[s.mats[i]].matter == Matter.grass;
    final lo = [1e30, 1e30, 1e30], hi = [-1e30, -1e30, -1e30];
    for (var i = 0; i < n; i++) {
      if (land(i)) continue;
      for (var c = 0; c < 3; c++) {
        for (var a = 0; a < 3; a++) {
          final v = tri[i * 9 + a] + (c == 0 ? 0 : tri[i * 9 + c * 3 + a]);
          lo[a] = math.min(lo[a], v);
          hi[a] = math.max(hi[a], v);
        }
      }
    }
    if (lo[0] > hi[0]) {
      lo.fillRange(0, 3, -1);
      hi.fillRange(0, 3, 1);
    }

    /// Distance au sol jusqu'à la maison.
    double away(double x, double y) {
      final dx = math.max(0.0, math.max(lo[0] - x, x - hi[0]));
      final dy = math.max(0.0, math.max(lo[1] - y, y - hi[1]));
      return math.sqrt(dx * dx + dy * dy);
    }

    // Murs d'abord groupés par porteur, vitrages à la fin.
    final order = List.generate(n, (i) => i);
    int rank(int i) =>
        s.hosts[i] +
        (s.surfaces[s.mats[i]].matter == Matter.glass ? s.names.length + 1 : 0);
    order.sort((a, b) {
      final k = rank(a).compareTo(rank(b));
      return k != 0 ? k : a.compareTo(b);
    });

    final verts = _Floats(1 << 16), cells = _Floats(1 << 14);
    final index = <int>[], cellOf = <int>[], keys = <int>[];
    final sum = _Floats(1 << 13); // centre des triangles voisins, et nombre
    final seen = <(double, double, double, double, double, double, int), int>{};
    final cellAt = <int, int>{};
    final ranges = <MeshRange>[];
    final a = Float64List(8), b = Float64List(8), c = Float64List(8);

    int cell(Float64List v, double cx, double cy, double cz) {
      final far = away(v[0], v[1]) > 12;
      // Au loin, le terrain ne voit que le ciel : une seule mesure suffit.
      int q(double x) => (x * 20).round() & 0xFFFF;
      int m(double x) => (x * 2).round() + 2;
      final key = far
          ? -1
          : (q(v[0]) << 41) |
                (q(v[1]) << 25) |
                (q(v[2]) << 9) |
                (m(v[3]) * 25 + m(v[4]) * 5 + m(v[5]));
      final id = cellAt[key] ??= () {
        final k = keys.length;
        keys.add(key);
        for (var i = 0; i < 6; i++) {
          cells.add(v[i]);
        }
        for (var i = 0; i < 4; i++) {
          sum.add(0);
        }
        return k;
      }();
      sum.data[id * 4] += cx;
      sum.data[id * 4 + 1] += cy;
      sum.data[id * 4 + 2] += cz;
      sum.data[id * 4 + 3]++;
      return id;
    }

    int vertex(Float64List v, int mat, Surface m, V3 mid) {
      final l = math.sqrt(v[3] * v[3] + v[4] * v[4] + v[5] * v[5]) + 1e-20;
      final nx = v[3] / l, ny = v[4] / l, nz = v[5] / l;
      final fold = foldNormal(nx, ny, nz);
      return seen[(v[0], v[1], v[2], fold, v[6], v[7], mat)] ??= () {
        final id = verts.length ~/ stride;
        verts
          ..add(v[0])
          ..add(v[1])
          ..add(v[2])
          ..add(fold)
          ..add(v[6])
          ..add(v[7])
          ..add(foldColor(m.r, m.g, m.b))
          ..add(m.matter.index + 32.0 * (m.seed & 1023))
          ..add(m.scale);
        v[3] = nx;
        v[4] = ny;
        v[5] = nz;
        cellOf.add(cell(v, mid.x, mid.y, mid.z));
        return id;
      }();
    }

    void emit(Float64List a, Float64List b, Float64List c, int mat, int deep) {
      double span(Float64List p, Float64List q) {
        final x = p[0] - q[0], y = p[1] - q[1], z = p[2] - q[2];
        return math.sqrt(x * x + y * y + z * z);
      }

      // On coupe la plus longue arête. La règle ne dépend que d'elle : deux
      // voisins la coupent au même point et rien ne s'ouvre.
      final ab = span(a, b), bc = span(b, c), ca = span(c, a);
      final most = math.max(ab, math.max(bc, ca));
      if (most > step && deep < 24) {
        final m = Float64List(8);
        final (p, q, r) = most == ab
            ? (a, b, c)
            : most == bc
            ? (b, c, a)
            : (c, a, b);
        for (var i = 0; i < 8; i++) {
          m[i] = (p[i] + q[i]) / 2;
        }
        emit(p, m, r, mat, deep + 1);
        emit(m, q, r, mat, deep + 1);
        return;
      }
      final m = s.surfaces[mat];
      final mid = V3(
        (a[0] + b[0] + c[0]) / 3,
        (a[1] + b[1] + c[1]) / 3,
        (a[2] + b[2] + c[2]) / 3,
      );
      index
        ..add(vertex(Float64List.fromList(a), mat, m, mid))
        ..add(vertex(Float64List.fromList(b), mat, m, mid))
        ..add(vertex(Float64List.fromList(c), mat, m, mid));
    }

    var from = 0;
    // Terrain : trame fine sous la maison, de plus en plus large au loin.
    List<double> lines(double lo, double hi) {
      final out = <double>[], from = lo - .6, to = hi + .6;
      final count = math.max(1, ((to - from) / step).ceil());
      for (var i = 0; i <= count; i++) {
        out.add(from + (to - from) * i / count);
      }
      for (var d = step * 1.4; d < 1500; d *= 1.4) {
        out
          ..insert(0, out.first - d)
          ..add(out.last + d);
      }
      return out;
    }

    // Le terrain peut être percé au-dessus d'un sous-sol.
    final turf = [
      for (var i = 0; i < n; i++)
        if (land(i)) i * 9,
    ];
    bool grass(double x, double y) {
      if (turf.length <= 2) return true;
      for (final i in turf) {
        final px = x - tri[i], py = y - tri[i + 1];
        final ax = tri[i + 3], ay = tri[i + 4], bx = tri[i + 6];
        final by = tri[i + 7], k = ax * by - ay * bx;
        if (k.abs() < 1e-9) continue;
        final u = (px * by - py * bx) / k, v = (ax * py - ay * px) / k;
        if (u >= 0 && v >= 0 && u + v <= 1) return true;
      }
      return false;
    }

    void ground(int i) {
      final z = tri[i * 9 + 2], xs = lines(lo[0], hi[0]);
      final ys = lines(lo[1], hi[1]);
      Float64List at(int x, int y) =>
          Float64List.fromList([xs[x], ys[y], z, 0, 0, 1, xs[x], ys[y]]);
      for (var y = 0; y + 1 < ys.length; y++) {
        for (var x = 0; x + 1 < xs.length; x++) {
          final p = at(x, y), q = at(x + 1, y + 1);
          if (!grass((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)) continue;
          emit(p, at(x + 1, y), q, s.mats[i], 99);
          emit(p, q, at(x, y + 1), s.mats[i], 99);
        }
      }
    }

    var soil = false;
    for (var k = 0; k < n; k++) {
      final i = order[k];
      if (land(i)) {
        if (!soil) ground(i);
        soil = true;
        continue;
      }
      for (var x = 0; x < 3; x++) {
        a[x] = tri[i * 9 + x];
        b[x] = a[x] + tri[i * 9 + 3 + x];
        c[x] = a[x] + tri[i * 9 + 6 + x];
        a[3 + x] = s.normals[i * 9 + x];
        b[3 + x] = s.normals[i * 9 + 3 + x];
        c[3 + x] = s.normals[i * 9 + 6 + x];
      }
      for (var x = 0; x < 2; x++) {
        a[6 + x] = s.uvs[i * 6 + x];
        b[6 + x] = s.uvs[i * 6 + 2 + x];
        c[6 + x] = s.uvs[i * 6 + 4 + x];
      }
      emit(a, b, c, s.mats[i], 0);
      if (k + 1 == n || rank(order[k + 1]) != rank(i)) {
        final h = s.hosts[i];
        ranges.add(
          MeshRange(
            from,
            index.length - from,
            host: h == 0 ? null : s.names[h - 1],
            glass: s.surfaces[s.mats[i]].matter == Matter.glass,
          ),
        );
        from = index.length;
      }
    }

    if (from < index.length) {
      ranges.add(MeshRange(from, index.length - from));
    }

    // Le point de mesure s'écarte des arêtes et de la surface, pour ne pas
    // tomber dans le mur voisin.
    final points = cells.done, near = sum.data;
    for (var k = 0; k < keys.length; k++) {
      final t = near[k * 4 + 3];
      final dx = near[k * 4] / t - points[k * 6];
      final dy = near[k * 4 + 1] / t - points[k * 6 + 1];
      final dz = near[k * 4 + 2] / t - points[k * 6 + 2];
      final l = math.sqrt(dx * dx + dy * dy + dz * dz);
      final q = l < 1e-9 ? 0.0 : math.min(.04, l * .4) / l;
      points[k * 6] += dx * q + points[k * 6 + 3] * .004;
      points[k * 6 + 1] += dy * q + points[k * 6 + 4] * .004;
      points[k * 6 + 2] += dz * q + points[k * 6 + 5] * .004;
    }
    return RealMesh._(
      verts.done,
      Uint32List.fromList(index),
      ranges,
      Int32List.fromList(cellOf),
      points,
      Int64List.fromList(keys),
      V3(lo[0], lo[1], lo[2]),
      V3(hi[0], hi[1], hi[2]),
    );
  }

  /// Lumière de chaque sommet, d'après celle des cellules (3 par cellule).
  Float32List spread(Float32List light) {
    final out = Float32List(cellOf.length * 3);
    for (var i = 0; i < cellOf.length; i++) {
      final c = cellOf[i] * 3;
      out[i * 3] = light[c];
      out[i * 3 + 1] = light[c + 1];
      out[i * 3 + 2] = light[c + 2];
    }
    return out;
  }

  /// Adoucit la lumière entre cellules proches et de même orientation : le
  /// grain du tirage disparaît, les dégradés restent.
  ///
  /// La couleur, plus bruitée que la luminosité, est lissée plus largement.
  Float32List soften(Float32List light, double reach, Float32List trust) {
    final fine = smooth(light, reach, trust);
    final wide = smooth(light, reach * 2.2, trust);
    for (var i = 0; i < fine.length; i += 3) {
      final a = fine[i] + fine[i + 1] + fine[i + 2];
      final b = wide[i] + wide[i + 1] + wide[i + 2];
      if (b <= 0) continue;
      for (var c = 0; c < 3; c++) {
        fine[i + c] = wide[i + c] * a / b;
      }
    }
    return fine;
  }

  /// Voir [soften]. [trust] : poids de chaque cellule; une cellule enfouie (0)
  /// ne compte pas et se règle sur ses voisines.
  Float32List smooth(Float32List light, double reach, [Float32List? trust]) {
    final n = cellCount, grid = <int, List<int>>{};
    int slot(int x, int y, int z) =>
        ((x & 0x1FFFFF) << 42) | ((y & 0x1FFFFF) << 21) | (z & 0x1FFFFF);
    int at(double v) => (v / reach).floor();
    for (var i = 0; i < n; i++) {
      if (trust != null && trust[i] <= 0) continue;
      (grid[slot(
                at(cells[i * 6]),
                at(cells[i * 6 + 1]),
                at(cells[i * 6 + 2]),
              )] ??=
              [])
          .add(i);
    }
    final out = Float32List(n * 3), r2 = reach * reach, lost = <int>[];
    for (var i = 0; i < n; i++) {
      final x = cells[i * 6], y = cells[i * 6 + 1], z = cells[i * 6 + 2];
      final nx = cells[i * 6 + 3], ny = cells[i * 6 + 4], nz = cells[i * 6 + 5];
      final gx = at(x), gy = at(y), gz = at(z);
      final own = trust?[i] ?? 1;
      var w = 0.0, r = 0.0, g = 0.0, b = 0.0, tests = 0;
      for (var a = gx - 1; a <= gx + 1; a++) {
        for (var c = gy - 1; c <= gy + 1; c++) {
          for (var d = gz - 1; d <= gz + 1; d++) {
            final list = grid[slot(a, c, d)];
            if (list == null) continue;
            // Un feuillage dense n'a pas besoin de tous ses voisins.
            final skip = 1 + list.length ~/ 24;
            for (var k = i % skip; k < list.length && tests < 400; k += skip) {
              tests++;
              final j = list[k], j6 = j * 6;
              final dx = cells[j6] - x, dy = cells[j6 + 1] - y;
              final dz = cells[j6 + 2] - z, d2 = dx * dx + dy * dy + dz * dz;
              if (d2 >= r2) continue;
              final f =
                  nx * cells[j6 + 3] + ny * cells[j6 + 4] + nz * cells[j6 + 5];
              if (f < .8) continue;
              // Même face : le voisin doit rester dans le plan.
              final off = (dx * nx + dy * ny + dz * nz).abs();
              if (off > reach * .3) continue;
              final q = 1 - d2 / r2, k3 = q * q;
              w += k3;
              r += light[j * 3] * k3;
              g += light[j * 3 + 1] * k3;
              b += light[j * 3 + 2] * k3;
            }
          }
        }
      }
      if (own <= 0 && w <= 0) {
        lost.add(i);
        continue;
      }
      w += own;
      r += light[i * 3] * own;
      g += light[i * 3 + 1] * own;
      b += light[i * 3 + 2] * own;
      out[i * 3] = r / w;
      out[i * 3 + 1] = g / w;
      out[i * 3 + 2] = b / w;
    }
    // Un point enfoui sans voisin sur sa face prend une teinte plutôt sombre de ce qui l'entoure :
    // au pied d'un meuble elle passe pour son ombre, à un joint de mur elle
    // ne se voit pas.
    final around = <(double, int)>[];
    for (final i in lost) {
      final x = cells[i * 6], y = cells[i * 6 + 1], z = cells[i * 6 + 2];
      around.clear();
      for (var size = 1; size <= 3 && around.isEmpty; size++) {
        for (var a = at(x) - size; a <= at(x) + size; a++) {
          for (var c = at(y) - size; c <= at(y) + size; c++) {
            for (var d = at(z) - size; d <= at(z) + size; d++) {
              final list = grid[slot(a, c, d)];
              if (list == null) continue;
              for (var k = 0; k < list.length; k += 1 + list.length ~/ 24) {
                final j = list[k] * 3;
                around.add((out[j] + out[j + 1] + out[j + 2], j));
              }
            }
          }
        }
      }
      if (around.isEmpty) continue;
      around.sort((a, b) => a.$1.compareTo(b.$1));
      final j = around[(around.length * .35).toInt()].$2;
      out.setRange(i * 3, i * 3 + 3, out, j);
    }
    return out;
  }
}

/// Normale unitaire repliée sur un octaèdre : deux nombres de 12 bits en un.
double foldNormal(double x, double y, double z) {
  final l = x.abs() + y.abs() + z.abs();
  var u = x / l, v = y / l;
  if (z < 0) {
    final a = (1 - v.abs()) * (u < 0 ? -1 : 1);
    final b = (1 - u.abs()) * (v < 0 ? -1 : 1);
    u = a;
    v = b;
  }
  int q(double t) => ((t * .5 + .5) * 4094).round();
  return (q(u) + 4096 * q(v)).toDouble();
}

/// Réflectance linéaire repliée, racine carrée sur 8 bits par canal.
double foldColor(double r, double g, double b) {
  int q(double t) => (math.sqrt(t.clamp(0.0, 1.0)) * 255).round();
  return (q(r) + 256 * q(g) + 65536 * q(b)).toDouble();
}

class _Floats {
  _Floats(int size) : data = Float32List(size);
  Float32List data;
  int length = 0;
  void add(double v) {
    if (length == data.length) {
      data = Float32List(length * 2)..setAll(0, data);
    }
    data[length++] = v;
  }

  Float32List get done =>
      Float32List.fromList(Float32List.sublistView(data, 0, length));
}
