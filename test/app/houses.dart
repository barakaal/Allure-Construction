import 'package:allure_engine/allure_engine.dart';

/// Maisons difficiles à dessiner, pour les essais de rendu.
Rational _m(num v) => fromDouble(v.toDouble());

Plan _rect(Plan p, String name, num x, num y, num w, num d, {num h = 2.44}) =>
    p.addRectangle(
      name: name,
      length: Quantity(_m(w), Dimension.linear),
      width: Quantity(_m(d), Dimension.linear),
      height: Quantity(_m(h), Dimension.linear),
      thickness: Quantity.of('9/2', Unit.inch),
      origin: Pt(_m(x), _m(y)),
    );

Plan _poly(String name, List<(num, num)> pts, {num h = 2.44}) =>
    Plan.empty.addPolygon(
      name: name,
      axis: [for (final (x, y) in pts) Pt(_m(x), _m(y))],
      height: Quantity(_m(h), Dimension.linear),
      thickness: Quantity.of('9/2', Unit.inch),
    );

Plan _shell(
  Plan p, {
  LevelRole role = LevelRole.storey,
  RoofType roof = RoofType.gable,
  String cladding = 'vinyl',
  int turn = 0,
}) => p.updateShell(
  Shell(
    role: role,
    floorAbove: p.shell.floorAbove,
    cladding: claddings.containsKey(cladding) ? cladding : defaultCladding,
    roof: role == LevelRole.basement
        ? null
        : RoofSpec(
            type: roof,
            rise: RoofSpec.standard(roof).rise,
            overhang: RoofSpec.standard(roof).overhang,
            covering: RoofSpec.standard(roof).covering,
            turn: turn,
          ),
  ),
);

Plan _add(Plan p, String type, num x, num y, {num angle = 0}) {
  final i = newItem(itemType(type), p);
  return p.addItem(
    i.copyWith(
      at: Pt(_m(x), _m(y)),
      angle: _m(angle),
      height: isStairs(type) ? p.storeyHeight : null,
    ),
  );
}

Plan _windows(Plan p) {
  var out = p;
  for (final w in p.walls.values) {
    if (p.roomsOf(w.id).length != 1 || p.wallLength(w) < _m(2)) continue;
    out = out.addOpening(
      wallId: w.id,
      kind: OpeningKind.window,
      offset: Quantity(p.wallLength(w) / rat(2) - _m(.5), Dimension.linear),
      width: Quantity(_m(1), Dimension.linear),
      height: Quantity(_m(1), Dimension.linear),
      sill: Quantity(_m(1), Dimension.linear),
    );
  }
  return out;
}

/// Pièce accolée au mur de droite de la première.
Plan _beside(Plan p, String name, num depth, {num? h}) {
  final right = p.walls.values.reduce(
    (a, b) => p.start(a).x + p.end(a).x > p.start(b).x + p.end(b).x ? a : b,
  );
  final out = p.addAdjacent(
    wallId: right.id,
    name: name,
    depth: Quantity(_m(depth), Dimension.linear),
    thickness: Quantity.of('9/2', Unit.inch),
  );
  return h == null
      ? out
      : out.updateRoom(
          out.rooms.keys.last,
          ceilingHeight: Quantity(_m(h), Dimension.linear),
        );
}

Building _build(List<(String, Plan)> plans) =>
    Building([for (final (n, p) in plans) (n, n, p)]);

Plan _on(
  Plan p,
  FoundationType t, [
  FoundationSpec Function(FoundationSpec)? f,
]) {
  final s = FoundationSpec.standard(t);
  return p.updateShell(
    p.shell.copyWith(foundation: () => f == null ? s : f(s)),
  );
}

Plan _door(Plan p) => p.addOpening(
  wallId: p.walls.values
      .firstWhere(
        (w) => p.roomsOf(w.id).length == 1 && p.openingsOf(w.id).isEmpty,
        orElse: () => p.walls.values.first,
      )
      .id,
  kind: OpeningKind.door,
  offset: Quantity(_m(.4), Dimension.linear),
  width: Quantity(_m(.9), Dimension.linear),
  height: Quantity(_m(2), Dimension.linear),
  sill: Quantity(_m(0), Dimension.linear),
);

