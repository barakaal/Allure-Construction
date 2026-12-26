part of 'real_scene.dart';

/// Ce qu'il faut pour sculpter un objet : ses dimensions réelles, son repère,
/// sa couleur et de quoi reprendre les volumes simples du catalogue.
class _Make {
  _Make(
    this.scene,
    this.item,
    this.shape,
    this.main,
    this.w,
    this.d,
    this.h,
    this.seed,
    this.keep,
    this.lamp,
  ) : rng = math.Random(seed);
  final RealScene scene;
  final Item item;
  final Sculpt shape;
  final int main;
  final double w, d, h;
  final int seed;
  final math.Random rng;

  /// Garde les volumes du catalogue dont le rang satisfait le filtre.
  final void Function(bool Function(int rank, ItemPart part)) keep;
  final void Function(V3 at, double radius, double power, {bool down}) lamp;

  int mat(Matter m, int color, [int k = 0]) =>
      scene._mat(m, color, seed: (seed + k) & 31, scale: .3);
  int get cloth => mat(Matter.fabric, main);
  int get wood => mat(Matter.wood, _woodTone);
  double vary(double a, double b) => a + (b - a) * rng.nextDouble();

  void box(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
    int mat, {
    double r = .003,
    double puff = 0,
    double top = 1,
    bool plain = false,
  }) {
    if (x1 <= x0 || y1 <= y0 || z1 <= z0) return;
    final hx = (x1 - x0) / 2, hy = (y1 - y0) / 2, hz = (z1 - z0) / 2;
    scene._box(
      (x0 + x1) / 2,
      (y0 + y1) / 2,
      (z0 + z1) / 2,
      hx,
      hy,
      hz,
      math.min(r, math.min(hx, math.min(hy, hz)) * .95),
      mat,
      shape.at,
      shape.dir,
      top: top,
      puff: puff,
      plain: plain,
    );
  }

  /// Coussin d'assise : arrondi, bombé, bordé d'un passepoil en haut et en bas.
  void seat(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
    int mat,
  ) {
    const r = .035;
    box(x0, x1, y0, y1, z0, z1, mat, r: r, puff: .016);
    const e = r * .24;
    for (final z in [z1 - e, z0 + e]) {
      shape.piping(x0 + e, x1 - e, y0 + e, y1 - e, z, r - e, mat);
    }
  }

  /// Pied tourné, fuselé, incliné de [lean] vers l'extérieur.
  void leg(double x, double y, double z, int mat, {double r = .02, V3? lean}) {
    final to = lean ?? const V3(0, 0, 0);
    shape.tube(
      [
        V3(x + to.x, y + to.y, 0),
        V3(x + to.x * .98, y + to.y * .98, .004),
        V3(x, y, z),
      ],
      r * .55,
      mat,
      r1: r,
      sides: 12,
    );
  }

  /// Abat-jour de tissu tendu entre deux cercles.
  void shade(double x, double y, double z0, double z1, double r0, double r1) {
    final cloth = mat(Matter.shade, _shadeTone),
        rim = mat(Matter.metal, _brassTone);
    shape.sheet(
      36,
      6,
      (u, v) {
        final a = 2 * math.pi * u, r = r0 + (r1 - r0) * v;
        return V3(x + r * math.cos(a), y + r * math.sin(a), z0 + (z1 - z0) * v);
      },
      cloth,
      loop: true,
      uv: (u, v) => (v, u * 2 * math.pi * r0),
    );
    for (final (r, z) in [(r0, z0), (r1, z1)]) {
      shape.tube(ring(x, y, z, r), .0022, rim, sides: 5, closed: true);
    }
    // Voile intérieur : on ne voit pas l'ampoule d'en haut ni d'en bas.
    for (final (z, r) in [
      (z0 + (z1 - z0) * .12, r0 + (r1 - r0) * .12),
      (z0 + (z1 - z0) * .9, r0 + (r1 - r0) * .9),
    ]) {
      shape.turn(
        [(0, z), (r * .99, z)],
        mat(Matter.glow, 0xFFFFF1D0),
        cx: x,
        cy: y,
        sides: 24,
      );
    }
  }

  static List<V3> ring(double x, double y, double z, double r, [int n = 32]) =>
      [
        for (var i = 0; i <= n; i++)
          V3(
            x + r * math.cos(2 * math.pi * (i % n) / n),
            y + r * math.sin(2 * math.pi * (i % n) / n),
            z,
          ),
      ];

  /// Pot galbé, rempli de terre. Rend la hauteur de la terre.
  double pot(
    double r,
    double height,
    int mat, {
    double z = 0,
    double foot = .74,
  }) {
    final f = r * foot;
    shape.turn(
      [
        (0, z), (f * .94, z), (f, z + .006), //
        (f + (r - f) * .55, z + height * .4),
        (f + (r - f) * .9, z + height * .75),
        (r, z + height - .006),
        (r - .002, z + height),
        (r - .012, z + height),
        (r - .016, z + height - .01),
        (r - .02, z + height * .8),
      ],
      mat,
      sides: 36,
    );
    final soil = z + height * .87;
    shape.turn(
      [(r * .92, soil), (r * .6, soil + .008), (0, soil + .012)],
      this.mat(Matter.carpet, 0xFF4A382C),
      sides: 20,
    );
    return soil;
  }

  /// Robinet à col de cygne, tourné vers l'avant.
  void tap(double x, double y, double z, double height, double reach) {
    final steel = mat(Matter.metal, _steelTone);
    shape
      ..turn(
        [(.026, z), (.026, z + .006), (.017, z + .012), (.014, z + .05)],
        steel,
        cx: x,
        cy: y,
        sides: 16,
      )
      ..tube(
        [
          V3(x, y, z + .01),
          V3(x, y, z + height * .7),
          for (var i = 1; i <= 8; i++)
            V3(
              x,
              y - reach / 2 + reach / 2 * math.cos(math.pi * i / 8),
              z + height * .7 + height * .3 * math.sin(math.pi * i / 8),
            ),
          V3(x, y - reach, z + height * .55),
        ],
        .011,
        steel,
        sides: 10,
      )
      ..tube([V3(x + .014, y, z + .04), V3(x + .06, y, z + .062)], .006, steel);
  }

  /// Cuve creuse à bord arrondi, dans un plan au niveau [z].
  void basin(
    double cy,
    double rx,
    double ry,
    double z,
    double deep,
    double p,
    int mat, {
    double cx = 0,
    double rim = .012,
  }) {
    shape.loft(
      [
        (z, cy, rx + rim, ry + rim, p),
        (z + .004, cy, rx + rim * .7, ry + rim * .7, p),
        (z + .003, cy, rx, ry, p),
        (z - deep * .3, cy, rx * .96, ry * .95, p),
        (z - deep * .75, cy, rx * .88, ry * .85, p),
        (z - deep * .95, cy, rx * .7, ry * .66, p),
        (z - deep, cy, rx * .3, ry * .3, p),
        (z - deep, cy, 0, 0, 2),
      ],
      mat,
      cx: cx,
      sides: 36,
    );
    shape.turn(
      [(.022, z - deep + .002), (0, z - deep + .003)],
      this.mat(Matter.metal, _steelTone),
      cx: cx,
      cy: cy,
      sides: 14,
    );
  }

  /// Comptoir percé d'une cuve rectangulaire.
  void holed(
    double x0,
    double x1,
    double y0,
    double y1,
    double z0,
    double z1,
    double a0,
    double a1,
    double b0,
    double b1,
    int mat,
  ) {
    box(x0, x1, y0, b0, z0, z1, mat);
    box(x0, x1, b1, y1, z0, z1, mat);
    box(x0, a0, b0 - .003, b1 + .003, z0, z1, mat, r: .0005);
    box(a1, x1, b0 - .003, b1 + .003, z0, z1, mat, r: .0005);
  }
}

const _woodTone = 0xFF8F6240, _darkTone = 0xFF2B2E32;
const _brassTone = 0xFFBFA063, _steelTone = 0xFFBFC6CC, _linenTone = 0xFFF1ECE2;
const _shadeTone = 0xFFF3E9D6, _whiteTone = 0xFFF4F3F0;

