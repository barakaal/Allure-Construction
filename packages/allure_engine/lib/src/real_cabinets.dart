part of 'real_scene.dart';

/// Meubles à façades et appareils du mode réel : portes à cadre, tiroirs,
/// poignées sur pattes, chants adoucis, joints visibles.
final Map<String, void Function(_Make m)> _cabinets = {
  'base_cabinet': (m) => _base(m, 2),
  'drawer_cabinet': _drawerBase,
  'upper_cabinet': _upper,
  'pantry': _pantryUnit,
  'island': _islandUnit,
  'dishwasher': _dishwasher,
  'fridge': _fridge,
  'range': _range,
  'hood': _hood,
  'microwave': _microwave,
  'washer': (m) => _drum(m, clear: true),
  'dryer': (m) => _drum(m, clear: false),
  'dresser': (m) => _chest(m, 3, 2, .1),
  'nightstand': (m) => _chest(m, 2, 1, .2),
  'buffet': _buffet,
  'tv_stand': _tvStand,
  'wardrobe': _wardrobe,
  'desk': _desk,
  'vanity_double': _doubleVanity,
  'tv': _tv,
  'computer': _monitor,
  'mirror': _mirrorFrame,
  'shower': _shower,
  'radiator': _radiator,
  'ceiling_fan': _ceilingFan,
  'towel_bar': _towelBar,
  'bench': _bench,
  'patio_chair': _patioChair,
};

extension on _Make {
  int get steel => mat(Matter.metal, _steelTone);
  int get brass => mat(Matter.metal, _brassTone);
  int get dark => mat(Matter.lacquer, _darkTone);
  int get stone => mat(Matter.stone, 0xFFDAD6CE);

  /// Teinte du meuble : bois si c'en est une, sinon laque.
  int skin([int k = 0]) => mat(
    const {0xFFA9764A, 0xFFD2AC78, 0xFF8A5F41}.contains(main)
        ? Matter.wood
        : Matter.lacquer,
    main,
    k,
  );

  /// Façade à cadre : montants et traverses devant un panneau en retrait.
  void framed(
    double x0,
    double x1,
    double z0,
    double z1,
    double y,
    int mat, {
    double rail = .055,
    double thick = .02,
  }) {
    final r = math.min(rail, math.min(x1 - x0, z1 - z0) * .27);
    box(x0, x0 + r, y, y + thick, z0, z1, mat, r: .0018);
    box(x1 - r, x1, y, y + thick, z0, z1, mat, r: .0018);
    box(x0 + r, x1 - r, y, y + thick, z0, z0 + r, mat, r: .0018);
    box(x0 + r, x1 - r, y, y + thick, z1 - r, z1, mat, r: .0018);
    const e = .002;
    box(
      x0 + r - e,
      x1 - r + e,
      y + .008,
      y + thick,
      z0 + r - e,
      z1 - r + e,
      mat,
      r: .0005,
    );
  }

  /// Façade pleine, au chant adouci.
  void slab(
    double x0,
    double x1,
    double z0,
    double z1,
    double y,
    int mat, {
    double thick = .02,
    double r = .0025,
  }) => box(x0, x1, y, y + thick, z0, z1, mat, r: r);

  /// Poignée tirée de [a] à [b], portée par deux pattes jusqu'au plan [face].
  void pull(V3 a, V3 b, double face, int mat, {double r = .0055}) {
    final way = b - a;
    shape.tube([a, a + way * .5, b], r, mat, sides: 12);
    for (final e in [a, b]) {
      shape.ball(e, r, r, r, mat, sides: 10);
    }
    for (final t in [.12, .88]) {
      final p = a + way * t;
      shape.tube([p, V3(p.x, face + .002, p.z)], r * .8, mat, sides: 8);
    }
  }

  void barAcross(double x, double z, double long, double face, int mat) => pull(
    V3(x - long / 2, face - .028, z),
    V3(x + long / 2, face - .028, z),
    face,
    mat,
  );

  void barUp(double x, double z0, double z1, double face, int mat) =>
      pull(V3(x, face - .028, z0), V3(x, face - .028, z1), face, mat);

  /// Bouton tourné, face à l'avant.
  void knob(double x, double z, double face, double r, int mat) {
    shape.tube(
      [
        V3(x, face + .001, z),
        V3(x, face - r * 1.1, z),
        V3(x, face - r * 1.3, z),
      ],
      r,
      mat,
      r1: r * .9,
      sides: 18,
    );
    shape.tube(
      [V3(x, face - r * 1.3, z), V3(x, face - r * 1.3 - .001, z)],
      r * .9,
      mat,
      r1: .0002,
      sides: 18,
    );
  }

