import 'dart:math' as math;

import 'mesh.dart';
import 'tracer.dart';

V3 _unit(V3 v) => v * (1 / math.max(1e-12, v.length));

/// Formes courbes du mode réel : pièces tournées, tubes, coussins, coques et
/// feuilles. Les points sont en mètres dans le repère de l'objet : x vers la
/// droite, y vers le dos, z vers le haut, origine au centre du bas.
class Sculpt {
  Sculpt(this.soup, this.at, this.dir);
  final Soup soup;
  final V3 Function(double x, double y, double z) at;
  final V3 Function(V3 n) dir;

  /// Nappe de [nu] × [nv] carreaux. La normale sort du côté du/du × dv; [flip]
  /// la retourne. La trame suit les longueurs réelles, sauf si [uv] la donne.
  void sheet(
    int nu,
    int nv,
    V3 Function(double u, double v) f,
    int mat, {
    bool loop = false,
    bool flip = false,
    (double, double) Function(double u, double v)? uv,
  }) {
    final p = [
      for (var j = 0; j <= nv; j++)
        [for (var i = 0; i <= nu; i++) f(i / nu, j / nv)],
    ];
    if (loop) {
      for (final row in p) {
        row[nu] = row[0];
      }
    }
    final n = [
      for (var j = 0; j <= nv; j++)
        [
          for (var i = 0; i <= nu; i++)
            () {
              final a = loop && i == 0 ? nu - 1 : math.max(0, i - 1);
              final b = loop && i == nu ? 1 : math.min(nu, i + 1);
              for (var k = 0; k <= nv; k++) {
                // Au pôle d'une forme fermée, la rangée voisine donne la pente.
                final r = j + (j * 2 > nv ? -k : k);
                if (r < 0 || r > nv) break;
                final du = p[r][b] - p[r][a];
                final dv = p[math.min(nv, r + 1)][i] - p[math.max(0, r - 1)][i];
                final c = du.cross(dv);
                if (c.length > 1e-12) return dir(_unit(c) * (flip ? -1 : 1));
              }
              return dir(const V3(0, 0, 1));
            }(),
        ],
    ];
    final su = List.filled(nu + 1, 0.0), sv = List.filled(nv + 1, 0.0);
    final mid = p[nv ~/ 2];
    for (var i = 1; i <= nu; i++) {
      su[i] = su[i - 1] + (mid[i] - mid[i - 1]).length;
    }
    for (var j = 1; j <= nv; j++) {
      sv[j] = sv[j - 1] + (p[j][nu ~/ 3] - p[j - 1][nu ~/ 3]).length;
    }
    (double, double) w(int i, int j) =>
        uv == null ? (sv[j], su[i]) : uv(i / nu, j / nv);
    V3 g(V3 q) => at(q.x, q.y, q.z);
    for (var j = 0; j < nv; j++) {
      for (var i = 0; i < nu; i++) {
        final q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)];
        for (final (a, b, c) in const [(0, 1, 2), (0, 2, 3)]) {
          final (ai, aj) = q[a];
          final (bi, bj) = q[b];
          final (ci, cj) = q[c];
          final x = p[aj][ai], y = p[bj][bi], z = p[cj][ci];
          if ((y - x).cross(z - x).length < 1e-10) continue;
          soup.tri(
            mat,
            g(x),
            g(y),
            g(z),
            n[aj][ai],
            n[bj][bi],
            n[cj][ci],
            w(ai, aj),
            w(bi, bj),
            w(ci, cj),
          );
        }
      }
    }
  }

  /// Pièce tournée autour de la verticale (cx, cy). [profile] : (rayon,
  /// hauteur), du bas vers le haut par l'extérieur; un angle vif y reste vif.
  void turn(
    List<(double, double)> profile,
    int mat, {
    double cx = 0,
    double cy = 0,
    int sides = 28,
    (double, double) Function(double u, double v)? uv,
  }) {
    var from = 0;
    for (var k = 1; k < profile.length; k++) {
      var sharp = k + 1 == profile.length;
      if (!sharp) {
        final (ax, az) = profile[k - 1];
        final (bx, bz) = profile[k];
        final (dx, dz) = profile[k + 1];
        final a = math.atan2(bz - az, bx - ax),
            b = math.atan2(dz - bz, dx - bx);
        final t = (b - a).abs();
        sharp = math.min(t, 2 * math.pi - t) > .75;
      }
      if (!sharp) continue;
      final part = profile.sublist(from, k + 1), n = part.length - 1;
      sheet(
        sides,
        n,
        (u, v) {
          final (r, z) = part[(v * n).round()];
          final a = 2 * math.pi * u;
          return V3(cx + math.cos(a) * r, cy + math.sin(a) * r, z);
        },
        mat,
        loop: true,
        uv: uv,
      );
      from = k;
    }
  }

  /// Anneaux superposés, du bas vers le haut par l'extérieur : hauteur, centre
  /// selon y, demi-axes, et exposant (2 = ellipse, 8 = rectangle arrondi).
  void loft(
    List<(double z, double cy, double rx, double ry, double power)> rings,
    int mat, {
    double cx = 0,
    int sides = 40,
  }) {
    double bend(double c, double p) =>
        (c < 0 ? -1 : 1) * math.pow(c.abs(), 2 / p).toDouble();
    sheet(
      sides,
      rings.length - 1,
      (u, v) {
        final (z, cy, rx, ry, p) = rings[(v * (rings.length - 1)).round()];
        final a = 2 * math.pi * u;
        return V3(
          cx + rx * bend(math.cos(a), p),
          cy + ry * bend(math.sin(a), p),
          z,
        );
      },
      mat,
      loop: true,
    );
  }

  /// Tube le long de [path], de rayon [r0] à [r1].
  void tube(
    List<V3> path,
    double r0,
    int mat, {
    double? r1,
    int sides = 8,
    bool closed = false,
  }) {
    final n = path.length - 1, end = r1 ?? r0;
    final a = <V3>[], b = <V3>[];
    var last = const V3(0, 0, 0);
    for (var i = 0; i <= n; i++) {
      final before = closed && i == 0 ? n - 1 : math.max(0, i - 1);
      final after = closed && i == n ? 1 : math.min(n, i + 1);
      final t = _unit(path[after] - path[before]);
      // Le repère tourne le moins possible d'un point au suivant.
      var e = i == 0
          ? (t.z.abs() < .9 ? const V3(0, 0, 1) : const V3(1, 0, 0))
          : last;
      e = _unit(e - t * e.dot(t));
      last = e;
      a.add(e);
      b.add(t.cross(e));
    }
    sheet(
      sides,
      n,
      (u, v) {
        final i = (v * n).round(), q = 2 * math.pi * u;
        final r = r0 + (end - r0) * v;
        return path[i] + a[i] * (math.cos(q) * r) + b[i] * (math.sin(q) * r);
      },
      mat,
      loop: true,
    );
  }

  /// Courbe douce par trois points de contrôle.
  static List<V3> arc(V3 a, V3 b, V3 c, [int n = 8]) => [
    for (var i = 0; i <= n; i++)
      a * math.pow(1 - i / n, 2).toDouble() +
          b * (2 * (1 - i / n) * i / n) +
          c * math.pow(i / n, 2).toDouble(),
  ];

  /// Boule, écrasée au besoin.
  void ball(V3 c, double rx, double ry, double rz, int mat, {int sides = 16}) =>
      sheet(
        sides,
        sides ~/ 2,
        (u, v) {
          final a = 2 * math.pi * u, b = math.pi * (v - .5);
          return V3(
            c.x + rx * math.cos(a) * math.cos(b),
            c.y + ry * math.sin(a) * math.cos(b),
            c.z + rz * math.sin(b),
          );
        },
        mat,
        loop: true,
      );

  /// Coussin : deux toiles bombées cousues au bord et un passepoil. [x] et [y]
  /// portent ses demi-côtés; [thick] est sa demi-épaisseur au centre.
  void pillow(
    V3 centre,
    V3 x,
    V3 y,
    double thick,
    int mat, {
    int? welt,
    double pinch = .06,
    double full = .42,
    int seed = 1,
    int cuts = 12,
    double bow = 0,
  }) {
    final rng = math.Random(seed);
    final p1 = rng.nextDouble() * 6, p2 = rng.nextDouble() * 6;
    final out = _unit(x.cross(y));
    double ease(double t) => math.sin((t - .5) * math.pi);
    V3 seam(double a, double b) =>
        centre +
        x * (a * (1 - pinch * (1 - b * b))) +
        y * (b * (1 - pinch * (1 - a * a))) +
        out * (bow * (1 - a * a));
    for (final side in [1.0, -1.0]) {
      sheet(
        cuts,
        cuts,
        (u, v) {
          final a = ease(u), b = ease(v);
          final h = math
              .pow(math.max(0.0, (1 - a * a) * (1 - b * b)), full)
              .toDouble();
          // Plis qui partent des coins, et léger affaissement.
          final fold =
              .06 * math.sin(5 * a * b + p1) * (a * a + b * b) * .5 +
              .04 * math.sin(3 * a + p2) * math.cos(2.6 * b + p1);
          return seam(a, b) + out * (side * thick * h * (1 + fold));
        },
        mat,
        flip: side < 0,
      );
    }
    if (welt == null) return;
    const n = 40;
    tube(
      [
        for (var i = 0; i <= n; i++)
          () {
            final t = 4 * (i % n) / n, k = t.floor();
            final e = ease(t - k);
            return switch (k) {
              0 => seam(e, -1),
              1 => seam(1, e),
              2 => seam(-e, 1),
              _ => seam(-1, -e),
            };
          }(),
      ],
      .0045,
      welt,
      sides: 5,
      closed: true,
    );
  }

  /// Passepoil d'un coussin d'assise : rectangle aux coins arrondis, à plat.
  void piping(
    double x0,
    double x1,
    double y0,
    double y1,
    double z,
    double r,
    int mat,
  ) {
    final path = <V3>[];
    for (final (cx, cy, from) in [
      (x1 - r, y0 + r, -90.0),
      (x1 - r, y1 - r, 0.0),
      (x0 + r, y1 - r, 90.0),
      (x0 + r, y0 + r, 180.0),
    ]) {
      for (var k = 0; k <= 3; k++) {
        final a = (from + 30 * k) * math.pi / 180;
        path.add(V3(cx + r * math.cos(a), cy + r * math.sin(a), z));
      }
    }
    path.add(path.first);
    tube(path, .0042, mat, sides: 5, closed: true);
  }

  int _leafId = 0;

  /// Feuille pliée le long de sa nervure, qui part de [from] vers [to] et
  /// retombe de [droop] mètres.
  void leaf(
    V3 from,
    V3 to,
    double width,
    int mat, {
    double droop = 0,
    double fold = .25,
    int cuts = 7,
    int across = 2,
    double ripple = 0,
    double widest = .45,
  }) {
    final id = _leafId++ % 97;
    final along = to - from;
    var side = along.cross(const V3(0, 0, 1));
    if (side.length < 1e-6) side = const V3(1, 0, 0);
    side = _unit(side);
    final up = _unit(side.cross(along));
    sheet(
      across,
      cuts,
      (u, v) {
        final a = 2 * u - 1;
        // Contour : étroit au pétiole, large, puis pointu.
        final k = v < widest
            ? math.sin(v / widest * math.pi / 2)
            : math.cos((v - widest) / (1 - widest) * math.pi / 2);
        final w = width / 2 * math.pow(math.max(0.0, k), .8).toDouble();
        return from +
            along * v +
            side * (a * w) +
            // Limbe creusé, bord un peu ondulé.
            up *
                (a.abs() * w * fold +
                    a * a * ripple * width * math.sin(v * 19 + id + a)) -
            V3(0, 0, droop * v * v);
      },
      mat,
      uv: (u, v) => (id + v * .98, 2 * u - 1),
    );
  }
}
