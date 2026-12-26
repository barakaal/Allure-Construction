import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'items.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';

bool isStairs(String type) => type.startsWith('stairs');

/// Hauteur de marche visée au départ : hypothèse modifiable (7 1/2 po),
/// sans vérification d'un code.
final Rational targetRiser = Quantity.of('15/2', Unit.inch).si;

/// Marches d'un escalier, déduites de sa hauteur. Géométrie seulement :
/// aucune conformité n'est vérifiée.
@immutable
class StairLayout {
  const StairLayout(this.risers, this.riser, this.treads, this.run);

  /// Contremarches, dont la dernière arrive au plancher du dessus.
  final int risers;
  final Rational riser;

  /// Marches, paliers compris.
  final int treads;

  /// Giron le long de la volée; `null` pour un colimaçon.
  final Rational? run;
}

int stairRisers(Item i) {
  if (i.steps != null) return i.steps!;
  final n = i.height / targetRiser;
  return n.ceil().toInt().clamp(2, 40);
}

StairLayout stairLayout(Item i) {
  final n = stairRisers(i), riser = i.height / rat(n);
  final (a, b) = stairFlightTreads(i.type, n);
  final run = switch (i.type) {
    'stairs' => i.depth / rat(n - 1),
    'stairs_l' => a == 0 ? null : (i.depth - stairLanding(i)) / rat(a),
    'stairs_u' =>
      a == 0 ? null : (i.depth - i.width / rat(2)) / rat(math.max(a, b)),
    _ => null,
  };
  return StairLayout(n, riser, n - 1, run);
}

/// Côté du palier carré d'un quart tournant.
Rational stairLanding(Item i) => minR(i.width, i.depth) * rat('43/100');

/// Marches avant et après le palier.
(int, int) stairFlightTreads(String type, int risers) {
  if (type != 'stairs_l' && type != 'stairs_u') return (risers - 1, 0);
  final rest = math.max(0, risers - 2);
  return ((rest + 1) ~/ 2, rest ~/ 2);
}

/// Volumes d'un objet : ceux du catalogue, sauf ceux qui dépendent de ses
/// dimensions.
List<ItemPart> partsOf(Item i) =>
    isStairs(i.type) ? _stairParts(i) : itemType(i.type).parts;

const _rail = 0xFF33383E;