  /// Caisson et plinthe en retrait; rend le plan avant des façades.
  double carcass(double z0, double z1, int mat, {double toe = .075}) {
    final a = w / 2, b = d / 2;
    if (z0 > 0) box(-a, a, -b + .025 + toe, b, 0, z0, dark);
    box(-a, a, -b + .046, b, z0, z1, mat, r: .0015);
    return -b + .026;
  }

  /// Rangée de portes, poignées près de l'ouverture.
  void doors(
    int n,
    double x0,
    double x1,
    double z0,
    double z1,
    double y,
    int mat,
    int metal, {
    bool low = false,
    double bar = .16,
  }) {
    const gap = .0015;
    final one = (x1 - x0) / n;
    for (var i = 0; i < n; i++) {
      final a = x0 + i * one + gap, b = x0 + (i + 1) * one - gap;
      framed(a, b, z0 + gap, z1 - gap, y, mat);
      final right = n == 1 || i.isEven, x = right ? b - .028 : a + .028;
      final long = math.min(bar, (z1 - z0) * .5);
      low
          ? barUp(x, z0 + .06, z0 + .06 + long, y, metal)
          : barUp(x, z1 - .06 - long, z1 - .06, y, metal);
    }
  }

  void drawers(
    int rows,
    int cols,
    double x0,
    double x1,
    double z0,
    double z1,
    double y,
    int mat,
    int metal, {
    bool frame = false,
  }) {
    const gap = .0015;
    final one = (x1 - x0) / cols, tall = (z1 - z0) / rows;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final a = x0 + c * one + gap, b = x0 + (c + 1) * one - gap;
        final e = z0 + r * tall + gap, f = z0 + (r + 1) * tall - gap;
        frame
            ? framed(a, b, e, f, y, mat, rail: .045)
            : slab(a, b, e, f, y, mat);
        barAcross(
          (a + b) / 2,
          frame ? (e + f) / 2 : f - math.min(.05, tall * .35),
          math.min(.2, one * .4),
          y,
          metal,
        );
      }
    }
  }

  void counterTop(double z0) =>
      box(-w / 2, w / 2, -d / 2, d / 2, z0, h, stone, r: .004);

  /// Pieds tournés, en retrait des coins.
  void feet(double z, int mat, {double inset = .05, double r = .016}) {
    for (final x in [-1.0, 1.0]) {
      for (final y in [-1.0, 1.0]) {
        leg(
          x * (w / 2 - inset),
          y * (d / 2 - inset),
          z,
          mat,
          r: r,
          lean: V3(x * .018, y * .018, 0),
        );
      }
    }
  }
}

// ------------------------------------------------------------------- Cuisine

void _base(_Make m, int n, {bool top = true}) {
  final z = m.h * .96, skin = m.skin(), y = m.carcass(.1, z, skin);
  m.doors(n, -m.w / 2, m.w / 2, .1, z - .008, y, skin, m.steel);
  if (top) m.counterTop(z);
}

void _drawerBase(_Make m) {
  final z = m.h * .96, skin = m.skin(), y = m.carcass(.1, z, skin);
  final w = m.w / 2, cut = z - .008 - .16;
  m
    ..drawers(1, 1, -w, w, cut, z - .008, y, skin, m.steel)
    ..drawers(2, 1, -w, w, .1, cut, y, skin, m.steel, frame: true)
    ..counterTop(z);
}

void _upper(_Make m) {
  final w = m.w / 2, d = m.d / 2, skin = m.skin();
  m
    ..box(-w, w, -d + .021, d, 0, m.h, skin, r: .0015)
    ..doors(2, -w, w, 0, m.h, -d, skin, m.steel, low: true, bar: .13);
}

void _pantryUnit(_Make m) {
  final w = m.w / 2, skin = m.skin(), y = m.carcass(.09, m.h, skin);
  final cut = m.h * .58;
  m
    ..doors(2, -w, w, .09, cut, y, skin, m.steel, bar: .3)
    ..doors(2, -w, w, cut, m.h, y, skin, m.steel, low: true, bar: .3);
}

void _islandUnit(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, skin = m.skin(), z = h - .04;
  final back = d * .4;
  m
    ..box(-w + .06, w - .06, -d + .13, back - .04, 0, .1, m.dark)
    ..box(-w + .03, w - .03, -d + .071, back, .1, z, skin, r: .0015)
    ..drawers(
      1,
      3,
      -w + .03,
      w - .03,
      z - .17,
      z - .006,
      -d + .05,
      skin,
      m.brass,
    )
    ..doors(3, -w + .03, w - .03, .1, z - .17, -d + .05, skin, m.brass);
  // Joues et dos à cadres, vus du côté des tabourets.
  for (var i = 0; i < 3; i++) {
    final one = (m.w - .06) / 3, a = -w + .03 + one * i;
    m.framed(a, a + one, .1, z, back, skin, rail: .07, thick: .016);
  }
  m.box(-w, w, -d, d, z, h, m.stone, r: .005);
}