int _mix(int a, int b, double t) {
  int c(int s) =>
      ((a >> s & 255) * (1 - t) + (b >> s & 255) * t).round().clamp(0, 255);
  return 0xFF000000 | c(16) << 16 | c(8) << 8 | c(0);
}

/// Objets sculptés du mode réel; les autres gardent leurs volumes simples.
final Map<String, void Function(_Make m)> _models = {
  'sofa': (m) => _couch(m, 3),
  'loveseat': (m) => _couch(m, 2),
  'armchair': (m) => _couch(m, 1),
  'sectional': _sectional,
  'chaise': _chaise,
  'ottoman': _ottoman,
  'beanbag': _beanbag,
  'cushions': _cushions,
  'coffee_table': _coffeeTable,
  'side_table': _pedestal,
  'round_table': _pedestal,
  'dining_table': _diningTable,
  'dining_chair': _chair,
  'bar_stool': _stool,
  'office_chair': _officeChair,
  'bed_queen': (m) => _bedding(m, 2),
  'bed_king': (m) => _bedding(m, 2),
  'bed_double': (m) => _bedding(m, 2),
  'bed_single': (m) => _bedding(m, 1),
  'bookcase': _bookcase,
  'books': _books,
  'floor_lamp': _floorLamp,
  'table_lamp': _tableLamp,
  'pendant': _pendant,
  'sconce': _sconce,
  'ceiling_light': _ceilingLight,
  'plant': _fiddleLeaf,
  'plant_small': _smallPlant,
  'plant_hanging': _hangingPlant,
  'palm': _palm,
  'cactus': _cactus,
  'vase': _bouquet,
  'floor_vase': _branches,
  'tree': _tree,
  'fruit_bowl': _fruit,
  'candles': _candles,
  'basket': _basket,
  'toilet': _toilet,
  'bathtub': _bathtub,
  'freestanding_tub': _islandTub,
  'pedestal_sink': _pedestalSink,
  'vanity': _vanity,
  'sink_cabinet': _kitchenSink,
};

// -------------------------------------------------------------------- Assises

void _couch(_Make m, int seats) {
  final w = m.w / 2, d = m.d / 2, h = m.h, cloth = m.cloth;
  final arm = math.min(.17, m.w * .15), foot = h * .13, base = h * .34;
  final sit = h * .53, armTop = h * .74, back = h * .9;
  m
    ..box(-w + .02, w - .02, -d + .05, d - .03, foot, base, cloth, r: .02)
    ..box(
      -w,
      -w + arm,
      -d + .02,
      d - .01,
      foot,
      armTop,
      cloth,
      r: .045,
      puff: .008,
    )
    ..box(
      w - arm,
      w,
      -d + .02,
      d - .01,
      foot,
      armTop,
      cloth,
      r: .045,
      puff: .008,
    )
    ..box(
      -w + arm * .7,
      w - arm * .7,
      d - .17,
      d,
      foot,
      back,
      cloth,
      r: .05,
      puff: .008,
    );
  final inner = m.w - 2 * arm, one = inner / seats, deep = d - .2;
  for (var i = 0; i < seats; i++) {
    final x0 = -w + arm + one * i, x = x0 + one / 2;
    m.seat(x0 + .003, x0 + one - .003, -d, deep, base - .005, sit, cloth);
    // Dossier garni, appuyé contre le bâti.
    final half = (h * 1.02 - sit) / 2, lean = m.vary(.2, .25);
    m.shape.pillow(
      V3(x, deep - .02 + half * math.sin(lean) - .06, sit + half * .97),
      V3(one / 2 - .008, 0, 0),
      V3(0, half * math.sin(lean), half * math.cos(lean)),
      .105,
      cloth,
      welt: cloth,
      pinch: .025,
      full: .3,
      seed: m.seed + i,
    );
  }
  for (final (x, y) in [
    (-w + .1, -d + .11),
    (w - .1, -d + .11),
    (-w + .1, d - .1),
    (w - .1, d - .1),
  ]) {
    m.leg(
      x,
      y,
      foot + .01,
      m.wood,
      r: .021,
      lean: V3(x.sign * .012, y.sign * .012, 0),
    );
  }
  // Coussins décoratifs, d'un ton voisin et de lin.
  final accents = seats == 1
      ? [(0.0, _linenTone, .19)]
      : [
          (-w + arm + .2, _linenTone, .22),
          (w - arm - .2, _mix(m.main, 0xFFC98A4B, .75), .21),
        ];
  for (final (x, tone, half) in accents) {
    final c = m.mat(Matter.fabric, tone, 5), turn = x == 0 ? .0 : -x.sign * .28;
    final low = seats == 1 ? half * .68 : half;
    m.shape.pillow(
      V3(x, deep - .29, sit + low * .93),
      V3(half * math.cos(turn), half * math.sin(turn), 0),
      V3(-low * .36 * math.sin(turn), low * .36 * math.cos(turn), low * .93),
      .075,
      c,
      welt: c,
      seed: m.seed + 11 + x.round(),
    );
  }
}

void _sectional(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, cloth = m.cloth;
  final foot = h * .1, base = h * .33, sit = h * .52, back = h * .88;
  const arm = .15, wing = .95;
  final deep = math.min(.95, m.d * .55), front = d - deep;
  m
    ..box(-w + .01, w - .01, front + .04, d - .02, foot, base, cloth, r: .02)
    ..box(w - wing, w - .01, -d + .04, front + .05, foot, base, cloth, r: .02)
    ..box(
      -w,
      -w + arm,
      front + .02,
      d - .01,
      foot,
      h * .72,
      cloth,
      r: .045,
      puff: .008,
    )
    ..box(-w + arm * .7, w, d - .17, d, foot, back, cloth, r: .05, puff: .008)
    ..box(
      w - .17,
      w,
      front - .1,
      d - .1,
      foot,
      back,
      cloth,
      r: .05,
      puff: .008,
    );
  final n = 3, long = w - .17 - (-w + arm), one = long / n;
  for (var i = 0; i < n; i++) {
    final x0 = -w + arm + one * i, last = i == n - 1;
    m.seat(
      x0 + .003,
      x0 + one - .003,
      last ? -d : front,
      d - .2,
      base - .005,
      sit,
      cloth,
    );
    final half = (h - sit) / 2;
    m.shape.pillow(
      V3(x0 + one / 2, d - .26, sit + half * .97),
      V3(one / 2 - .008, 0, 0),
      V3(0, half * .22, half * .97),
      .105,
      cloth,
      welt: cloth,
      pinch: .025,
      full: .3,
      seed: m.seed + i,
    );
  }
  for (final (x, tone) in [
    (-w + arm + .22, _linenTone),
    (w - .5, _mix(m.main, 0xFF7A5A48, .7)),
  ]) {
    final c = m.mat(Matter.fabric, tone, 7);
    m.shape.pillow(
      V3(x, d - .47, sit + .2),
      const V3(.22, 0, 0),
      const V3(0, .08, .205),
      .075,
      c,
      welt: c,
      seed: m.seed + x.round(),
    );
  }
  for (final (x, y) in [
    (-w + .1, front + .12),
    (-w + .1, d - .1),
    (w - .1, d - .1),
    (w - .1, -d + .12),
    (w - wing + .1, -d + .12),
  ]) {
    m.leg(x, y, foot + .01, m.wood, r: .02);
  }
}

void _chaise(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, cloth = m.cloth;
  m
    ..box(-w, w, -d + .02, d, h * .2, h * .36, cloth, r: .025)
    ..seat(-w + .01, w - .01, -d, d - .3, h * .35, h * .54, cloth)
    ..box(-w, w, d - .16, d, h * .3, h * .9, cloth, r: .05, puff: .01);
  m.shape
    ..pillow(
      V3(0, d - .28, h * .77),
      V3(w - .02, 0, 0),
      V3(0, .06, h * .25),
      .11,
      cloth,
      welt: cloth,
      pinch: .03,
      full: .3,
      seed: m.seed,
    )
    ..pillow(
      V3(0, d - .46, h * .66),
      const V3(.24, 0, 0),
      const V3(0, .05, .13),
      .06,
      m.mat(Matter.fabric, _linenTone, 3),
      seed: m.seed + 3,
    );
  for (final x in [-w + .07, w - .07]) {
    for (final y in [-d + .1, d - .08]) {
      m.leg(x, y, h * .21, m.wood, lean: V3(x.sign * .015, y.sign * .015, 0));
    }
  }
}

