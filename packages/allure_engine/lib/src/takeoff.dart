import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'calculator.dart';
import 'catalog.dart';
import 'estimate.dart';
import 'framing.dart';
import 'framing_estimate.dart';
import 'items.dart';
import 'networks.dart';
import 'plan.dart';
import 'quantity.dart';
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
const _structural = {'wall_framing', 'casing', 'furnishings'};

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
  furnishings,
  ...networkCalculators.values,
];

/// Comme [calculatorById], y compris ceux réservés aux plans.
Calculator anyCalculator(String id) => id == furnishings.id
    ? furnishings
    : networkCalculators.values.where((c) => c.id == id).firstOrNull ??
          calculatorById(id);

Computed _inventory(Plan plan, List<Room> rooms) {
  final counts = <String, int>{};
  for (final i in plan.itemsOf(rooms)) {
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

bool supportsPlan(Calculator c) =>
    c.planBound || _structural.contains(c.id) || _trade(c) != null;

/// Paramètres restant à saisir lorsque le plan fournit les autres.
List<ParamSpec> planParams(Calculator c) => switch (c.id) {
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
/// l'ossature et les portes sont comptées une seule fois par mur.
EstimateResult runOnPlan(
  Calculator c,
  Plan plan,
  Iterable<String> roomIds,
  Map<String, Object?> values,
) {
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
  if (c.planBound) {
    final total = rooms
        .map((r) => RoomTakeoff.of(plan, r))
        .reduce((a, b) => a + b);
    final r = c.run({
      ...values,
      for (final p in c.params)
        if (p.plan != null) p.key: total[p.plan!],
    });
    return EstimateResult(
      calculatorId: r.calculatorId,
      version: r.version,
      inputs: r.inputs,
      lines: r.lines,
      warnings: [...drafts, ...r.warnings],
      status: r.status,
    );
  }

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
  } else if (_trade(c) case final t?) {
    out = networkTakeoff(t, plan, rooms, p);
  } else {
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