void _dishwasher(_Make m) {
  final w = m.w / 2, d = m.d / 2, z = m.h * .96;
  final inox = m.skin2();
  m
    ..box(-w, w, -d + .1, d, 0, .1, m.dark)
    ..box(-w, w, -d + .05, d, .1, z, m.dark, r: .001)
    ..slab(
      -w + .003,
      w - .003,
      .105,
      z - .006,
      -d + .02,
      inox,
      thick: .03,
      r: .006,
    )
    ..pull(
      V3(-w + .06, -d - .018, z - .09),
      V3(w - .06, -d - .018, z - .09),
      -d + .02,
      m.steel,
      r: .009,
    )
    ..counterTop(z);
}

extension on _Make {
  /// Tôle de l'appareil : inox, ou laque si l'on a choisi une autre couleur.
  int skin2() => main == 0xFFBFC6CC || main == 0xFF8E979E
      ? mat(Matter.metal, main)
      : mat(Matter.lacquer, main);
}

void _fridge(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, inox = m.skin2();
  final face = -d + .012, back = -d + .085, cut = h * .37;
  m
    ..box(-w + .004, w - .004, back + .008, d, .03, h - .012, m.dark, r: .004)
    ..box(-w + .03, w - .03, back + .03, d - .03, 0, .03, m.dark);
  void door(double a, double b, double e, double f) =>
      m.box(a, b, face, back, e, f, inox, r: .011);
  door(-w, -.002, cut + .004, h);
  door(.002, w, cut + .004, h);
  door(-w, w, .045, cut - .004);
  for (final x in [-.035, .035]) {
    m.pull(
      V3(x, face - .042, cut + h * .1),
      V3(x, face - .042, h * .9),
      face,
      m.steel,
      r: .0105,
    );
  }
  m.pull(
    V3(-w + .12, face - .042, cut - .08),
    V3(w - .12, face - .042, cut - .08),
    face,
    m.steel,
    r: .0105,
  );
  // Charnières couvertes et petite marque.
  for (final x in [-1.0, 1.0]) {
    m.box(
      x * (w - .05) - .035,
      x * (w - .05) + .035,
      face + .02,
      back + .05,
      h - .012,
      h + .006,
      m.dark,
      r: .003,
    );
  }
  m.box(
    -w + .05,
    -w + .1,
    face - .001,
    face + .002,
    h - .09,
    h - .078,
    m.steel,
  );
}

void _range(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, inox = m.skin2();
  final glass = m.mat(Matter.screen, 0xFF14171A), y = -d + .05;
  m
    ..box(-w, w, y + .025, d, .02, h - .012, m.dark, r: .002)
    ..box(-w + .02, w - .02, y + .06, d, 0, .02, m.dark)
    // Tiroir, porte du four, bandeau.
    ..slab(-w + .002, w - .002, .06, .2, y, inox, thick: .026, r: .004)
    ..slab(-w + .002, w - .002, .206, h * .8, y, inox, thick: .026, r: .004)
    ..box(-w + .075, w - .075, y - .002, y + .01, .29, h * .66, glass, r: .001)
    ..slab(-w, w, h * .81, h - .012, y - .008, inox, thick: .034, r: .005)
    ..pull(
      V3(-w + .05, y - .045, h * .745),
      V3(w - .05, y - .045, h * .745),
      y,
      m.steel,
      r: .0095,
    );
  for (var i = 0; i < 5; i++) {
    final x = -w * .74 + w * .37 * i;
    m
      ..knob(x, h * .895, y - .008, .0235, m.dark)
      ..knob(x, h * .895, y - .008, .0205, m.steel);
  }
  // Table vitrée, foyers marqués par des filets.
  m.box(-w, w, y - .004, d, h - .012, h, glass, r: .003);
  final line = m.mat(Matter.lacquer, 0xFF8C9297);
  for (final (x, yy, r) in [
    (-w * .48, -d * .28, .105),
    (w * .48, -d * .28, .085),
    (-w * .48, d * .48, .08),
    (w * .48, d * .48, .105),
  ]) {
    for (final k in [r, r * .62]) {
      m.shape.turn(
        [(k, h + .0006), (k - .0025, h + .0006)],
        line,
        cx: x,
        cy: yy,
        sides: 44,
      );
    }
  }
}