void _ottoman(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h, c = m.cloth;
  m.shape
    ..turn(
      [
        (r * .9, h * .1), (r * .97, h * .14), (r * .985, h * .4), //
        (r * .985, h * .76), (r, h * .84), (r * .98, h * .92),
        (r * .88, h * .975), (r * .5, h), (0, h * 1.005),
      ],
      c,
      sides: 40,
    )
    ..turn([(0, h * .1), (r * .9, h * .1)], c)
    ..tube(
      _Make.ring(0, 0, h * .8, r * .992),
      .0045,
      c,
      sides: 5,
      closed: true,
    );
  for (var i = 0; i < 4; i++) {
    final a = math.pi / 4 + i * math.pi / 2;
    m.leg(math.cos(a) * r * .7, math.sin(a) * r * .7, h * .12, m.wood, r: .018);
  }
}

void _beanbag(_Make m) {
  final rx = m.w / 2, ry = m.d / 2, h = m.h;
  final p1 = m.vary(0, 6), p2 = m.vary(0, 6);
  m.shape.sheet(
    40,
    18,
    (u, v) {
      final a = 2 * math.pi * u, t = math.pi * v;
      // Ventre large, sommet étroit et creux d'assise à l'avant.
      final wide = math.pow(math.sin(t), .55) * (1 - .5 * v * v);
      final fold =
          1 + .035 * math.sin(6 * a + p1) * v + .02 * math.sin(11 * a + p2);
      final x = math.cos(a) * wide * fold, y = math.sin(a) * wide * fold;
      final dent = .16 * math.exp(-8 * ((y + .25) * (y + .25) + x * x)) * v;
      return V3(
        x * rx * 1.12,
        y * ry * 1.12 + ry * .22 * v * v,
        h * ((1 - math.cos(t)) / 2 - dent).clamp(0.0, 1.0),
      );
    },
    m.cloth,
    loop: true,
  );
}

void _cushions(_Make m) {
  final a = m.cloth, b = m.mat(Matter.fabric, _linenTone, 3), h = m.h;
  final s = math.min(h, m.w * .62) / 2;
  m.shape
    ..pillow(
      V3(-m.w * .2, m.d * .12, s * .98),
      V3(s, .02, 0),
      V3(0, s * .22, s * .97),
      m.d * .24,
      a,
      welt: a,
      seed: m.seed,
    )
    ..pillow(
      V3(m.w * .2, -m.d * .2, s * .86),
      V3(s * .86, -.05, 0),
      V3(.02, s * .28, s * .82),
      m.d * .22,
      b,
      welt: b,
      seed: m.seed + 4,
    );
}

// --------------------------------------------------------------------- Tables

void _coffeeTable(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, top = m.mat(Matter.wood, m.main);
  m
    ..box(-w, w, -d, d, h - .032, h, top, r: .009)
    ..box(-w + .1, w - .1, -d + .07, d - .07, h - .075, h - .031, top, r: .004)
    ..box(
      -w + .1,
      w - .1,
      -d + .1,
      d - .1,
      h * .27,
      h * .27 + .016,
      m.mat(Matter.wood, m.main, 9),
      r: .004,
    );
  for (final x in [-1.0, 1.0]) {
    for (final y in [-1.0, 1.0]) {
      m.leg(
        x * (w - .1),
        y * (d - .09),
        h - .03,
        top,
        r: .024,
        lean: V3(x * .045, y * .03, 0),
      );
    }
  }
}

void _pedestal(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h, big = r > .4;
  final metal = m.mat(Matter.lacquer, 0xFF33363B), k = big ? 1.0 : .45;
  final top = m.mat(Matter.wood, m.main), t = big ? .03 : .02;
  m.shape
    ..loft(
      [
        (h - t, 0, 0, 0, 2), (h - t, 0, m.w / 2 - .012, m.d / 2 - .012, 2), //
        (h - t + .004, 0, m.w / 2 - .003, m.d / 2 - .003, 2),
        (h - .008, 0, m.w / 2, m.d / 2, 2),
        (h - .002, 0, m.w / 2 - .003, m.d / 2 - .003, 2),
        (h, 0, m.w / 2 - .01, m.d / 2 - .01, 2),
      ],
      top,
      sides: 56,
    )
    ..turn(
      [
        (0, 0), (r * .52, 0), (r * .52, .008), (r * .46, .016), //
        (r * .2, .035 * k + .01),
        (.05 * k, .09 * k + .02),
        (.034 * k + .004, h * .3),
        (.034 * k + .004, h * .75), (.05 * k + .004, h * .92), (r * .3, h - t),
      ],
      metal,
      sides: 36,
    );
  // Dessus d'un seul tenant, fil du bois droit.
  m.shape.sheet(
    40,
    1,
    (u, v) {
      final a = 2 * math.pi * u, q = v < .5 ? 1 : 0;
      return V3(
        math.cos(a) * (m.w / 2 - .01) * q,
        math.sin(a) * (m.d / 2 - .01) * q,
        h,
      );
    },
    top,
    loop: true,
    uv: (u, v) => v < .5
        ? (
            math.cos(2 * math.pi * u) * m.w / 2,
            math.sin(2 * math.pi * u) * m.d / 2,
          )
        : (0, 0),
  );
}

void _diningTable(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, wood = m.mat(Matter.wood, m.main);
  final side = m.mat(Matter.wood, m.main, 5);
  m.box(-w, w, -d, d, h - .034, h, wood, r: .008);
  for (final y in [-1.0, 1.0]) {
    m.box(
      -w + .11,
      w - .11,
      y * (d - .085) - .011,
      y * (d - .085) + .011,
      h - .115,
      h - .033,
      side,
    );
  }
  for (final x in [-1.0, 1.0]) {
    m.box(
      x * (w - .085) - .011,
      x * (w - .085) + .011,
      -d + .11,
      d - .11,
      h - .115,
      h - .033,
      side,
    );
    for (final y in [-1.0, 1.0]) {
      // Pied carré fuselé vers le bas.
      final cx = x * (w - .085), cy = y * (d - .085);
      m.box(
        cx - .021,
        cx + .021,
        cy - .021,
        cy + .021,
        0,
        h - .033,
        side,
        r: .006,
        top: 1.62,
      );
    }
  }
}

void _chair(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, sit = h * .54, wood = m.wood;
  final cloth = m.cloth;
  for (final x in [-1.0, 1.0]) {
    m.leg(
      x * (w - .045),
      -d + .05,
      sit - .05,
      wood,
      r: .019,
      lean: V3(x * .02, -.03, 0),
    );
    // Le pied arrière monte et devient montant du dossier.
    m.shape.tube(
      Sculpt.arc(
        V3(x * (w - .025), d - .005, 0),
        V3(x * (w - .045), d - .075, sit),
        V3(x * (w - .05), d - .01, h * .93),
        10,
      ),
      .012,
      wood,
      r1: .012,
      sides: 10,
    );
    m.box(
      x * (w - .05) - .009,
      x * (w - .05) + .009,
      -d + .06,
      d - .07,
      sit - .085,
      sit - .045,
      wood,
    );
  }
  m
    ..box(-w + .05, w - .05, -d + .045, -d + .065, sit - .085, sit - .045, wood)
    ..box(
      -w + .015,
      w - .015,
      -d + .01,
      d - .06,
      sit - .05,
      sit,
      cloth,
      r: .022,
      puff: .01,
    );
  final half = h * .16;
  m.shape
    ..piping(-w + .02, w - .02, -d + .015, d - .065, sit - .043, .03, cloth)
    ..pillow(
      V3(0, d - .05, h - half),
      V3(w - .03, 0, 0),
      V3(0, .018, half),
      .024,
      cloth,
      pinch: -.03,
      full: .16,
      bow: -.028,
      seed: m.seed,
    );
}

void _stool(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  final metal = m.mat(Matter.lacquer, 0xFF33363B);
  for (var i = 0; i < 4; i++) {
    final a = math.pi / 4 + i * math.pi / 2, c = math.cos(a), s = math.sin(a);
    m.shape.tube(
      [V3(c * r * .98, s * r * .98, 0), V3(c * r * .55, s * r * .55, h - .03)],
      .0095,
      metal,
    );
  }
  m.shape
    ..tube(_Make.ring(0, 0, h * .3, r * .86), .008, metal, closed: true)
    ..turn(
      [
        (0, h - .034), (r * .8, h - .034), (r * .93, h - .026), //
        (r * .96, h - .012), (r * .93, h), (r * .7, h - .004), (0, h - .01),
      ],
      m.mat(Matter.wood, m.main),
      sides: 36,
    );
}

