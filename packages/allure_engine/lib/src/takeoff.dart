import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'building.dart';
import 'calculator.dart';
import 'catalog.dart';
import 'estimate.dart';
import 'framing.dart';
import 'framing_estimate.dart';
import 'items.dart';
import 'networks.dart';
import 'plan.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'stair_framing.dart';
import 'structure_takeoff.dart';
import 'text.dart';

/// Surfaces et longueurs d'une pièce, mesurées à l'intérieur des murs.
@immutable
class RoomTakeoff {
  const RoomTakeoff({
    required this.floorArea,
    required this.perimeter,
    required this.wallGrossArea,
    required this.wallOpeningArea,
    required this.floorOpeningWidth,
  });

  factory RoomTakeoff.of(Plan plan, Room room) {
    final inside = plan.interior(room);
    var openings = Rational.zero, widths = Rational.zero;
    for (final f in inside.faces) {
      for (final o in plan.openingsOf(f.wallId)) {
        openings += o.area;
        if (o.sill == Rational.zero) widths += o.width;
      }
    }
    final p = inside.perimeter;
    return RoomTakeoff(
      floorArea: Quantity(inside.area, Dimension.area),
      perimeter: Quantity(p, Dimension.linear),
      wallGrossArea: Quantity(p * room.ceilingHeight, Dimension.area),
      wallOpeningArea: Quantity(openings, Dimension.area),
      floorOpeningWidth: Quantity(widths, Dimension.linear),
    );
  }

  final Quantity floorArea,
      perimeter,
      wallGrossArea,
      wallOpeningArea,
      floorOpeningWidth;

  Quantity get wallNetArea => wallGrossArea - wallOpeningArea;
  Quantity get baseboard => perimeter - floorOpeningWidth;

  RoomTakeoff operator +(RoomTakeoff o) => RoomTakeoff(
    floorArea: floorArea + o.floorArea,
    perimeter: perimeter + o.perimeter,
    wallGrossArea: wallGrossArea + o.wallGrossArea,
    wallOpeningArea: wallOpeningArea + o.wallOpeningArea,
    floorOpeningWidth: floorOpeningWidth + o.floorOpeningWidth,
  );

  Quantity operator [](PlanMeasure m) => switch (m) {
    PlanMeasure.floorArea => floorArea,
    PlanMeasure.perimeter => perimeter,
    PlanMeasure.wallGrossArea => wallGrossArea,
    PlanMeasure.wallOpeningArea => wallOpeningArea,
    PlanMeasure.floorOpeningWidth => floorOpeningWidth,
  };
}

/// Calculateurs qui lisent directement les murs et ouvertures du plan.
const _structural = {'wall_framing', 'casing', 'furnishings', 'openings'};

/// Calculateurs d'enveloppe : leurs mesures viennent de la maison assemblée.
const envelopeCalculators = {
  'siding',
  'siding_trim',
  'roofing',
  'roof_edges',
  'eaves',
  'foundation',
};

/// Ce que l'enveloppe fournit à chaque calculateur : non demandé à
/// l'utilisateur.
const _fromHouse = {
  'siding': {'area', 'openings'},
  'siding_trim': {'outer', 'inner', 'height', 'starter', 'around'},
  'roofing': {'area', 'rise'},
  'roof_edges': {'ridge', 'valley', 'eaves', 'rakes'},
  'eaves': {'length', 'soffitDepth'},
  'foundation': {'length', 'height', 'openings', 'area'},
};
const _onRoof = {'roofing', 'roof_edges', 'eaves'};

Trade? _trade(Calculator c) => networkCalculators.entries
    .where((e) => e.value.id == c.id)
    .firstOrNull
    ?.key;

/// Compte les objets posés sur le plan; n'a pas d'équivalent sans plan.
final furnishings = Calculator(
  id: 'furnishings',
  name: const Bi('Objets et appareils du plan', 'Objects and fixtures'),
  family: Family.furnishing,
  params: const [],
  compute: (_) => throw _nothing,
);

/// Portes et fenêtres à fournir, par modèle et dimensions.
final openingsList = Calculator(
  id: 'openings',
  name: const Bi('Portes et fenêtres du plan', 'Doors and windows'),
  family: Family.trim,
  params: const [],
  compute: (_) => throw _nothing,
);