List<ItemPart> _stairParts(Item i) {
  final n = stairRisers(i), w = i.width.toDouble(), d = i.depth.toDouble();
  final h = i.height.toDouble(), out = <ItemPart>[];
  final slab = .16 / h, bar = .9 / h;
  final tx = .04 / w, ty = .04 / d;

  void step(double x0, double x1, double y0, double y1, int k) =>
      out.add(ItemPart(x0, x1, y0, y1, math.max(0, k / n - slab), k / n));

  /// Garde-corps en pente : poteaux et main courante, en `lift`.
  void rail(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1, {
    bool back = false,
  }) {
    final alongY = (y1 - y0) * d > (x1 - x0) * w;
    final lift = (z1 - z0) * (back ? -1 : 1), low = back ? z1 : z0;
    out.add(
      ItemPart(
        x0,
        x1,
        y0,
        y1,
        low + bar,
        low + bar + .05 / h,
        color: _rail,
        lift: alongY ? (0, lift) : (lift, 0),
      ),
    );
    final len = alongY ? (y1 - y0) * d : (x1 - x0) * w;
    final posts = math.max(2, (len / .9).round() + 1);
    for (var k = 0; k < posts; k++) {
      final t = k / (posts - 1), z = low + lift * t;
      final px = alongY ? x0 : x0 + (x1 - x0 - tx) * t;
      final py = alongY ? y0 + (y1 - y0 - ty) * t : y0;
      out.add(
        ItemPart(
          px,
          alongY ? x1 : px + tx,
          py,
          alongY ? py + ty : y1,
          math.max(0, z),
          z + bar,
          color: _rail,
        ),
      );
    }
  }

  switch (i.type) {
    case 'stairs_l':
      // Première volée le long de la gauche, palier au fond, puis à droite.
      final (a, b) = stairFlightTreads(i.type, n);
      final l = stairLanding(i).toDouble(), lx = l / w, ly = l / d;
      for (var k = 0; k < a; k++) {
        step(0, lx, (1 - ly) * k / a, (1 - ly) * (k + 1) / a, k + 1);
      }
      step(0, lx, 1 - ly, 1, a + 1);
      for (var k = 0; k < b; k++) {
        step(
          lx + (1 - lx) * k / b,
          lx + (1 - lx) * (k + 1) / b,
          1 - ly,
          1,
          a + 2 + k,
        );
      }
      rail(lx - tx, lx, 0, 1 - ly, 1 / n, (a + 1) / n);
      rail(lx, 1, 1 - ly, 1 - ly + ty, (a + 1) / n, (n - 1) / n);
    case 'stairs_u':
      final (a, b) = stairFlightTreads(i.type, n);
      final ly = math.min(.6, w / 2 / d), m = math.max(a, b);
      for (var k = 0; k < a; k++) {
        final y = (1 - ly) * (m - a + k) / m;
        step(0, .48, y, y + (1 - ly) / m, k + 1);
      }
      step(0, 1, 1 - ly, 1, a + 1);
      for (var k = 0; k < b; k++) {
        final y = (1 - ly) * (m - k) / m;
        step(.52, 1, y - (1 - ly) / m, y, a + 2 + k);
      }
      rail(.48 - tx, .48, 0, 1 - ly, 1 / n, (a + 1) / n);
      rail(.52, .52 + tx, 0, 1 - ly, (a + 1) / n, (n - 1) / n, back: true);
    case 'stairs_spiral':
      const turn = 1.75 * math.pi;
      (double, double) at(double t, double r) =>
          (.5 - r * math.sin(t), .5 - r * math.cos(t));
      out.add(
        ItemPart(
          .5 - .05 / w,
          .5 + .05 / w,
          .5 - .05 / d,
          .5 + .05 / d,
          0,
          1 + .3 / h,
          color: _rail,
          round: true,
        ),
      );
      for (var k = 0; k < n - 1; k++) {
        final t0 = -turn * k / (n - 1), t1 = -turn * (k + 1) / (n - 1);
        final ring = [
          at(t0, .04),
          at(t0, .5),
          at((t0 + t1) / 2, .5),
          at(t1, .5),
          at(t1, .04),
        ];
        // Section antihoraire, quel que soit le sens de montée.
        var area = 0.0;
        for (var q = 0; q < ring.length; q++) {
          final (ax, ay) = ring[q];
          final (bx, by) = ring[(q + 1) % ring.length];
          area += ax * by - ay * bx;
        }
        final xs = ring.map((p) => p.$1), ys = ring.map((p) => p.$2);
        out.add(
          ItemPart(
            xs.reduce(math.min),
            xs.reduce(math.max),
            ys.reduce(math.min),
            ys.reduce(math.max),
            (k + 1) / n - .05 / h,
            (k + 1) / n,
            outline: area > 0 ? ring : ring.reversed.toList(),
          ),
        );
        final (px, py) = at((t0 + t1) / 2, .48);
        out.add(
          ItemPart(
            px - .012 / w,
            px + .012 / w,
            py - .012 / d,
            py + .012 / d,
            (k + 1) / n,
            (k + 1) / n + bar,
            color: _rail,
          ),
        );
      }
    default:
      for (var k = 0; k < n - 1; k++) {
        step(0, 1, k / (n - 1), (k + 1) / (n - 1), k + 1);
      }
      for (final x in [0.0, 1 - tx]) {
        rail(x, x + tx, 0, 1, 1 / n, (n - 1) / n);
      }
  }
  return out;
}

/// Trémie : emprise entière de chaque escalier, au plancher du dessus.
List<List<(double, double)>> stairWells(Plan plan) => [
  for (final i in plan.items.values)
    if (isStairs(i.type)) ItemFrame(i).corners,
];

/// Ligne de montée, en fractions de la boîte : du départ à l'arrivée.
List<(double, double)> stairPath(Item i) {
  final w = i.width.toDouble(), d = i.depth.toDouble();
  switch (i.type) {
    case 'stairs_l':
      final l = stairLanding(i).toDouble(), x = l / w / 2, y = 1 - l / d / 2;
      return [(x, 0), (x, y), (1, y)];
    case 'stairs_u':
      final y = 1 - math.min(.6, w / 2 / d) / 2;
      return [(.24, 0), (.24, y), (.76, y), (.76, 0)];
    case 'stairs_spiral':
      return [
        for (var k = 0; k <= 14; k++)
          (
            .5 + .3 * math.sin(1.75 * math.pi * k / 14),
            .5 - .3 * math.cos(1.75 * math.pi * k / 14),
          ),
      ];
    default:
      return const [(.5, 0), (.5, 1)];
  }
}
