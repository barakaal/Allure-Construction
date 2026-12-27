import 'dart:math' as math;

import 'package:rational/rational.dart';

import 'framing.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';
import 'stairs.dart';
import 'structure.dart';

/// Vrai si l'escalier peut être bâti sur place avec des limons de bois. Un
/// colimaçon arrive préfabriqué : il reste un objet posé.
bool canFrameStairs(String type) => isStairs(type) && type != 'stairs_spiral';

/// [i] bâti dans la structure quand sa forme le permet, sinon inchangé.
Item builtIn(Item i) =>
    i.stringers == null && canFrameStairs(i.type) && stringerThroat(i) > 0
    ? i.copyWith(stringers: () => defaultStringers(i))
    : i;

/// Escaliers du plan encore posés comme de simples objets, alors qu'ils
/// pourraient faire partie de la structure.
List<Item> looseStairs(Plan plan) => [
  for (final i in plan.items.values)
    if (!identical(builtIn(i), i)) i,
];

bool isFramedStairs(Item i) => i.stringers != null && canFrameStairs(i.type);

/// Dimensions réelles dessinées, en mètres : hypothèses, jamais un calcul de
/// résistance.
const stringerDepth = .28575; // 2x12
const _t = .0381, _tread = .0254, _riser = .01905, _nosing = .0254;
const _panel = .01905, _landingDepth = .23495, _post = .0889; // 2x10, 4x4
const _landingGap = .4064;

/// Entraxe visé entre limons au départ : hypothèse modifiable, sans
/// vérification d'un code.
final Rational _stringerGap = rat('0.6');

/// Volée droite : [frame] suit la montée, la largeur s'étend à sa gauche.
class StairFlight {
  const StairFlight(
    this.frame,
    this.width,
    this.length,
    this.treads,
    this.z0,
    this.floor,
  );
  final LineFrame frame;

  /// [z0] : départ de la volée; [floor] : plancher sous l'escalier.
  final double width, length, z0, floor;
  final int treads;
  double get run => length / treads;
}

typedef StairLanding = ({
  LineFrame frame,
  double width,
  double depth,
  double top,
});

/// Volées et palier de [i], aux mêmes endroits que l'objet dessiné.
(List<StairFlight>, StairLanding?) stairFlights(Item i) {
  final f = ItemFrame(i), n = stairRisers(i);
  final w = f.w, d = f.d, z = i.elevation.toDouble();
  final r = i.height.toDouble() / n;
  LineFrame from(double fx, double fy, double lx, double ly) {
    final (x, y) = f.at(fx, fy);
    return LineFrame.raw(x, y, lx * f.c - ly * f.s, lx * f.s + ly * f.c);
  }

  final (a, b) = stairFlightTreads(i.type, n);
  final (List<StairFlight> flights, StairLanding? landing) = switch (i.type) {
    'stairs_l' => () {
      final l = stairLanding(i).toDouble();
      return (
        [
          StairFlight(from(l / w, 0, 0, 1), l, d - l, a, z, z),
          StairFlight(
            from(l / w, 1 - l / d, 1, 0),
            l,
            w - l,
            b,
            z + (a + 1) * r,
            z,
          ),
        ],
        (
          frame: from(0, 1 - l / d, 1, 0),
          width: l,
          depth: l,
          top: z + (a + 1) * r,
        ),
      );
    }(),
    'stairs_u' => () {
      final ly = math.min(.6, w / 2 / d), long = (1 - ly) * d;
      final m = math.max(1, math.max(a, b)), y = 1 - ly;
      return (
        [
          StairFlight(
            from(.48, y * (m - a) / m, 0, 1),
            .48 * w,
            long * a / m,
            a,
            z,
            z,
          ),
          StairFlight(
            from(.52, y, 0, -1),
            .48 * w,
            long * b / m,
            b,
            z + (a + 1) * r,
            z,
          ),
        ],
        (
          frame: from(0, y, 1, 0),
          width: w,
          depth: ly * d,
          top: z + (a + 1) * r,
        ),
      );
    }(),
    _ => ([StairFlight(from(1, 0, 0, 1), w, d, n - 1, z, z)], null),
  };
  return (
    [
      for (final x in flights)
        if (x.treads > 0) x,
    ],
    landing,
  );
}

/// Nombre de limons proposé, d'après la largeur de la volée la plus large.
int defaultStringers(Item i) {
  final width = switch (i.type) {
    'stairs_l' => stairLanding(i),
    'stairs_u' => i.width * rat('48/100'),
    _ => i.width,
  };
  return (ceilInt((width - rat('0.0381')) / _stringerGap) + 1).clamp(2, 6);
}

/// Bois restant sous les entailles d'un limon 2x12, mesuré perpendiculairement
/// à la pente, à l'endroit le plus mince des volées. Géométrie seulement;
/// négatif si l'escalier est trop raide pour un limon entaillé.
double stringerThroat(Item i) {
  final r = i.height.toDouble() / stairRisers(i);
  return stairFlights(i).$1.fold(
    stringerDepth,
    (m, f) => math.min(
      m,
      stringerDepth - f.run * r / math.sqrt(f.run * f.run + r * r),
    ),
  );
}

/// Surface des panneaux : dessus de palier et planches de suspension.
Quantity stairPanels(Item i) {
  final r = i.height.toDouble() / stairRisers(i);
  final (flights, landing) = stairFlights(i);
  var out = landing == null ? 0.0 : landing.width * landing.depth;
  for (final f in flights) {
    out += f.width * _hanger(f, r);
  }
  return Quantity(fromDouble(out), Dimension.area);
}