void _hood(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, inox = m.skin2();
  final low = math.min(.055, h * .12), slope = h * .42;
  m.box(-w, w, -d, d, 0, low, inox, r: .003);
  final cw = w * .38, cd = d * .5;
  // Tronc de pyramide jusqu'à la cheminée.
  V3 ringAt(double u, double v) {
    final hw = w - .004 + (cw - w) * v, y0 = -d + .004 + 2 * (d - cd) * v;
    final yb = d - .001, side = (u * 4).floor().clamp(0, 3), t = u * 4 - side;
    final z = low + (slope - low) * v;
    return switch (side) {
      0 => V3(-hw + 2 * hw * t, y0, z),
      1 => V3(hw, y0 + (yb - y0) * t, z),
      2 => V3(hw - 2 * hw * t, yb, z),
      _ => V3(-hw, yb + (y0 - yb) * t, z),
    };
  }

  for (var s = 0; s < 4; s++) {
    m.shape.sheet(
      4,
      4,
      (u, v) => ringAt((s + u.clamp(0, .99999)) / 4, v),
      inox,
    );
  }
  m
    ..box(-cw, cw, d - 2 * cd, d, slope - .002, h, inox, r: .003)
    ..box(-w * .8, w * .8, -d * .75, d * .75, -.002, .004, m.steel);
  for (var i = 0; i < 4; i++) {
    m.knob(w * .5 + i * .03, low / 2, -d, .007, m.steel);
  }
}

void _microwave(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, inox = m.skin2(), y = -d + .03;
  final split = w * .5;
  final glass = m.mat(Matter.screen, 0xFF14171A);
  m
    ..box(-w, w, y + .02, d, .012, h, m.dark, r: .004)
    ..slab(-w, split, .012, h, y, inox, thick: .024, r: .005)
    ..slab(split + .002, w, .012, h, y, m.dark, thick: .024, r: .005)
    ..box(-w + .03, split - .055, y - .001, y + .01, .05, h - .04, glass)
    ..barUp(split - .025, .05, h - .04, y, m.steel)
    ..box(
      split + .02,
      w - .018,
      y - .001,
      y + .01,
      h - .075,
      h - .035,
      m.mat(Matter.screen, 0xFF1D3A3E),
    )
    ..knob((split + w) / 2, .07, y, .022, m.steel);
  final key = m.mat(Matter.lacquer, 0xFF5B6167);
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      final x = split + .03 + c * (w - split - .06) / 2, z = h * .45 + r * .022;
      m.box(x - .008, x + .008, y - .002, y + .002, z, z + .012, key, r: .001);
    }
  }
}

/// Laveuse ou sécheuse : hublot cerclé, tambour, bandeau et molette.
void _drum(_Make m, {required bool clear}) {
  final w = m.w / 2, d = m.d / 2, h = m.h, skin = m.skin(), y = -d + .04;
  final r = math.min(w * .62, h * .24), z = h * .45;
  m
    ..box(-w, w, y, d, .015, h, skin, r: .014)
    ..box(-w + .03, w - .03, y + .03, d - .03, 0, .02, m.dark)
    ..box(-w + .012, w - .012, y - .003, y + .01, h * .84, h * .96, m.dark);
  // Le hublot se tourne autour d'un axe horizontal.
  void hub(List<(double, double)> profile, int mat) => m.shape.sheet(
    48,
    profile.length - 1,
    (u, v) {
      final (rr, out) = profile[(v * (profile.length - 1)).round()];
      final a = 2 * math.pi * u;
      return V3(rr * math.cos(a), y - out, z + rr * math.sin(a));
    },
    mat,
    loop: true,
  );
  hub([
    (r, 0), (r, .012), (r * .97, .024), (r * .9, .03), //
    (r * .82, .026), (r * .78, .012),
  ], m.steel);
  hub([
    (r * .79, .013), (r * .62, .02), (r * .4, .026), //
    (r * .2, .029), (0, .03),
  ], m.mat(clear ? Matter.screen : Matter.lacquer, 0xFF23282D));
  m
    ..box(r * .86, r * .99, y - .038, y - .02, z - .05, z + .05, m.steel)
    ..knob(0, h * .9, y - .003, .028, m.steel)
    ..box(
      w * .25,
      w * .75,
      y - .005,
      y,
      h * .87,
      h * .93,
      m.mat(Matter.screen, 0xFF1D3A3E),
    )
    ..slab(-w * .85, -w * .3, h * .86, h * .94, y - .006, skin, thick: .008);
}

// -------------------------------------------------------------------- Commodes

void _chest(_Make m, int rows, int cols, double foot) {
  final w = m.w / 2, d = m.d / 2, h = m.h, z = h * foot, wood = m.skin();
  final y = -d + .012;
  m
    ..feet(z + .01, m.mat(Matter.wood, 0xFF5B4030), r: .017)
    ..box(-w + .006, w - .006, y + .021, d - .004, z, h - .022, wood)
    ..drawers(
      rows,
      cols,
      -w + .012,
      w - .012,
      z + .012,
      h - .028,
      y,
      m.skin(3),
      m.brass,
    )
    ..box(-w, w, -d, d, h - .024, h, m.skin(5), r: .007);
}