void _officeChair(_Make m) {
  final w = m.w / 2, h = m.h, sit = h * .48;
  final metal = m.mat(Matter.metal, _steelTone),
      dark = m.mat(Matter.lacquer, 0xFF24272B);
  for (var i = 0; i < 5; i++) {
    final a = -math.pi / 2 + i * 2 * math.pi / 5, r = w * .92;
    final x = math.cos(a) * r, y = math.sin(a) * r;
    m.shape
      ..tube(
        [const V3(0, 0, .105), V3(x * .55, y * .55, .09), V3(x, y, .062)],
        .021,
        metal,
        r1: .012,
      )
      ..ball(V3(x, y, .028), .02, .02, .028, dark, sides: 12);
  }
  m.shape
    ..turn(
      [(.032, .08), (.032, h * .24), (.018, h * .24), (.018, sit - .06)],
      metal,
      sides: 16,
    )
    ..tube(
      Sculpt.arc(
        V3(0, .12, sit - .05),
        V3(0, m.d * .52, sit - .06),
        V3(0, m.d * .42, sit + .16),
      ),
      .016,
      dark,
    );
  m.box(-w * .3, w * .3, -.12, .16, sit - .07, sit - .045, dark, r: .01);
  m.box(
    -w * .8,
    w * .8,
    -m.d * .42,
    m.d * .34,
    sit - .05,
    sit + .025,
    m.cloth,
    r: .036,
    puff: .012,
  );
  final half = (h - sit - .07) / 2;
  m.shape.pillow(
    V3(0, m.d * .4, h - half),
    V3(w * .74, 0, 0),
    V3(0, .05, half),
    .03,
    m.cloth,
    pinch: -.05,
    full: .16,
    bow: -.045,
    seed: m.seed,
  );
  for (final x in [-1.0, 1.0]) {
    m.shape.tube(
      [
        V3(x * w * .5, .02, sit - .05),
        V3(x * w * .88, .02, sit - .03),
        V3(x * w * .9, .02, sit + .17),
      ],
      .011,
      dark,
    );
    m.box(
      x * w * .9 - .035,
      x * w * .9 + .035,
      -.13,
      .12,
      sit + .165,
      sit + .19,
      dark,
      r: .012,
    );
  }
}

// ----------------------------------------------------------------------- Lits

void _bedding(_Make m, int across) {
  final w = m.w / 2, d = m.d / 2, h = m.h, wood = m.wood;
  final rail = h * .3, top = h * .52, head = d - .05;
  m
    ..box(-w, w, head, d, .02, h, wood, r: .014)
    ..box(
      -w + .05,
      w - .05,
      head - .012,
      head + .01,
      rail,
      h - .06,
      m.mat(Matter.wood, _woodTone, 3),
      r: .006,
    )
    ..box(-w + .01, w - .01, -d + .01, head, h * .13, rail, wood, r: .01)
    ..box(
      -w + .03,
      w - .03,
      -d + .03,
      head - .015,
      rail - .01,
      top,
      m.mat(Matter.fabric, _whiteTone),
      r: .05,
      puff: .006,
    );
  for (final x in [-w + .07, w - .07]) {
    m.leg(x, -d + .08, h * .14, wood, r: .024);
  }
  // Couette : elle couvre le matelas et retombe sur trois côtés.
  final fall = top - h * .2, p = m.vary(0, 6), q = m.vary(0, 6);
  final long = 2 * (d - .47);
  (double, double) across0(double t) {
    // Longueur développée : retombée, dessus, retombée.
    final all = 2 * (w + .004) + 2 * fall, s = t * all - all / 2;
    final over = math.max(0.0, s.abs() - (w + .004));
    return (s.sign * math.min(s.abs(), w + .004), over);
  }

  /// Point de la couette, [lift] mètres au-dessus; [s] : depuis le pied.
  V3 cover(double u, double s, double lift) {
    final (x, dx) = across0(u);
    final dy = math.max(0.0, fall - s), y = -d - .01 + math.max(0.0, s - fall);
    final drop = math.max(dx, dy), k = drop / fall;
    // Plis tombants; dessus, des carreaux de duvet gonflés et froissés.
    final wave = math.sin((dx > dy ? y : x) * 17 + p) * .016 * k + .012 * k;
    double cell(double t) => math.sin(math.pi * t / .36).abs();
    final puff = .02 * math.sqrt(cell(x + .18) * cell(y + d));
    final crease =
        .004 * math.sin(x * 23 + 6 * math.sin(y * 5 + p)) +
        .003 * math.sin(y * 31 + 5 * math.sin(x * 7 + q));
    final soft = drop > 0
        ? 0.0
        : puff + crease + .01 * math.sin(x * 4.1 + p) * math.cos(y * 3.3 + q);
    final edge = math.min(w + .004 - x.abs(), y + d + .01);
    // Le bord tourne en rond au lieu de se casser.
    final turn = drop > 0 ? 1.0 : math.exp(-math.max(0.0, edge) / .04);
    final side = dx > 0 ? x.sign : 0.0, front = dy > 0 ? -1.0 : 0.0;
    return V3(
      x + side * (wave + lift),
      y + front * (wave + lift),
      top + .042 + soft * (1 - turn) - .034 * turn - drop + lift * (1 - k),
    );
  }

  m.shape.sheet(84, 64, (u, v) => cover(u, v * (long + fall), 0), m.cloth);
  // Rabat du drap, plié sur la couette : bords roulés, dessus un peu froissé.
  m.shape.sheet(60, 12, (u, v) {
    final t = 2 * v - 1, roll = 1 - t * t * t * t * t * t;
    return cover(
      u,
      long + fall - .24 + v * .25,
      .024 * math.sqrt(math.max(0, roll)) - .004,
    );
  }, m.mat(Matter.fabric, _linenTone, 2));
  final one = (m.w - .08) / across;
  for (var i = 0; i < across; i++) {
    final x = -w + .04 + one * (i + .5);
    for (final (back, half, tone, k) in [
      (.13, .19, _whiteTone, 0),
      (.27, .17, _mix(m.main, _whiteTone, .55), 1),
    ]) {
      m.shape.pillow(
        V3(x + m.vary(-.01, .01), head - back, top + half * .72 + .015),
        V3(one / 2 - .03, m.vary(-.015, .015), 0),
        V3(0, half * .66, half * .75),
        .085 - .01 * k,
        m.mat(Matter.fabric, tone, k),
        pinch: .05,
        seed: m.seed + i * 3 + k,
      );
    }
  }
}

// --------------------------------------------------------------------- Livres

const _covers = [
  0xFF9C4A3A, 0xFF3C5D70, 0xFFC7A35B, 0xFF57705A, 0xFFE6DFD0, //
  0xFF2F3B4A, 0xFFB98A72, 0xFF7C2F36, 0xFFD8CDB8, 0xFF8A8F86,
];

/// Un livre debout : dos arrondi vers l'avant, tranche de papier.
void _book(
  _Make m,
  double x,
  double y,
  double z,
  double t,
  double tall,
  double deep,
  int color,
) {
  m
    ..box(
      x,
      x + t,
      y,
      y + deep,
      z,
      z + tall,
      m.mat(Matter.lacquer, color),
      r: math.min(.003, t * .3),
    )
    ..box(
      x + .002,
      x + t - .002,
      y + .006,
      y + deep - .003,
      z + .003,
      z + tall + .0004,
      m.mat(Matter.paint, 0xFFEFE8D8),
      plain: true,
    );
}