const _nothing = EngineException(
  'nothing_to_compute',
  Bi(
    'Aucun objet dans les pièces choisies.',
    'No object in the selected rooms.',
  ),
);

/// Calculateurs utilisables à partir d'un plan.
List<Calculator> get planCalculators => [
  for (final c in catalog)
    if (supportsPlan(c)) c,
  openingsList,
  furnishings,
  ...structureCalculators.values,
  ...networkCalculators.values,
];

/// Comme [calculatorById], y compris ceux réservés aux plans.
Calculator anyCalculator(String id) => id == furnishings.id
    ? furnishings
    : id == openingsList.id
    ? openingsList
    : structureCalculators[id] ??
          networkCalculators.values.where((c) => c.id == id).firstOrNull ??
          calculatorById(id);

Computed _inventory(Plan plan, List<Room> rooms) {
  final counts = <String, int>{};
  for (final i in plan.itemsOf(rooms)) {
    // Bâti sur place : compté pièce par pièce, pas comme un objet acheté.
    if (isFramedStairs(i)) continue;
    counts[i.type] = (counts[i.type] ?? 0) + 1;
  }
  if (counts.isEmpty) throw _nothing;
  return Computed([
    // Ordre du catalogue : indépendant de l'ordre de pose.
    for (final t in itemCatalog)
      if (counts[t.id] case final n?)
        EstimateLine.compute(
          materialId: 'item.${t.id}',
          label: t.name,
          net: Quantity.count(n),
          packageSize: Quantity.count(1),
          packageLabel: const Bi('unité', 'unit'),
          formula: const Bi(
            'nombre d’objets posés dans les pièces choisies',
            'number of objects placed in the selected rooms',
          ),
        ),
  ]);
}

Computed _openings(Plan plan, Iterable<Wall> walls) {
  final counts = <(OpeningStyle, Rational, Rational), int>{};
  for (final w in walls) {
    for (final o in plan.openingsOf(w.id)) {
      if (o.kind == OpeningKind.passage) continue;
      final k = (styleOf(o), o.width, o.height);
      counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) {
    throw const EngineException(
      'nothing_to_compute',
      Bi('Aucune porte ni fenêtre.', 'No door or window.'),
    );
  }
  // Dimension nominale en pouces; au dixième si elle n'est pas entière.
  String inches(Rational m, [String point = ',']) =>
      roundTo(m / rat('0.0254'), 1).toString().replaceFirst('.', point);
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final s = openingStyles.indexOf(a.$1) - openingStyles.indexOf(b.$1);
      if (s != 0) return s;
      final w = a.$2.compareTo(b.$2);
      return w != 0 ? w : a.$3.compareTo(b.$3);
    });
  return Computed([
    for (final k in keys)
      EstimateLine.compute(
        materialId:
            'opening.${k.$1.id}.${inches(k.$2, '.')}x${inches(k.$3, '.')}',
        label: Bi(
          '${k.$1.name.fr} ${inches(k.$2)} × ${inches(k.$3)} po',
          '${k.$1.name.en} ${inches(k.$2, '.')} × ${inches(k.$3, '.')} in',
        ),
        net: Quantity.count(counts[k]!),
        packageSize: Quantity.count(1),
        packageLabel: const Bi('unité', 'unit'),
        formula: const Bi(
          'nombre dessiné dans les murs des pièces choisies, chacun compté une fois',
          'number drawn in the walls of the selected rooms, each counted once',
        ),
      ),
  ]);
}