final Map<String, Building Function()> houses = {
  for (final t in FoundationType.values)
    if (t != FoundationType.full)
      'fond_${t.name}': () => _build([
        (
          'Rez',
          _on(
            _shell(
              _door(_windows(_rect(Plan.empty, 'Salon', 0, 0, 8, 6))),
              cladding: 'wood',
            ),
            t,
            (s) => s.copyWith(
              foam: () => t.onGround ? rat('508/10000') : null,
              wing: () => t == FoundationType.slab ? rat('6/10') : null,
            ),
          ),
        ),
      ]),
  'fond_sous_sol': () {
    const l = [(0, 0), (9, 0), (9, 5), (5, 5), (5, 9), (0, 9)];
    var low = _poly('Sous-sol', l);
    for (final w in low.walls.values.take(3)) {
      low = low.addOpening(
        wallId: w.id,
        kind: OpeningKind.window,
        offset: Quantity(_m(1.5), Dimension.linear),
        width: Quantity(_m(1), Dimension.linear),
        height: Quantity(_m(.5), Dimension.linear),
        sill: Quantity(_m(1.75), Dimension.linear),
      );
    }
    return _build([
      ('Rez', _shell(_door(_windows(_poly('Rez', l))))),
      (
        'Sous-sol',
        _on(
          _shell(low, role: LevelRole.basement, cladding: 'concrete'),
          FoundationType.full,
          (s) => s.copyWith(exposed: _m(.9)),
        ),
      ),
    ]);
  },
  'trois': () {
    final p = _windows(
      _beside(_rect(Plan.empty, 'Salon', 0, 0, 5, 6), 'Chambre', 4),
    );
    final low = _shell(_add(p, 'stairs_u', 2, 3.5));
    final up = levelFrom(low, LevelCopy.rooms);
    return _build([
      ('Rez', low),
      ('Étage 1', _shell(_add(up, 'bed_queen', 7, 3))),
      ('Étage 2', _shell(levelFrom(up, LevelCopy.rooms), roof: RoofType.hip)),
    ]);
  },
  'retrait': () => _build([
    ('Rez', _shell(_windows(_rect(Plan.empty, 'Grand', 0, 0, 10, 8)))),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Petit', 2, 2, 5, 4)))),
  ]),
  'porte_a_faux': () => _build([
    ('Rez', _shell(_windows(_rect(Plan.empty, 'Bas', 2, 2, 5, 4)))),
    (
      'Étage',
      _shell(
        _windows(_rect(Plan.empty, 'Haut', 0, 0, 10, 8)),
        roof: RoofType.hip,
      ),
    ),
  ]),
  'decale': () => _build([
    ('Rez', _shell(_windows(_rect(Plan.empty, 'Bas', 0, 0, 7, 6)))),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Haut', 3, 2, 7, 6)))),
  ]),
  'en_L': () {
    final l = _add(
      _windows(
        _poly('Salon en L', [(0, 0), (9, 0), (9, 4), (4, 4), (4, 9), (0, 9)]),
      ),
      'stairs',
      2,
      6,
    );
    return _build([
      ('Rez', _shell(l)),
      (
        'Étage',
        _shell(
          _windows(
            _poly('Palier', [(0, 0), (9, 0), (9, 4), (4, 4), (4, 9), (0, 9)]),
          ),
        ),
      ),
    ]);
  },
  'L_et_carre': () => _build([
    (
      'Rez',
      _shell(
        _windows(
          _poly('Bas', [(0, 0), (9, 0), (9, 4), (4, 4), (4, 9), (0, 9)]),
        ),
        roof: RoofType.hip,
      ),
    ),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Tour', 0, 0, 4, 4)))),
  ]),
  'sous_sol': () {
    final p = _windows(_rect(Plan.empty, 'Salon', 0, 0, 8, 6));
    final ground = _shell(_add(p, 'stairs_l', 5.5, 3));
    return _build([
      (
        'Sous-sol',
        _shell(
          _add(_rect(Plan.empty, 'Cave', 0, 0, 8, 6), 'stairs', 2, 3),
          role: LevelRole.basement,
        ),
      ),
      ('Rez', ground),
      (
        'Étage',
        _shell(levelFrom(ground, LevelCopy.rooms), roof: RoofType.shed),
      ),
    ]);
  },
  'plafonds': () => _build([
    (
      'Rez',
      _shell(
        _windows(
          _beside(
            _rect(Plan.empty, 'Haut plafond', 0, 0, 5, 6, h: 3.6),
            'Bas plafond',
            4,
            h: 2.44,
          ),
        ),
      ),
    ),
    (
      'Étage',
      _shell(
        _windows(_rect(Plan.empty, 'Étage', 0, 0, 9.114, 6)),
        roof: RoofType.flat,
      ),
    ),
  ]),
  'biais': () => _build([
    (
      'Rez',
      _shell(
        _windows(_poly('Biais', [(0, 0), (8, 0), (10, 4), (5, 8), (0, 6)])),
        roof: RoofType.hip,
      ),
    ),
    (
      'Étage',
      _shell(
        _windows(_poly('Haut', [(0, 0), (8, 0), (10, 4), (5, 8), (0, 6)])),
        roof: RoofType.hip,
      ),
    ),
  ]),
  'deux_corps': () => _build([
    (
      'Rez',
      _shell(
        _windows(
          _rect(_rect(Plan.empty, 'Maison', 0, 0, 6, 7), 'Garage', 8, 0, 5, 6),
        ),
      ),
    ),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Haut', 0, 0, 6, 7)))),
  ]),
  'haut_avance': () => _build([
    ('Rez', _shell(_windows(_rect(Plan.empty, 'Bas', 0, 0, 9, 7)))),
    ('Étage 1', _shell(_windows(_rect(Plan.empty, 'Milieu', 0, 0, 5, 7)))),
    ('Étage 2', _shell(_windows(_rect(Plan.empty, 'Haut', 0, 0, 8, 7)))),
  ]),
  'biais_couvert': () => _build([
    (
      'Rez',
      _shell(
        _windows(_poly('Bas', [(0, 0), (9, 0), (11, 4), (6, 8), (0, 6)])),
        roof: RoofType.hip,
      ),
    ),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Haut', 0, 0, 5, 5)))),
  ]),
  'biais_refuse': () => _build([
    (
      'Rez',
      _shell(_windows(_poly('Bas', [(0, 0), (9, 0), (11, 4), (6, 8), (0, 6)]))),
    ),
    (
      'Étage',
      _shell(
        _windows(_rect(Plan.empty, 'Haut', 0, 0, 5, 5)),
        roof: RoofType.shed,
      ),
    ),
  ]),
  'croix': () => _build([
    (
      'Rez',
      _shell(
        _windows(
          _poly('Croix', [
            (3, 0), (7, 0), (7, 3), (11, 3), (11, 7), (7, 7), //
            (7, 10), (3, 10), (3, 7), (0, 7), (0, 3), (3, 3),
          ]),
        ),
      ),
    ),
    ('Étage', _shell(_windows(_rect(Plan.empty, 'Haut', 3, 3, 4, 4)))),
  ]),
};