void _bookcase(_Make m) {
  m.keep((i, p) => p.color == null);
  final w = m.w / 2 - m.w * .04, front = -m.d / 2;
  for (var i = 0; i < 5; i++) {
    final z = (i / 5 * .97 + .03) * m.h, room = m.h * .97 / 5 - m.h * .03;
    var x = -w + .012;
    final stop = i == 1 ? .02 : (i == 3 ? w * .35 : w - m.vary(.05, .2));
    while (x < stop) {
      final t = m.vary(.014, .038),
          tall = math.min(room - .02, m.vary(.19, .275));
      if (x + t > w - .01) break;
      _book(
        m,
        x,
        front + m.vary(.03, .06),
        z,
        t,
        tall,
        m.vary(.15, .19),
        _covers[m.rng.nextInt(_covers.length)],
      );
      x += t + .0008;
    }
    if (i == 1) {
      // Livres couchés et petit vase dessus.
      var top = z;
      for (var k = 0; k < 3; k++) {
        final t = m.vary(.02, .032);
        m.box(
          .08 + k * .006,
          .3 - k * .012,
          front + .05,
          front + .21,
          top,
          top + t,
          m.mat(Matter.lacquer, _covers[(k * 3 + 4) % _covers.length]),
          r: .002,
        );
        top += t;
      }
      m.shape.turn(
        [
          (0, top), (.022, top), (.038, top + .03), (.036, top + .055), //
          (.015, top + .085),
          (.017, top + .1),
          (.012, top + .1),
          (.01, top + .06),
        ],
        m.mat(Matter.ceramic, 0xFFB9BEB6),
        cx: .18,
        cy: front + .13,
        sides: 20,
      );
    }
    if (i == 3) {
      final c = m.mat(Matter.ceramic, 0xFFD8CFC0);
      m.shape.turn(
        [
          (0, z),
          (.05, z),
          (.062, z + .05),
          (.055, z + .11),
          (.028, z + .16), //
          (.03, z + .19), (.024, z + .19), (.02, z + .14),
        ],
        c,
        cx: w * .68,
        cy: front + .15,
        sides: 24,
      );
    }
  }
}

void _books(_Make m) {
  final w = m.w / 2, d = m.d / 2;
  var z = 0.0;
  for (final (k, c) in [(0, 0xFF3F6F86), (1, 0xFFE6DFD0), (2, m.main)]) {
    final t = m.h * (k == 1 ? .28 : .36), e = .012 * k, turn = k * .008;
    m
      ..box(
        -w + e + .002,
        w - e - .004,
        -d + e + .003,
        d - e - .003,
        z + .003,
        z + t - .003,
        m.mat(Matter.paint, 0xFFEFE8D8),
        r: .001,
      )
      ..box(
        -w + e + turn,
        w - e + turn,
        -d + e,
        d - e,
        z,
        z + .003,
        m.mat(Matter.lacquer, c),
        r: .001,
      )
      ..box(
        -w + e + turn,
        w - e + turn,
        -d + e,
        d - e,
        z + t - .003,
        z + t,
        m.mat(Matter.lacquer, c),
        r: .001,
      )
      ..box(
        -w + e + turn - .001,
        -w + e + turn + .003,
        -d + e,
        d - e,
        z,
        z + t,
        m.mat(Matter.lacquer, c),
        r: .001,
      );
    z += t;
  }
}

// ----------------------------------------------------------------- Luminaires

void _floorLamp(_Make m) {
  final r = m.w / 2, h = m.h, metal = m.mat(Matter.metal, _brassTone);
  m.shape
    ..turn(
      [
        (0, 0), (r * .68, 0), (r * .69, .006), (r * .66, .016), //
        (.03, .024), (.012, .04), (.0095, .07), (.0095, h * .8),
      ],
      metal,
      sides: 36,
    )
    ..turn([(.018, h * .8), (.018, h * .86)], metal, sides: 12);
  m
    ..shade(0, 0, h * .79, h, r, r * .76)
    ..lamp(V3(0, 0, h * .89), r * .55, .28);
}

void _tableLamp(_Make m) {
  final r = m.w / 2, h = m.h;
  m.shape
    ..turn(
      [
        (0, 0), (r * .42, 0), (r * .44, .006), (r * .5, h * .06), //
        (r * .62, h * .16), (r * .6, h * .26), (r * .42, h * .36),
        (r * .2, h * .42), (r * .17, h * .45), (0, h * .45),
      ],
      m.mat(Matter.ceramic, 0xFFB7BFB4),
      sides: 36,
    )
    ..turn(
      [
        (r * .19, h * .44),
        (r * .19, h * .465),
        (.006, h * .47),
        (.006, h * .62),
      ],
      m.mat(Matter.metal, _brassTone),
      sides: 16,
    );
  m
    ..shade(0, 0, h * .53, h, r, r * .7)
    ..lamp(V3(0, 0, h * .75), r * .55, .28);
}

void _pendant(_Make m) {
  final r = m.w / 2, h = m.h, skin = m.mat(Matter.lacquer, m.main);
  final low = h * .04, tall = math.min(h * .26, r * 1.35);
  final dome = [
    for (var i = 0; i <= 8; i++)
      (r * math.cos(i / 8 * 1.42), low + tall * math.sin(i / 8 * 1.42)),
  ];
  m.shape
    ..turn(dome, skin, sides: 40)
    ..turn(
      [for (final (a, z) in dome.reversed) (a - .003, z - .003)],
      m.mat(Matter.paint, 0xFFF3EFE6),
      sides: 40,
    )
    ..turn(
      [
        (r * .16, low + tall * .97),
        (.022, low + tall * 1.04),
        (.018, low + tall * 1.16),
        (.004, low + tall * 1.2),
      ],
      m.mat(Matter.metal, _brassTone),
      sides: 18,
    )
    ..tube(
      [V3(0, 0, low + tall * 1.15), V3(0, 0, h - .01)],
      .003,
      m.mat(Matter.fabric, _darkTone),
      sides: 6,
    )
    ..turn(
      [(0, h - .022), (.055, h - .022), (.06, h - .016), (.06, h)],
      m.mat(Matter.metal, _brassTone),
      sides: 24,
    )
    ..ball(
      V3(0, 0, low + tall * .32),
      r * .26,
      r * .26,
      r * .26,
      m.mat(Matter.glow, 0xFFFFE9B0),
    );
  m.lamp(V3(0, 0, low - .02), r * .5, .55, down: true);
}

void _sconce(_Make m) {
  final d = m.d / 2, h = m.h, brass = m.mat(Matter.metal, _brassTone);
  m.box(-m.w * .2, m.w * .2, d - .014, d, h * .22, h * .66, brass, r: .005);
  m.shape.tube(
    [
      V3(0, d - .01, h * .4),
      V3(0, d - .05, h * .36),
      V3(0, -d * .25, h * .38),
      V3(0, -d * .25, h * .6),
    ],
    .006,
    brass,
  );
  m
    ..shade(0, -d * .25, h * .5, h, m.w * .46, m.w * .33)
    ..lamp(V3(0, -d * .25, h * .74), m.w * .25, .28);
}

void _ceilingLight(_Make m) {
  final r = m.w / 2, h = m.h;
  m.shape
    ..turn(
      [(r * .95, h * .72), (r, h * .74), (r, h * .98), (r * .95, h)],
      m.mat(Matter.metal, _brassTone),
      sides: 40,
    )
    ..turn(
      [
        for (var i = 0; i <= 8; i++)
          (
            r * .95 * math.sin(i / 8 * math.pi / 2),
            h * .74 * (1 - math.cos(i / 8 * math.pi / 2)) + .002,
          ),
      ],
      m.mat(Matter.glow, 0xFFFFF0CF),
      sides: 40,
    );
  m.lamp(const V3(0, 0, -.02), r * .8, .55, down: true);
}

// --------------------------------------------------------------------- Plantes

const _leafTones = [0xFF4E7A45, 0xFF5E8A4C, 0xFF45703F, 0xFF6C9852];

extension on _Make {
  int foliage(int k) => mat(Matter.leaf, _leafTones[k & 3], k & 3);
  int get bark => mat(Matter.wood, 0xFF7A5E45, 2);
}