/// Mesures d'enveloppe du niveau, et matériau tel que choisi sur la maison.
EstimateResult _envelope(
  Calculator c,
  Map<String, Object?> values,
  Storeys? within,
) {
  if (within == null) {
    throw planError(
      'no_house',
      'Ce plan ne fait pas partie de la maison : enveloppe inconnue.',
      'This plan is not part of the house: unknown envelope.',
    );
  }
  final t = shellTakeoff(within.house, within.at), roof = t.roof;
  final shell = within.house.levels[within.at].plan.shell;
  if (_onRoof.contains(c.id) && (roof == null || roof.isEmpty)) {
    throw const EngineException(
      'nothing_to_compute',
      Bi('Aucun toit sur ce niveau.', 'No roof on this level.'),
    );
  }
  Quantity area(Rational r) => Quantity(r, Dimension.area);
  final r = c.run({
    ...values,
    ...switch (c.id) {
      'siding' => {'area': t.siding, 'openings': t.openings},
      'siding_trim' => {
        'outer': Quantity.count(t.outerCorners),
        'inner': Quantity.count(t.innerCorners),
        'height': t.height,
        'starter': t.starter,
        'around': t.around,
      },
      'foundation' => {
        'length': t.axis,
        'height': _len(within.house.levels[within.at].plan.ceiling),
        'openings': t.openings,
        'area': t.slab,
      },
      'roof_edges' => () {
        final e = roofEdges(roof!);
        // Longueurs dessinées, arrondies au millimètre.
        Quantity mm(double v) => _len(rat((v * 1000).round()) / rat(1000));
        return {
          'ridge': mm(e.ridge),
          'valley': mm(e.valley),
          'eaves': _len(roof.eaves),
          'rakes': _len(roof.rakes),
        };
      }(),
      'roofing' => {
        'area': area(roof!.projected),
        'rise': Quantity.count(roof.spec.slope * rat(12)),
      },
      _ => {
        'length': _len(roof!.eaves + roof.rakes),
        'soffitDepth': _len(roof.spec.overhang),
      },
    },
  });
  // « Revêtement extérieur » devient « Brique », « Tuile »… : sans cela, un
  // prix de déclin s'appliquerait à la brique.
  if (c.id != 'siding' && c.id != 'roofing') return r;
  final (from, to, finish) = c.id == 'siding'
      ? ('siding.main', shell.cladding, claddings[shell.cladding])
      : ('roof.shingle', roof!.spec.covering, roofings[roof.spec.covering]);
  return r.copyWith(
    lines: [
      for (final l in r.lines)
        l.materialId == from && finish != null
            ? l.renamed(
                '$from.$to',
                Bi(
                  '${l.label.fr} : ${finish.name.fr}',
                  '${l.label.en}: ${finish.name.en}',
                ),
              )
            : l,
    ],
  );
}

bool supportsPlan(Calculator c) =>
    c.planBound ||
    _structural.contains(c.id) ||
    structureCalculators.containsKey(c.id) ||
    _trade(c) != null;

List<ParamSpec> _without(Calculator c, Set<String> keys) => [
  for (final p in c.params)
    if (!keys.contains(p.key)) p,
];

/// Paramètres restant à saisir lorsque le plan fournit les autres.
List<ParamSpec> planParams(Calculator c) => switch (c.id) {
  _ when _fromHouse.containsKey(c.id) => _without(c, _fromHouse[c.id]!),
  'wall_framing' => framingCommonParams,
  'casing' => casingCommonParams,
  _ => [
    for (final p in c.params)
      if (p.plan == null) p,
  ],
};