void _buffet(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, z = h * .14, wood = m.skin();
  final y = -d + .012, cut = h * .72;
  m
    ..feet(z + .01, m.mat(Matter.metal, _brassTone), r: .012)
    ..box(-w + .006, w - .006, y + .021, d - .004, z, h - .022, wood)
    ..drawers(1, 3, -w + .012, w - .012, cut, h - .028, y, m.skin(3), m.brass)
    ..doors(3, -w + .012, w - .012, z + .012, cut, y, m.skin(4), m.brass)
    ..box(-w, w, -d, d, h - .024, h, m.skin(5), r: .007);
}

/// Meuble télé : deux portes de lattes encadrent une niche ouverte.
void _tvStand(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, z = h * .24, wood = m.skin();
  const t = .02;
  m
    ..feet(z + .005, m.dark, inset: .08, r: .013)
    ..box(-w, w, -d, d, h - t, h, m.skin(5), r: .005)
    ..box(-w, w, -d, d, z, z + t, wood, r: .005)
    ..box(-w, -w + t, -d, d, z + t, h - t, wood)
    ..box(w - t, w, -d, d, z + t, h - t, wood)
    ..box(-w + t, w - t, d - .01, d, z + t, h - t, wood)
    ..box(-w / 3 - t, -w / 3, -d + .02, d, z + t, h - t, wood)
    ..box(w / 3, w / 3 + t, -d + .02, d, z + t, h - t, wood)
    ..box(
      -w / 3,
      w / 3,
      -d + .03,
      d - .01,
      (z + h) / 2 - .008,
      (z + h) / 2 + .008,
      wood,
    );
  for (final (a, b) in [(-w + t, -w / 3 - t), (w / 3 + t, w - t)]) {
    m.box(a, b, -d + .016, -d + .026, z + t, h - t, m.dark);
    final n = ((b - a) / .022).round();
    for (var i = 0; i < n; i++) {
      final x = a + (i + .5) * (b - a) / n;
      m.box(
        x - .0075,
        x + .0075,
        -d + .002,
        -d + .017,
        z + t + .002,
        h - t - .002,
        m.skin(i % 7),
        r: .003,
      );
    }
  }
}

void _wardrobe(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, skin = m.skin();
  final y = -d + .012;
  m
    ..box(-w + .02, w - .02, y + .05, d, 0, .07, m.dark)
    ..box(-w, w, y + .021, d, .07, h - .03, skin)
    ..box(-w - .008, w + .008, -d, d, h - .03, h, skin, r: .009);
  for (final s in [-1.0, 1.0]) {
    final a = s < 0 ? -w + .002 : .0015, b = s < 0 ? -.0015 : w - .002;
    m
      ..framed(a, b, .072, h * .34, y, skin, rail: .07)
      ..framed(a, b, h * .34, h - .032, y, skin, rail: .07)
      ..barUp(s * .04, h * .42, h * .58, y, m.brass);
  }
}

void _desk(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, wood = m.skin();
  final x0 = w * .4, y = -d + .03, z = h - .03;
  m
    ..box(-w, w, -d, d, z, h, m.skin(5), r: .006)
    ..box(x0, w - .02, y + .021, d - .02, .06, z, wood)
    ..box(x0 + .02, w - .04, y + .05, d - .04, 0, .06, m.dark)
    ..drawers(3, 1, x0, w - .02, .06, z - .004, y, m.skin(3), m.brass);
  // Piétement de métal, en cadre.
  final metal = m.dark;
  for (final yy in [-d + .06, d - .06]) {
    m.box(-w + .03, -w + .06, yy - .015, yy + .015, 0, z, metal, r: .003);
  }
  m
    ..box(-w + .03, -w + .06, -d + .06, d - .06, 0, .03, metal, r: .003)
    ..box(-w + .03, -w + .06, -d + .06, d - .06, z - .03, z, metal, r: .003);
}

// --------------------------------------------------------------- Salle de bain

/// Vasque posée, creuse, avec sa bonde.
void _vessel(_Make m, double x, double c, double rx, double ry) {
  final h = m.h;
  m.shape
    ..loft(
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
      m.mat(Matter.ceramic, 0xFFFDFDFD),
      cx: x,
      sides: 44,
    )
    ..turn([(.02, h + .019), (0, h + .021)], m.steel, cx: x, cy: c, sides: 14);
}