/// Figuier lyre : quelques tiges, de grandes feuilles nervurées.
void _fiddleLeaf(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  final soil = m.pot(r * .52, h * .27, m.mat(Matter.ceramic, m.main));
  var k = 0;
  for (var s = 0; s < 3; s++) {
    final a = s * 2.1 + m.vary(0, .5), out = r * (s == 0 ? .12 : .38);
    final tip = V3(
      math.cos(a) * out,
      math.sin(a) * out,
      h * (s == 0 ? .93 : m.vary(.7, .84)),
    );
    final foot = V3(math.cos(a) * r * .1, math.sin(a) * r * .1, soil);
    final stem = Sculpt.arc(foot, V3(tip.x * .2, tip.y * .2, h * .5), tip, 12);
    m.shape.tube(stem, .011, m.bark, r1: .004, sides: 7);
    final leaves = s == 0 ? 24 : 17;
    for (var i = 0; i < leaves; i++, k++) {
      final t = .2 + .8 * i / (leaves - 1);
      final p = stem[(t * 12).floor().clamp(0, 11)];
      final q = stem[(t * 12).floor().clamp(0, 11) + 1];
      final at = p + (q - p) * (t * 12 - (t * 12).floorToDouble());
      final turn = k * 2.39996 + m.vary(-.25, .25);
      final long = r * m.vary(.82, 1.02) * (1.05 - .3 * t);
      final rise = -.15 + 1.25 * t * t + m.vary(-.12, .12);
      final to = _reach(at, turn, long, rise, r);
      m.shape.leaf(
        at,
        to,
        long * m.vary(.6, .72),
        m.foliage(k),
        droop: long * .22 * (1 - t * .7),
        widest: .6,
        cuts: 13,
        across: 4,
        ripple: .035,
      );
    }
  }
}

/// Bout d'une feuille, retenu dans l'encombrement de l'objet.
V3 _reach(V3 at, double turn, double long, double rise, double limit) {
  final flat = long * math.cos(rise);
  var x = at.x + math.cos(turn) * flat, y = at.y + math.sin(turn) * flat;
  final out = math.sqrt(x * x + y * y);
  if (out > limit) {
    x *= limit / out;
    y *= limit / out;
  }
  return V3(x, y, at.z + long * math.sin(rise));
}

void _smallPlant(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  final soil = m.pot(r * .56, h * .42, m.mat(Matter.ceramic, m.main));
  for (var i = 0; i < 26; i++) {
    final t = i / 25, turn = i * 2.39996, rise = .15 + 1.2 * t;
    final foot = V3(math.cos(turn) * r * .12, math.sin(turn) * r * .12, soil);
    final neck = _reach(foot, turn, h * m.vary(.2, .34), rise + .25, r * .8);
    m.shape.tube(
      Sculpt.arc(foot, foot + V3(0, 0, h * .1), neck, 4),
      .0017,
      m.foliage(3),
      sides: 5,
    );
    m.shape.leaf(
      neck,
      _reach(neck, turn, h * m.vary(.22, .3), rise - .5, r),
      h * m.vary(.13, .18),
      m.foliage(i),
      droop: h * .05 * (1 - t),
    );
  }
}

void _hangingPlant(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h, low = h * .38, tall = h * .2;
  final soil = m.pot(r * .56, tall, m.mat(Matter.ceramic, m.main), z: low);
  final cord = m.mat(Matter.fabric, 0xFFD9CDB8);
  for (var i = 0; i < 3; i++) {
    final a = i * 2 * math.pi / 3,
        x = math.cos(a) * r * .55,
        y = math.sin(a) * r * .55;
    m.shape.tube(
      [V3(x, y, low + tall), V3(0, 0, h * .94)],
      .0022,
      cord,
      sides: 5,
    );
  }
  m.shape.tube([V3(0, 0, h * .93), V3(0, 0, h)], .004, cord, sides: 6);
  var k = 0;
  for (var v = 0; v < 13; v++) {
    final a = v * 2.39996, x = math.cos(a), y = math.sin(a);
    final fall = v < 4 ? -h * .08 : low * m.vary(.35, .98),
        out = r * m.vary(.68, .92);
    final vine = Sculpt.arc(
      V3(x * r * .2, y * r * .2, soil),
      V3(x * out * 1.1, y * out * 1.1, soil + h * .14),
      V3(x * out, y * out, low - fall),
      12,
    );
    m.shape.tube(vine, .0018, m.foliage(1), sides: 5);
    for (var i = 2; i <= 12; i++, k++) {
      final turn = a + (i.isEven ? .8 : -.8) + m.vary(-.3, .3);
      final long = r * m.vary(.24, .34);
      m.shape.leaf(
        vine[i],
        _reach(vine[i], turn, long, -.35, r),
        long * .72,
        m.foliage(k),
        droop: long * .15,
        cuts: 6,
      );
    }
  }
}

/// Palmier : palmes arquées, folioles de part et d'autre.
void _palm(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  final soil = m.pot(r * .46, h * .19, m.mat(Matter.ceramic, m.main));
  for (var f = 0; f < 19; f++) {
    final t = f / 18, a = f * 2.39996 + m.vary(-.2, .2);
    final x = math.cos(a), y = math.sin(a), out = r * (.98 - .5 * t);
    final high = h * (.6 + .38 * t);
    final spine = Sculpt.arc(
      V3(x * .03, y * .03, soil),
      V3(x * out * .18, y * out * .18, high * 1.06),
      V3(x * out, y * out, high - r * (.75 - .55 * t)),
      16,
    );
    m.shape.tube(spine, .0055, m.foliage(2), r1: .0014, sides: 6);
    for (var i = 6; i < 16; i++) {
      final along = _unit(spine[i + 1 > 16 ? 16 : i + 1] - spine[i - 1]);
      final side = _unit(along.cross(const V3(0, 0, 1)));
      final long = r * .62 * math.sin(math.pi * (i - 3) / 14.5);
      for (final (s, z) in [(1.0, .0), (-1.0, .4)]) {
        final p = spine[i] + along * (z * .02);
        var to = p + (side * (s * .82) + along * .55) * long;
        final far = math.sqrt(to.x * to.x + to.y * to.y);
        if (far > r) to = V3(to.x * r / far, to.y * r / far, to.z);
        m.shape.leaf(
          p,
          to,
          r * .075,
          m.foliage(f + i),
          droop: long * .35,
          cuts: 6,
          widest: .3,
          fold: .5,
        );
      }
    }
  }
}

void _cactus(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  final soil = m.pot(r * .72, h * .25, m.mat(Matter.stucco, m.main));
  final skin = m.mat(Matter.paint, 0xFF4F7F55);
  void column(List<V3> path, double wide) {
    final n = path.length - 1;
    m.shape.sheet(
      60,
      n,
      (u, v) {
        final i = (v * n).round(), a = 2 * math.pi * u;
        final end = math.sqrt(
          math.max(0.0, 1 - math.pow(math.max(0.0, v * 1.0 - .82) / .18, 2)),
        );
        final q = wide * (1 - .13 * math.cos(12 * a)) * end;
        // Coupe horizontale : les bras montent presque droit.
        return path[i] + V3(math.cos(a) * q, math.sin(a) * q, 0);
      },
      skin,
      loop: true,
    );
  }

  column([
    for (var i = 0; i <= 20; i++) V3(0, 0, soil - .01 + (h - soil) * i / 20),
  ], r * .4);
  for (final (side, z0, z1) in [(-1.0, .5, .82), (1.0, .6, .9)]) {
    m.shape.tube(
      Sculpt.arc(
        V3(side * r * .25, 0, h * z0),
        V3(side * r * .74, 0, h * z0),
        V3(side * r * .72, 0, h * (z0 + .1)),
        8,
      ),
      r * .17,
      skin,
      sides: 14,
    );
    column([
      for (var i = 0; i <= 12; i++)
        V3(side * r * .72, 0, h * (z0 + .08 + (z1 - z0 - .08) * i / 12)),
    ], r * .21);
  }
}

