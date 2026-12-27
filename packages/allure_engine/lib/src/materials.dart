import 'package:meta/meta.dart';

import 'calculator.dart';
import 'estimate.dart';
import 'foundation_takeoff.dart';
import 'items.dart';
import 'networks.dart';
import 'plan.dart';
import 'shell.dart';
import 'stair_framing.dart';
import 'structure_takeoff.dart';
import 'takeoff.dart';
import 'text.dart';

/// Une liste de matériaux tirée d'un plan, toujours recalculée à partir de lui.
@immutable
class MaterialSpec {
  const MaterialSpec(
    this.key,
    this.calculatorId, {
    this.rooms = const [],
    this.values = const {},
    required this.preset,
  });

  /// Identifiant stable, pour retenir ce que l'utilisateur ajoute ou retire.
  final String key;
  final String calculatorId;
  final List<String> rooms;
  final Map<String, Object?> values;

  /// Comprise d'office; sinon seulement proposée.
  final bool preset;

  EstimateResult run(Plan plan, {Storeys? within}) => runOnPlan(
    anyCalculator(calculatorId),
    plan,
    rooms,
    values,
    within: within,
  );
}

/// Ce qui est dessiné entre d'office dans la liste. Le reste (isolant, dalle,
/// membrane…) dépend du projet : c'est proposé, jamais supposé.
const _always = {
  'drywall',
  'paint',
  'baseboard',
  'casing',
  'wall_framing',
  'nails',
  'openings',
  'furnishings',
  'net_electrical',
  'net_plumbing',
  'net_hvac',
};

/// Listes possibles pour [plan], dans l'ordre d'affichage.
List<MaterialSpec> materialSpecs(Plan plan, {Storeys? within}) {
  if (plan.rooms.isEmpty) return const [];
  final all = plan.rooms.keys.toList();
  // Le plancher suit la finition choisie pour chaque pièce.
  final tiled = <String>[], soft = <String>[], boards = <String>[];
  for (final r in plan.rooms.values) {
    final id = r.floor ?? defaultFloor;
    if (id == 'concrete') continue;
    (id == 'carpet'
            ? soft
            : floorFinishes[id]?.pattern == FloorPattern.tiles
            ? tiled
            : boards)
        .add(r.id);
  }
  final shell = within?.house.levels[within.at].plan.shell;
  final ground = groundListsFor(plan, within);
  final detailed =
      within != null && (within.levels.length > 1 || shell!.roof != null);
  final framed = woodFloors(plan, plan.rooms.values).isNotEmpty;
  return [
    if (boards.isNotEmpty)
      MaterialSpec(
        'floor_covering',
        'floor_covering',
        rooms: boards,
        preset: true,
      ),
    if (soft.isNotEmpty)
      MaterialSpec(
        'floor_carpet',
        'floor_covering',
        rooms: soft,
        values: const {'product': 'carpet'},
        preset: true,
      ),
    if (tiled.isNotEmpty)
      MaterialSpec('tile', 'tile', rooms: tiled, preset: true),
    for (final c in planCalculators)
      if (c.id != 'floor_covering' &&
          c.id != 'tile' &&
          (!groundCalculators.containsKey(c.id) || ground.contains(c.id)) &&
          (c.id != 'floor_framing' || framed) &&
          (c.id != 'stair_framing' || plan.items.values.any(isFramedStairs)) &&
          (c.id != 'roof_framing' || shell?.roof != null))
        MaterialSpec(
          c.id,
          c.id,
          rooms: all,
          preset:
              _always.contains(c.id) ||
              ground.contains(c.id) ||
              c.id == 'floor_framing' ||
              c.id == 'stair_framing' ||
              c.id == 'roof_framing',
        ),
    if (within != null) ...[
      if (shell!.role != LevelRole.basement)
        MaterialSpec('siding', 'siding', rooms: all, preset: detailed),
      if (shell.role != LevelRole.basement &&
          const {
            Texture.laps,
            Texture.boards,
          }.contains(claddings[shell.cladding]?.texture))
        MaterialSpec('siding_trim', 'siding_trim', rooms: all, preset: false),
      if (shell.roof != null) ...[
        MaterialSpec('roofing', 'roofing', rooms: all, preset: true),
        MaterialSpec('roof_edges', 'roof_edges', rooms: all, preset: false),
        if (shell.roof!.overhang.signum > 0)
          MaterialSpec('eaves', 'eaves', rooms: all, preset: true),
      ],
      // Le niveau le plus bas porte la fondation.
      if ((within.at == 0 && shell.foundation == null) ||
          (within.at > 0 && shell.role == LevelRole.basement))
        MaterialSpec('foundation', 'foundation', rooms: all, preset: false),
    ],
  ];
}

/// Vrai si le calcul n'a tout simplement rien à compter sur ce plan : ce
/// n'est pas une valeur à compléter.
bool nothingToCount(EngineException e) => e.code == 'nothing_to_compute';

/// Paramètres d'un calcul lié au plan, déjà réglés par [spec].
List<ParamSpec> specParams(MaterialSpec spec) =>
    planParams(anyCalculator(spec.calculatorId));