void _doubleVanity(_Make m) {
  _base(m, 4);
  final d = m.d / 2, c = -d * .1;
  for (final x in [-m.w / 4, m.w / 4]) {
    _vessel(m, x, c, math.min(.21, m.w * .16), math.min(.16, d * .62));
    m.tap(x, d * .74, m.h, .27, d * .62);
  }
}

void _mirrorFrame(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, frame = m.skin3();
  const t = .012;
  m
    ..box(-w, -w + t, -d, d, 0, h, frame, r: .003)
    ..box(w - t, w, -d, d, 0, h, frame, r: .003)
    ..box(-w + t, w - t, -d, d, 0, t, frame, r: .003)
    ..box(-w + t, w - t, -d, d, h - t, h, frame, r: .003)
    ..box(
      -w + t - .001,
      w - t + .001,
      -d + .008,
      d,
      t - .001,
      h - t + .001,
      m.mat(Matter.mirror, 0xFFCFE3EC),
      plain: true,
    );
}

extension on _Make {
  int skin3() => main == 0xFFC9A24B ? brass : skin();
}

/// Douche : receveur creux, parois de verre serties, pomme et colonne.
void _shower(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, steel = m.steel;
  final white = m.mat(Matter.ceramic, 0xFFFDFDFD);
  final glass = m.mat(Matter.glass, 0x559FD0E2), top = h * .95;
  const rim = .07, lip = .05;
  m
    ..box(-w, w, -d, d, 0, .022, white)
    ..box(-w, w, -d, -d + rim, .018, .075, white, r: .012)
    ..box(-w, w, d - lip, d, .018, .075, white, r: .012)
    ..box(-w, -w + lip, -d + .02, d - .02, .018, .075, white, r: .012)
    ..box(w - lip, w, -d + .02, d - .02, .018, .075, white, r: .012);
  m.shape
    ..turn([(.055, .0225), (.054, .025), (0, .025)], steel, sides: 24)
    ..turn([(.04, .0256), (0, .0256)], m.dark, sides: 20);
  // Verre : une porte devant, deux côtés.
  const e = .004;
  m
    ..box(-w + .02, -.004, -d + .03, -d + .03 + 2 * e, .08, top, glass)
    ..box(.004, w - .02, -d + .03, -d + .03 + 2 * e, .08, top, glass)
    ..box(-w + .012, -w + .012 + 2 * e, -d + .045, d, .075, top, glass)
    ..box(w - .012 - 2 * e, w - .012, -d + .045, d, .075, top, glass)
    ..box(-w, w, -d + .024, -d + .044, top, top + .018, steel, r: .003)
    ..pull(
      V3(.05, -d + .002, h * .42),
      V3(.05, -d + .002, h * .62),
      -d + .03,
      steel,
      r: .008,
    );
  for (final z in [h * .2, h * .8]) {
    m.box(w - .05, w - .012, -d + .022, -d + .046, z, z + .06, steel);
  }
  // Colonne, mitigeur et pomme de pluie.
  final y = d - .045, z = h * .97, out = d * .55;
  m.shape
    ..tube(
      [
        V3(0, y, h * .52),
        V3(0, y, z - .05),
        for (var i = 1; i <= 6; i++)
          V3(
            0,
            y - .05 * (1 - math.cos(math.pi / 2 * i / 6)),
            z - .05 + .05 * math.sin(math.pi / 2 * i / 6),
          ),
        V3(0, y - out, z),
      ],
      .01,
      steel,
      sides: 12,
    )
    ..turn(
      [
        (0, z - .052), (.112, z - .052), (.115, z - .048), //
        (.112, z - .042), (.02, z - .034), (.016, z),
      ],
      steel,
      cy: y - out,
      sides: 40,
    );
  m
    ..box(-.13, .13, y - .025, y + .025, h * .5, h * .5 + .045, steel, r: .018)
    ..box(-.03, .03, y, d, h * .5 + .005, h * .5 + .04, steel)
    ..box(-.012, .012, y, d, h * .86, h * .86 + .024, steel);
  for (final x in [-.13, .13]) {
    m.shape.tube(
      [
        V3(x, y, h * .5 + .022),
        V3(x + x.sign * .03, y, h * .5 + .022),
        V3(x + x.sign * .031, y, h * .5 + .022),
      ],
      .021,
      steel,
      sides: 16,
    );
  }
}