void _bouquet(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h, v = h * .42;
  m.shape.turn(
    [
      (0, 0),
      (r * .42, 0),
      (r * .46, .005),
      (r * .6, v * .3),
      (r * .56, v * .6), //
      (r * .3, v * .88), (r * .34, v), (r * .29, v), (r * .24, v * .85),
    ],
    m.mat(Matter.ceramic, m.main),
    sides: 32,
  );
  for (var i = 0; i < 9; i++) {
    final a = i * 2.39996, out = r * .72 * math.sqrt(i / 9);
    final top = V3(
      math.cos(a) * out,
      math.sin(a) * out,
      h * (.93 - .16 * i / 9) + m.vary(-.01, .01),
    );
    final stem = Sculpt.arc(
      V3(math.cos(a) * r * .1, math.sin(a) * r * .1, v * .7),
      V3(top.x * .35, top.y * .35, h * .7),
      top,
      6,
    );
    m.shape.tube(stem, .0018, m.foliage(0), sides: 5);
    final tone = m.mat(
      Matter.fabric,
      const [0xFFE3A3AE, 0xFFF2DCD6, 0xFFD98A98][i % 3],
      i % 3,
    );
    // Pivoine : trois couronnes de pétales qui se referment.
    for (var c = 0; c < 3; c++) {
      for (var p = 0; p < 7 - c; p++) {
        final b = p * 2 * math.pi / (7 - c) + c * .4 + a,
            size = r * (.3 - .05 * c);
        final rise = .25 + .55 * c;
        m.shape.leaf(
          top + V3(math.cos(b), math.sin(b), 0) * (size * .1),
          top +
              V3(
                    math.cos(b) * math.cos(rise),
                    math.sin(b) * math.cos(rise),
                    math.sin(rise),
                  ) *
                  size,
          size * .95,
          tone,
          droop: -size * .18,
          fold: -.18,
          widest: .68,
          cuts: 6,
        );
      }
    }
    for (var k = 0; k < 3; k++) {
      final p = stem[2 + k], turn = a + k * 2.1;
      m.shape.leaf(
        p,
        _reach(p, turn, r * .5, .25, r),
        r * .2,
        m.foliage(i + k),
        droop: r * .1,
        cuts: 6,
      );
    }
  }
}

void _branches(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h, v = h * .42;
  m.shape.turn(
    [
      (0, 0),
      (r * .5, 0),
      (r * .55, .006),
      (r * .78, v * .32),
      (r * .8, v * .52), //
      (r * .62, v * .78), (r * .34, v * .92), (r * .33, v * .98), (r * .37, v),
      (r * .31, v), (r * .27, v * .9),
    ],
    m.mat(Matter.stucco, m.main),
    sides: 40,
  );
  final dry = [
    for (final (i, c) in const [0xFF8C8F6E, 0xFFA59C78, 0xFF7C8468].indexed)
      m.mat(Matter.leaf, c, i),
  ];
  for (var i = 0; i < 7; i++) {
    final a = i * 2.39996, out = r * m.vary(.45, .85);
    final top = V3(math.cos(a) * out, math.sin(a) * out, h * m.vary(.8, .98));
    final stem = Sculpt.arc(
      V3(math.cos(a) * r * .1, math.sin(a) * r * .1, v * .8),
      V3(top.x * .2, top.y * .2, h * .72),
      top,
      14,
    );
    m.shape.tube(stem, .0028, m.bark, r1: .0012, sides: 5);
    for (var k = 4; k <= 14; k++) {
      for (final s in [0.0, math.pi]) {
        final long = r * .3 * (1.15 - k / 20);
        m.shape.leaf(
          stem[k],
          _reach(stem[k], a + 1.57 + s, long, .5, r),
          long * .7,
          dry[(i + k) % 3],
          cuts: 6,
        );
      }
    }
  }
}

void _tree(_Make m) {
  final r = math.min(m.w, m.d) / 2,
      h = m.h,
      bark = m.mat(Matter.wood, 0xFF6B5747, 4);
  final trunk = Sculpt.arc(
    const V3(0, 0, 0),
    V3(r * .06, r * .03, h * .3),
    V3(r * .02, -r * .04, h * .72),
    12,
  );
  m.shape
    ..tube(trunk, h * .024, bark, r1: h * .008, sides: 12)
    ..turn(
      [(h * .038, 0), (h * .027, h * .02), (h * .023, h * .05)],
      bark,
      sides: 14,
    );
  final heads = <(V3, double)>[(V3(0, 0, h * .84), r * .5)];
  for (var i = 0; i < 9; i++) {
    final a = i * 2.39996, t = i / 9, p = trunk[5 + (t * 6).floor()];
    final out = r * (.5 - .18 * t);
    final to = V3(math.cos(a) * out, math.sin(a) * out, h * (.45 + .33 * t));
    m.shape.tube(
      Sculpt.arc(p, V3(to.x * .6, to.y * .6, p.z + h * .04), to),
      h * .009,
      bark,
      r1: h * .003,
      sides: 7,
    );
    heads.add((to, r * m.vary(.33, .4)));
  }
  for (final (i, (c, s)) in heads.indexed) {
    m.scene._leaves(
      m.shape.at(c.x, c.y, c.z),
      s,
      s,
      s * .78,
      _mix(m.main, 0xFF7FA35A, m.vary(0, .3)),
      m.seed + i,
      i == 0 ? 420 : 300,
    );
  }
}

// ----------------------------------------------------------------- Petits objets

void _fruit(_Make m) {
  final r = math.min(m.w, m.d) / 2, h = m.h;
  m.shape.turn(
    [
      (0, 0),
      (r * .42, 0),
      (r * .42, .006),
      (r * .38, .012),
      (r * .7, h * .22), //
      (r * .94, h * .46), (r, h * .6), (r - .004, h * .61), (r * .88, h * .47),
      (r * .6, h * .22), (0, h * .15),
    ],
    m.mat(Matter.ceramic, m.main),
    sides: 40,
  );
  final s = r * .34;
  for (final (i, (x, y, z, c)) in const [
    (-.36, -.3, .5, 0xFFB23A2E), (.4, -.28, .5, 0xFFDD8A2B), //
    (.05, .42, .5, 0xFF9DB04A), (-.5, .3, .46, 0xFFDD8A2B),
    (.5, .32, .48, 0xFFB23A2E), (.02, -.02, .76, 0xFFC2452F),
  ].indexed) {
    final at = V3(x * r, y * r, h * z);
    m.shape
      ..ball(at, s, s, s * .92, m.mat(Matter.lacquer, c, i), sides: 18)
      ..tube(
        [at + V3(0, 0, s * .85), at + V3(.003, .002, s * 1.18)],
        .0016,
        m.bark,
        sides: 5,
      );
  }
}

void _candles(_Make m) {
  final w = m.w / 2, h = m.h, wax = m.mat(Matter.paint, m.main);
  m.box(-w, w, -m.d / 2, m.d / 2, 0, h * .07, m.wood, r: .004);
  for (final (x, z) in [(-.64, .88), (.0, .6), (.64, .74)]) {
    final r = math.min(w * .27, m.d * .36), top = h * z;
    m.shape
      ..turn(
        [
          (r, h * .07),
          (r, top - .006),
          (r - .003, top),
          (r * .7, top - .003), //
          (r * .3, top - .006), (0, top - .007),
        ],
        wax,
        cx: x * w,
        sides: 24,
      )
      ..tube(
        [V3(x * w, 0, top - .008), V3(x * w, 0, top + .006)],
        .0009,
        m.mat(Matter.fabric, _darkTone),
        sides: 5,
      )
      ..turn(
        [
          (0, top + .003), (.0035, top + .008), (.004, top + .013), //
          (.002, top + .022), (0, top + .028),
        ],
        m.mat(Matter.glow, 0xFFFFC46B),
        cx: x * w,
        sides: 10,
      );
  }
}

void _basket(_Make m) {
  final r = math.min(m.w, m.d) / 2,
      h = m.h,
      straw = m.mat(Matter.carpet, m.main);
  // Boudins de paille enroulés, l'un sur l'autre.
  const n = 13;
  final rise = h * .9 / n;
  double wide(int i) => r * (.8 + .17 * math.sin(math.pi * (i + 1) / (n + 1)));
  m.shape.turn([(0, .004), (wide(0), .004)], straw);
  for (var i = 0; i < n; i++) {
    m.shape.tube(
      _Make.ring(0, 0, rise * (i + .5), wide(i), 28),
      rise * .58,
      straw,
      sides: 7,
      closed: true,
    );
  }
  for (final s in [-1.0, 1.0]) {
    m.shape.tube(
      Sculpt.arc(
        V3(s * r * .8, -.05, h * .84),
        V3(s * r * 1.05, 0, h * 1.12),
        V3(s * r * .8, .05, h * .84),
        10,
      ),
      .007,
      m.mat(Matter.fabric, 0xFF8A6844),
    );
  }
  m.shape.pillow(
    V3(0, 0, h * .8),
    V3(r * .58, 0, 0),
    V3(0, r * .56, 0),
    h * .13,
    m.mat(Matter.fabric, _linenTone),
    seed: m.seed,
    pinch: 0,
  );
}

