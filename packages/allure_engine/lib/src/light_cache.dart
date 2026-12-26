import 'dart:typed_data';

/// Lumière déjà connue de la scène, relue là où frappe un rayon : un seul
/// rebond suffit alors pour tenir compte de tous les suivants, sans grain.
class LightCache {
  /// [cells] : point et normale de chaque cellule; [light] : sa lumière;
  /// [roomOf] : pièce d'un point, pour ne pas mêler deux pièces voisines.
  LightCache(this.cells, this.light, this.roomOf) {
    for (var i = 0; i * 6 < cells.length; i++) {
      final o = i * 6;
      final room = roomOf(cells[o], cells[o + 1], cells[o + 2]);
      final d = _facing(cells[o + 3], cells[o + 4], cells[o + 5]);
      (_grid[_slot(
                _at(cells[o], _wide),
                _at(cells[o + 1], _wide),
                _at(cells[o + 2], _wide),
                d,
                room,
              )] ??=
              [])
          .add(i);
      final s = _mean[room + 1] ??= Float64List(4);
      s[0] += light[i * 3];
      s[1] += light[i * 3 + 1];
      s[2] += light[i * 3 + 2];
      s[3]++;
    }
  }

  final Float32List cells, light;
  final int Function(double x, double y, double z) roomOf;

  static const _wide = .5, _fine = .2;
  final _grid = <int, List<int>>{};
  final _mean = <int, Float64List>{};
  final _known = <int, int>{};
  final _values = <double>[];

  /// Résultat de [read].
  double r = 0, g = 0, b = 0;

  static int _at(double v, double step) =>
      (v.clamp(-300.0, 300.0) / step).floor();

  static int _facing(double x, double y, double z) {
    final a = x.abs(), b = y.abs(), c = z.abs();
    if (a >= b && a >= c) return x > 0 ? 0 : 1;
    if (b >= c) return y > 0 ? 2 : 3;
    return z > 0 ? 4 : 5;
  }

  static int _slot(int x, int y, int z, int facing, int room) =>
      ((x + 2048) << 40) |
      ((y + 2048) << 26) |
      ((z + 2048) << 12) |
      (facing << 9) |
      ((room + 1) & 511);

  /// Lit la lumière au point (x, y, z) d'une surface de normale (nx, ny, nz).
  void read(
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    int room,
  ) {
    final d = _facing(nx, ny, nz);
    final fx = _at(x, _fine), fy = _at(y, _fine), fz = _at(z, _fine);
    final key = _slot(fx, fy, fz, d, room);
    var at = _known[key];
    if (at == null) {
      at = _values.length;
      _known[key] = at;
      _find((fx + .5) * _fine, (fy + .5) * _fine, (fz + .5) * _fine, d, room);
      _values
        ..add(r)
        ..add(g)
        ..add(b);
      return;
    }
    r = _values[at];
    g = _values[at + 1];
    b = _values[at + 2];
  }

  /// Moyenne des cellules proches de même orientation et de même pièce.
  void _find(double x, double y, double z, int facing, int room) {
    var w = 0.0;
    r = g = b = 0;
    final gx = _at(x, _wide), gy = _at(y, _wide), gz = _at(z, _wide);
    for (var i = gx - 1; i <= gx + 1; i++) {
      for (var j = gy - 1; j <= gy + 1; j++) {
        for (var k = gz - 1; k <= gz + 1; k++) {
          final list = _grid[_slot(i, j, k, facing, room)];
          if (list == null) continue;
          final skip = 1 + list.length ~/ 40;
          for (var n = 0; n < list.length; n += skip) {
            final c = list[n], o = c * 6;
            final dx = cells[o] - x, dy = cells[o + 1] - y;
            final dz = cells[o + 2] - z;
            // Un écart le long de la normale compte triple : autre surface.
            final off = facing < 2
                ? dx
                : facing < 4
                ? dy
                : dz;
            final d2 = dx * dx + dy * dy + dz * dz + 8 * off * off;
            final q = 1 / (d2 + .01);
            final e = q * q;
            w += e;
            r += light[c * 3] * e;
            g += light[c * 3 + 1] * e;
            b += light[c * 3 + 2] * e;
          }
        }
      }
    }
    if (w <= 0) {
      final m = _mean[room + 1];
      if (m == null) return;
      r = m[0];
      g = m[1];
      b = m[2];
      w = m[3];
    }
    r /= w;
    g /= w;
    b /= w;
  }
}