/// Calcule [c] à partir du plan, pour les pièces choisies.
///
/// Les faces sont comptées par pièce (un mur mitoyen a deux faces à peindre);
/// l'ossature et les portes sont comptées une seule fois par mur. [within]
/// situe le plan dans la maison, pour les réseaux qui changent d'étage.
EstimateResult runOnPlan(
  Calculator c,
  Plan plan,
  Iterable<String> roomIds,
  Map<String, Object?> values, {
  Storeys? within,
}) {
  final rooms = [
    for (final id in {...roomIds})
      plan.rooms[id] ??
          (throw planError(
            'unknown_room',
            'Pièce introuvable : $id.',
            'Room not found: $id.',
          )),
  ];
  if (rooms.isEmpty) {
    throw planError(
      'no_room',
      'Aucune pièce sélectionnée.',
      'No room selected.',
    );
  }
  final drafts = [
    if (rooms.any((r) => r.status == RoomStatus.draft))
      const Bi(
        'BROUILLON : au moins une pièce provient d’un relevé non confirmé.',
        'DRAFT: at least one room comes from an unconfirmed survey.',
      ),
  ];
  if (envelopeCalculators.contains(c.id)) {
    final r = _envelope(c, values, within);
    return r.copyWith(warnings: [...drafts, ...r.warnings]);
  }
  if (c.planBound) {
    final total = rooms
        .map((r) => RoomTakeoff.of(plan, r))
        .reduce((a, b) => a + b);
    final r = c.run({
      ...values,
      for (final p in c.params)
        if (p.plan != null) p.key: total[p.plan!],
    });
    return r.copyWith(warnings: [...drafts, ...r.warnings]);
  }

  // Un étage est porté par celui du dessous.
  if (within != null && within.at > 0) plan = Building.carried(plan);
  final p = Params.validate(planParams(c), values);
  final walls = {
    for (final r in rooms)
      for (final w in plan.wallsOf(r)) w.id: w,
  };
  final Computed out;
  if (c.id == 'casing') {
    final seen = <String>{};
    out = casingLines([
      for (final r in rooms)
        for (final w in plan.wallsOf(r))
          for (final o in plan.openingsOf(w.id))
            // Fenêtre : une seule face intérieure. Porte : une par pièce
            // choisie, l'autre face appartenant à la pièce voisine.
            if (o.kind != OpeningKind.window || seen.add(o.id))
              (_len(o.width), _len(o.height), o.kind == OpeningKind.window),
    ], p);
  } else if (c.id == 'furnishings') {
    out = _inventory(plan, rooms);
  } else if (c.id == 'openings') {
    out = _openings(plan, walls.values);
  } else if (structureCalculators.containsKey(c.id)) {
    out = structureTakeoff(c.id, plan, rooms, p, within: within);
  } else if (_trade(c) case final t?) {
    out = networkTakeoff(t, plan, rooms, p, within: within);
  } else {
    // Murs de fondation : coulés, comptés avec le béton.
    if (plan.shell.concreteWalls) {
      walls.removeWhere((id, _) => plan.roomsOf(id).length < 2);
      if (walls.isEmpty) throw _nothing;
    }
    final framed = <WallFraming>[];
    var bearing = p.flag('loadBearing');
    Quantity? tallest;
    for (final w in walls.values) {
      bearing = bearing || w.loadBearing;
      final h = _len(w.height);
      if (tallest == null || h > tallest) tallest = h;
      framed.add(framePlanWall(plan, w, p));
    }
    final ends = {
      for (final w in walls.values) ...[w.a, w.b],
    };
    final corners = ends.where(plan.isJunction).length;
    final c0 = framingLines(
      framed,
      corners * p.count('studsPerCorner'),
      studLengthFor(p, tallest!),
      p,
    );
    out = Computed(
      c0.lines,
      warnings: [
        ...c0.warnings,
        const Bi(
          'Longueurs prises à l’axe des murs; ouvertures du plan utilisées comme ouvertures brutes.',
          'Lengths taken along wall axes; plan openings used as rough openings.',
        ),
        if (bearing && !p.flag('loadBearing'))
          const Bi(
            'Au moins un mur est marqué porteur : à valider selon un plan approuvé.',
            'At least one wall is marked load-bearing: validate against an approved plan.',
          ),
      ],
    );
  }
  return EstimateResult(
    calculatorId: c.id,
    version: c.version,
    inputs: {
      ...p.toJson(),
      'walls': [for (final w in walls.values) w.id],
    },
    lines: out.lines,
    warnings: [
      ...drafts,
      ...out.warnings,
      if (c.status == ResultStatus.nonCertified) Calculator.nonCertifiedWarning,
    ],
    status: c.status,
  );
}

/// Ossature d'un mur du plan selon des paramètres déjà validés; partagée par
/// le calcul des matériaux et la vue 3D.
WallFraming framePlanWall(Plan plan, Wall w, Params p) => frameWallWith(
  p,
  length: _len(plan.wallLength(w)),
  height: _len(w.height),
  openings: [
    for (final o in plan.openingsOf(w.id))
      FramingOpening(
        offset: _len(o.offset),
        width: _len(o.width),
        height: _len(o.height),
        sill: _len(o.sill),
      ),
  ],
);

Quantity _len(Rational r) => Quantity(r, Dimension.linear);