// ----------------------------------------------------------------- Salle de bain

void _toilet(_Make m) {
  final w = m.w / 2,
      d = m.d / 2,
      h = m.h,
      white = m.mat(Matter.ceramic, m.main);
  final sit = h * .52, c = -d * .24, ry = d * .74;
  m.shape
    ..loft([
      (0, d * .12, 0, 0, 2), (0, d * .1, w * .5, d * .62, 2.6), //
      (.012, d * .1, w * .52, d * .64, 2.6),
      (h * .14, d * .06, w * .5, d * .62, 2.5),
      (h * .28, 0, w * .6, d * .66, 2.4),
      (h * .4, c * .7, w * .82, ry * .95, 2.3),
      (sit - .03, c, w * .92, ry, 2.2),
      (sit - .008, c, w * .93, ry * 1.01, 2.2), (sit, c, w * .9, ry * .99, 2.2),
      (sit, c, 0, 0, 2),
    ], white)
    // Abattant : siège, puis couvercle légèrement bombé.
    ..loft([
      (sit + .003, c, w * .9, ry * .98, 2.2),
      (sit + .008, c, w * .95, ry * 1.02, 2.2), //
      (sit + .018, c, w * .95, ry * 1.02, 2.2),
      (sit + .022, c, w * .92, ry, 2.2),
    ], white)
    ..loft([
      (sit + .024, c, w * .9, ry * .98, 2.2),
      (sit + .029, c, w * .95, ry * 1.02, 2.2), //
      (sit + .038, c, w * .94, ry * 1.01, 2.2),
      (sit + .046, c, w * .86, ry * .93, 2.2),
      (sit + .051, c, w * .5, ry * .55, 2.1), (sit + .052, c, 0, 0, 2),
    ], white);
  final tank = d - m.d * .28;
  m
    ..box(-w * .9, w * .9, tank, d, sit - .05, h * .94, white, r: .028)
    ..box(-w * .95, w * .95, tank - .012, d, h * .935, h, white, r: .014);
  final steel = m.mat(Matter.metal, _steelTone);
  m.shape.turn(
    [
      (.0, h * 1.0),
      (.022, h),
      (.022, h + .006),
      (.018, h + .009),
      (0, h + .01),
    ],
    steel,
    cy: (tank + d) / 2,
    sides: 20,
  );
}

void _tubShell(_Make m, double outer, double inner, double rim, int skin) {
  final w = m.w / 2, d = m.d / 2, h = m.h, f = outer < 4 ? .8 : 1.0;
  m.shape.loft(
    [
      (.0, 0, w * f, d * f, outer),
      (h * .3, 0, w * (f + (1 - f) * .45), d * (f + (1 - f) * .45), outer), //
      (h * .7, 0, w * (f + (1 - f) * .85), d * (f + (1 - f) * .85), outer),
      (h - .014, 0, w, d, outer), (h - .003, 0, w - .004, d - .004, outer),
      (h, 0, w - .012, d - .012, outer),
      (h, 0, w - rim + .012, d - rim + .012, inner),
      (h - .004, 0, w - rim, d - rim, inner),
      (h * .6, 0, w - rim * 1.5, d - rim * 1.25, inner),
      (h * .32, 0, w - rim * 2.2, d - rim * 1.6, inner),
      (h * .2, 0, w - rim * 3, d - rim * 2.2, inner),
      (h * .16, 0, w * .5, d * .4, inner), (h * .155, 0, 0, 0, 2),
    ],
    skin,
    sides: 64,
  );
  final steel = m.mat(Matter.metal, _steelTone);
  m.shape.turn(
    [(.026, h * .165), (0, h * .168)],
    steel,
    cx: w * .62,
    sides: 16,
  );
}

void _bathtub(_Make m) {
  final w = m.w / 2, h = m.h, steel = m.mat(Matter.metal, _steelTone);
  _tubShell(m, 40, 5, .07, m.mat(Matter.ceramic, m.main));
  // Bec et mitigeur sur la plage.
  m.shape
    ..tube(
      [
        V3(w - .035, 0, h - .005),
        V3(w - .035, 0, h + .13),
        V3(w - .06, 0, h + .155),
        V3(w - .19, 0, h + .14),
      ],
      .014,
      steel,
      sides: 12,
    )
    ..turn(
      [(.024, h), (.024, h + .035), (.018, h + .04), (0, h + .042)],
      steel,
      cx: w - .035,
      cy: .11,
      sides: 18,
    )
    ..tube(
      [V3(w - .035, .11, h + .035), V3(w - .085, .11, h + .055)],
      .006,
      steel,
    );
}

void _islandTub(_Make m) {
  _tubShell(m, 2.5, 2.5, .055, m.mat(Matter.ceramic, m.main));
}

void _pedestalSink(_Make m) {
  final w = m.w / 2,
      d = m.d / 2,
      h = m.h,
      white = m.mat(Matter.ceramic, m.main);
  m.shape.loft(
    [
      (0, d * .3, w * .34, d * .44, 3), (.02, d * .3, w * .34, d * .44, 3), //
      (h * .12, d * .3, w * .24, d * .32, 3),
      (h * .6, d * .3, w * .22, d * .3, 3),
      (h * .76, d * .25, w * .34, d * .42, 3),
      (h * .82, d * .1, w * .7, d * .8, 3.4),
      (h * .93, 0, w * .98, d * .98, 4), (h - .008, 0, w, d, 4),
      (h - .001, 0, w - .008, d - .008, 4), (h, 0, w * .9, d * .9, 4),
      (h, -d * .14, w * .74, d * .64, 2.8),
      (h - .012, -d * .14, w * .7, d * .6, 2.6),
      (h - .07, -d * .14, w * .6, d * .5, 2.4),
      (h - .11, -d * .14, w * .36, d * .3, 2.2),
      (h - .115, -d * .14, 0, 0, 2),
    ],
    white,
    sides: 48,
  );
  m.tap(0, d * .72, h, .16, d * .62);
}

void _vanity(_Make m) {
  m.keep((i, p) => p.z1 < .97);
  final w = m.w / 2, d = m.d / 2, h = m.h;
  final stone = m.mat(Matter.stone, 0xFFDAD6CE), rx = math.min(.21, w * .62);
  m.box(-w - .006, w + .006, -d, d, h * .96, h, stone, r: .004);
  final white = m.mat(Matter.ceramic, 0xFFFDFDFD),
      c = -d * .1,
      ry = math.min(.16, d * .62);
  // Vasque posée, creuse.
  m.shape.loft(
    [
      (h, c, rx * .62, ry * .62, 2.3),
      (h + .012, c, rx * .72, ry * .72, 2.3), //
      (h + .06, c, rx * .92, ry * .92, 2.3), (h + .118, c, rx, ry, 2.3),
      (h + .122, c, rx - .004, ry - .004, 2.3),
      (h + .118, c, rx - .009, ry - .009, 2.3),
      (h + .06, c, rx * .86, ry * .84, 2.3),
      (h + .022, c, rx * .6, ry * .58, 2.2),
      (h + .016, c, 0, 0, 2),
    ],
    white,
    sides: 44,
  );
  m.shape.turn(
    [(.02, h + .019), (0, h + .021)],
    m.mat(Matter.metal, _steelTone),
    cy: c,
    sides: 14,
  );
  m.tap(0, d * .74, h, .27, d * .62);
}

void _kitchenSink(_Make m) {
  m.keep((i, p) => p.z1 < .97);
  final w = m.w / 2,
      d = m.d / 2,
      h = m.h,
      steel = m.mat(Matter.metal, _steelTone);
  final stone = m.mat(Matter.stone, 0xFFDAD6CE),
      rx = w * .74,
      y0 = -d * .66,
      y1 = d * .5;
  m
    ..holed(-w, w, -d, d, h * .96, h, -rx, rx, y0, y1, stone)
    ..basin(
      (y0 + y1) / 2,
      rx - .006,
      (y1 - y0) / 2 - .006,
      h - .004,
      .2,
      9,
      steel,
    )
    ..tap(0, d * .74, h, .36, d * .72);
}