/// Barre, et serviette pliée dessus qui tombe devant et derrière.
void _towelBar(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, steel = m.steel;
  final z = h - .012, y = -d * .25;
  m.shape.tube([V3(-w, y, z), V3(0, y, z), V3(w, y, z)], .009, steel);
  for (final x in [-w + .012, w - .012]) {
    m.shape.tube([V3(x, y, z), V3(x, d - .006, z)], .007, steel);
    m.box(x - .02, x + .02, d - .008, d, z - .02, z + .012, steel, r: .003);
  }
  final cloth = m.mat(Matter.fabric, m.main), half = w * .6;
  const over = .016;
  V3 fold(double u, double v, double out) {
    final x = -half + 2 * half * u, front = h * .94, back = h * .72;
    final s = v * (front + back + math.pi * over);
    final wave = .004 * math.sin(u * 13 + 1) + .002 * math.sin(u * 31);
    final r = over + out;
    if (s < front) {
      final k = 1 - s / front;
      return V3(x, y - r - wave * k, z - (front - s));
    }
    if (s < front + math.pi * over) {
      final a = (s - front) / over;
      return V3(x, y - r * math.cos(a), z + r * math.sin(a));
    }
    final k = (s - front - math.pi * over) / back;
    return V3(x, y + r + wave * k * .4, z - k * back);
  }

  m.shape
    ..sheet(28, 40, (u, v) => fold(u, v, 0), cloth)
    ..sheet(28, 40, (u, v) => fold(u, v, -.007), cloth, flip: true);
  // Liteaux tissés près du bas.
  for (final v in [.05, .07]) {
    m.shape.tube(
      [for (var i = 0; i <= 20; i++) fold(i / 20, v, .0005)],
      .0022,
      m.mat(Matter.fabric, _linenTone),
      sides: 5,
    );
  }
}

// ---------------------------------------------------------------------- Écrans

void _tv(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h;
  final body = m.mat(Matter.lacquer, 0xFF15171A);
  m
    ..box(-w, w, -d, -d + .012, 0, h, body, r: .004)
    ..box(-w * .7, w * .7, -d + .011, d - .012, h * .08, h * .7, body, r: .012)
    ..box(-w * .25, w * .25, d - .02, d, h * .3, h * .6, m.dark)
    ..box(
      -w + .006,
      w - .006,
      -d - .0006,
      -d + .004,
      .012,
      h - .006,
      m.mat(Matter.screen, 0xFF2F3E4C),
      plain: true,
    );
}

void _monitor(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, steel = m.steel;
  final body = m.mat(Matter.lacquer, 0xFF15171A), y = -d * .1;
  m
    ..box(-w * .38, w * .38, -d * .55, d, 0, .009, steel, r: .004)
    ..box(-.022, .022, d * .35, d * .35 + .012, .006, h * .55, steel, r: .004)
    ..box(-.05, .05, y + .01, d * .35 + .002, h * .5, h * .62, body, r: .01)
    ..box(-w, w, y, y + .012, h * .22, h, body, r: .004)
    ..box(-w * .6, w * .6, y + .011, y + .03, h * .34, h * .85, body, r: .01)
    ..box(
      -w + .007,
      w - .007,
      y - .0006,
      y + .004,
      h * .22 + .014,
      h - .007,
      m.mat(Matter.screen, 0xFF3D5872),
      plain: true,
    );
}

// --------------------------------------------------------------------- Confort

/// Radiateur à colonnes de fonte.
void _radiator(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, skin = m.skin();
  final n = math.max(4, (m.w / .05).round()), one = m.w / n;
  for (final (a, b) in [(-1.0, 0.0), (0.0, 1.0)]) {
    final c = (a + b) / 2 * d, r = math.min(one * .4, d * .42);
    for (var i = 0; i < n; i++) {
      final x = -w + (i + .5) * one;
      m.shape.tube(
        [
          V3(x, c, .03), V3(x, c, .06), V3(x, c, h / 2), //
          V3(x, c, h - .03), V3(x, c, h - .004),
        ],
        r,
        skin,
        sides: 12,
      );
      m.shape
        ..ball(V3(x, c, h - .006), r, r, .006, skin, sides: 12)
        ..ball(V3(x, c, .03), r, r, .012, skin, sides: 12);
    }
  }
  for (final z in [.075, h - .055]) {
    m.box(
      -w + .004,
      w - .004,
      -d * .75,
      d * .75,
      z - .017,
      z + .017,
      skin,
      r: .012,
    );
  }
  for (final x in [-w + .03, w - .03]) {
    m.box(x - .012, x + .012, -d * .8, d, 0, .04, skin, r: .004);
  }
  m.knob(-w + .02, .075, -d * .75, .013, m.brass);
}