/// Hauteur de la planche de suspension : la dernière contremarche et tout le
/// bout des limons.
double _hanger(StairFlight f, double r) {
  final top = f.z0 + (f.treads + 1) * r;
  return top - math.max(f.floor, _bottom(f, r, f.length - _panel));
}

/// Dessous du limon à la distance [s] du départ de la volée.
double _bottom(StairFlight f, double r, double s) =>
    f.z0 +
    r -
    _tread +
    (s - _riser) * r / f.run -
    stringerDepth * math.sqrt(1 + r * r / f.run / f.run);

/// Pièces de l'escalier [i] : limons entaillés, marches, contremarches,
/// planches de suspension et palier. Bois et clous seulement, sans connecteur
/// de métal. Rien n'est dimensionné.
void frameStairs(
  Item i, {
  required void Function(
    LineFrame f,
    StructurePart part,
    double s0,
    double s1,
    double d0,
    double d1,
    double z0,
    double z1,
  )
  put,
  required void Function(StructurePart part, List<List<V3>> faces) add,
}) {
  final r = i.height.toDouble() / stairRisers(i),
      floor = i.elevation.toDouble();
  final (flights, landing) = stairFlights(i);
  StructurePart part(MemberKind k, double length) =>
      StructurePart(k, length: Quantity(fromDouble(length), Dimension.linear));

  for (final f in flights) {
    final m = f.treads, run = f.run, end = f.length - _panel;
    // Une volée basse porte au plancher; l'autre s'appuie contre le palier.
    final low = f.z0 <= floor + 1e-9;
    double top(int k) => f.z0 + (k + 1) * r - _tread;
    double under(double s) {
      final z = _bottom(f, r, s);
      return low ? math.max(floor, z) : z;
    }

    double from(int k) => k * run + _riser;
    double to(int k) => k == m - 1 ? end : from(k + 1);
    final n = i.stringers!, step = (f.width - _t) / (n - 1);
    final hyp = math.sqrt(run * run + r * r);
    double along(double s, double z) => (s * run + z * r) / hyp;
    final length = along(end, top(m - 1)) - along(_riser, under(_riser));

    for (var q = 0; q < n; q++) {
      final d0 = q * step, d1 = d0 + _t;
      V3 at(double s, double d, double z) => f.frame.at(s, d, z);
      final out = <List<V3>>[];
      // Bande de dessus ou de dessous, ou bout : quatre coins vus du dehors.
      void strip(double s0, double z0, double s1, double z1) => out.add([
        at(s0, d1, z0),
        at(s0, d0, z0),
        at(s1, d0, z1),
        at(s1, d1, z1),
      ]);
      for (var k = 0; k < m; k++) {
        final a = from(k), b = to(k), z = top(k);
        // Le dessous plie là où il touche le plancher.
        final bend = [
          a,
          if (low && _bottom(f, r, a) < floor && _bottom(f, r, b) > floor)
            _riser + (floor - _bottom(f, r, _riser)) * run / r,
          b,
        ];
        final side = [for (final s in bend) (s, under(s)), (b, z), (a, z)];
        out
          ..add([for (final (s, h) in side) at(s, d0, h)])
          ..add([for (final (s, h) in side.reversed) at(s, d1, h)]);
        strip(a, z, b, z);
        for (var j = 0; j + 1 < bend.length; j++) {
          strip(bend[j + 1], under(bend[j + 1]), bend[j], under(bend[j]));
        }
        strip(a, k == 0 ? under(a) : top(k - 1), a, z);
      }
      strip(end, top(m - 1), end, under(end));
      add(part(MemberKind.stringer, length), out);
    }
    for (var k = 0; k < m; k++) {
      final z = f.z0 + (k + 1) * r, s = k * run;
      put(
        f.frame,
        part(MemberKind.tread, f.width),
        s - _nosing,
        k == m - 1 ? end : s + run,
        0,
        f.width,
        z - _tread,
        z,
      );
      put(
        f.frame,
        part(MemberKind.riser, f.width),
        s,
        s + _riser,
        0,
        f.width,
        f.z0 + k * r,
        z - _tread,
      );
    }
    final z = f.z0 + (m + 1) * r;
    put(
      f.frame,
      part(MemberKind.stairHanger, f.width),
      end,
      f.length,
      0,
      f.width,
      z - _hanger(f, r),
      z,
    );
  }

  if (landing == null) return;
  final (:frame, :width, :depth, :top) = landing;
  final z1 = top - _panel, z0 = math.max(floor, z1 - _landingDepth);
  put(
    frame,
    const StructurePart(MemberKind.landingDeck),
    0,
    width,
    0,
    depth,
    z1,
    top,
  );
  for (final d in [0.0, depth - _t]) {
    put(
      frame,
      part(MemberKind.landingJoist, width),
      0,
      width,
      d,
      d + _t,
      z0,
      z1,
    );
  }
  final inner = depth - 2 * _t;
  for (final s in [
    0.0,
    for (var s = _landingGap; s < width - 2 * _t; s += _landingGap) s - _t / 2,
    width - _t,
  ]) {
    put(
      frame,
      part(MemberKind.landingJoist, inner),
      s,
      s + _t,
      _t,
      depth - _t,
      z0,
      z1,
    );
  }
  if (z0 - floor < .05) return;
  for (final s in [0.0, width - _post]) {
    for (final d in [0.0, depth - _post]) {
      put(
        frame,
        part(MemberKind.landingPost, z0 - floor),
        s,
        s + _post,
        d,
        d + _post,
        floor,
        z0,
      );
    }
  }
}