/// Ventilateur : moteur galbé, pales vrillées, globe d'opale.
void _ceilingFan(_Make m) {
  final r = m.w / 2, h = m.h, metal = m.mat(Matter.metal, 0xFF8E979E);
  final wood = m.skin();
  m.shape
    ..turn(
      [(.02, h * .84), (.05, h * .9), (.062, h * .96), (.064, h)],
      metal,
      sides: 28,
    )
    ..tube([V3(0, 0, h * .55), V3(0, 0, h * .88)], .011, metal, sides: 12)
    ..turn(
      [
        (.03, h * .3), (.09, h * .31), (.108, h * .36), //
        (.108, h * .46), (.09, h * .53), (.03, h * .58), (0, h * .58),
      ],
      metal,
      sides: 36,
    )
    ..turn(
      [
        for (var i = 0; i <= 8; i++)
          (
            .092 * math.sin(i / 8 * math.pi / 2),
            h * .3 - .075 * math.cos(i / 8 * math.pi / 2),
          ),
      ],
      m.mat(Matter.glow, 0xFFFFE9B0),
      sides: 32,
    );
  for (var k = 0; k < 5; k++) {
    final a = k * 2 * math.pi / 5 + .3, c = math.cos(a), s = math.sin(a);
    V3 at(double along, double side, double z) =>
        V3(along * c - side * s, along * s + side * c, z);
    m.shape.tube(
      [at(.09, 0, h * .4), at(.14, 0, h * .41), at(r * .32, 0, h * .43)],
      .009,
      metal,
    );
    for (final up in [true, false]) {
      m.shape.sheet(
        8,
        24,
        (u, v) {
          final p = 2 * u - 1, x = r * (.24 + .755 * v);
          // Bout arrondi, corde un peu plus large au milieu.
          final tip = v > .93
              ? math.sqrt(math.max(0, 1 - math.pow((v - .93) / .07, 2) * .85))
              : 1.0;
          final half = (.052 + .014 * math.sin(math.pi * v)) * tip;
          final thick = .003 * (1 - p * p * p * p);
          return at(
            x,
            p * half,
            h * .44 + p * half * .2 + (up ? thick : -thick),
          );
        },
        wood,
        flip: !up,
      );
    }
  }
  m.lamp(V3(0, 0, h * .3 - .1), .07, .5, down: true);
}

// -------------------------------------------------------------- Bancs et jardin

void _bench(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, wood = m.skin();
  const n = 3;
  final one = (m.d - .02) / n;
  for (var i = 0; i < n; i++) {
    final y = -d + i * (one + .01);
    m.box(-w, w, y, y + one, h - .035, h, m.skin(i), r: .006);
  }
  for (final x in [-w + .09, w - .09]) {
    m.box(x - .02, x + .02, -d + .02, d - .02, h - .075, h - .034, wood);
  }
  m.feet(h - .05, m.dark, inset: .075, r: .015);
  for (var i = 0; i < 4; i++) {
    final y = -d + .07 + i * (m.d - .14) / 3;
    m.shape.tube(
      [V3(-w + .07, y, h * .3), V3(0, y, h * .3), V3(w - .07, y, h * .3)],
      .007,
      m.dark,
    );
  }
}

/// Fauteuil de jardin à lattes, dossier incliné.
void _patioChair(_Make m) {
  final w = m.w / 2, d = m.d / 2, h = m.h, wood = m.skin(), sit = h * .47;
  for (final x in [-w + .03, w - .03]) {
    m.shape
      ..tube(
        [
          V3(x, -d + .03, 0),
          V3(x, -d + .035, sit * .7),
          V3(x, -d + .04, h * .66),
        ],
        .018,
        wood,
        sides: 12,
      )
      ..tube(
        [V3(x, d - .02, 0), V3(x, d - .1, sit), V3(x, d - .02, h - .01)],
        .018,
        wood,
        sides: 12,
      );
    m
      ..box(
        x - .032,
        x + .032,
        -d,
        d - .05,
        h * .66,
        h * .66 + .022,
        wood,
        r: .009,
      )
      ..box(x - .012, x + .012, -d + .04, d - .1, sit - .07, sit - .02, wood);
  }
  for (var i = 0; i < 7; i++) {
    final y = -d + .02 + i * (m.d - .14) / 7;
    m.box(-w + .035, w - .035, y, y + .058, sit - .02, sit, m.skin(i), r: .006);
  }
  // Lattes du dossier, cintrées.
  for (var i = 0; i < 6; i++) {
    final x = (i - 2.5) * (m.w - .13) / 6;
    for (final front in [true, false]) {
      m.shape.sheet(
        3,
        12,
        (u, v) {
          final z = sit + .03 + (h - sit - .05) * v;
          final y = d - .105 + .085 * v * v + .02 * v;
          return V3(x + (u - .5) * .062, y + (front ? -.007 : .007), z);
        },
        m.skin(i),
        flip: !front,
      );
    }
  }
  m
    ..box(-w + .03, w - .03, d - .055, d - .02, h - .05, h, wood, r: .009)
    ..box(-w + .03, w - .03, d - .11, d - .08, sit + .01, sit + .05, wood);
}
