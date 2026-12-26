import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'stairs.dart';
import 'text.dart';

/// Niveau posé à sa hauteur dans la maison.
@immutable
class Level {
  const Level(this.id, this.name, this.plan, this.base);
  final String id, name;
  final Plan plan;

  /// Plancher fini, mesuré depuis celui du rez-de-chaussée.
  final Rational base;
  bool get basement => plan.shell.role == LevelRole.basement;
}

/// Maison assemblée : niveaux du plus bas au plus haut.
class Building {
  Building._(this.levels, this.apart);

  /// Empile les plans dans leur ordre. Les sous-sols passent dessous; les
  /// plans vides ou déclarés à part sont laissés de côté.
  factory Building(Iterable<(String id, String name, Plan plan)> plans) {
    final up = <(String, String, Plan)>[], down = <(String, String, Plan)>[];
    final apart = <String>[];
    for (final p in plans) {
      if (p.$3.shell.role == LevelRole.separate) {
        apart.add(p.$1);
      } else if (p.$3.rooms.isNotEmpty) {
        (p.$3.shell.role == LevelRole.basement ? down : up).add(p);
      }
    }
    final levels = <Level>[];
    var z = Rational.zero;
    for (final (id, name, plan) in down) {
      z -= plan.storeyHeight;
      levels.insert(0, Level(id, name, plan, z));
    }
    z = Rational.zero;
    for (final (id, name, plan) in up) {
      levels.add(Level(id, name, plan, z));
      z += plan.storeyHeight;
    }
    return Building._(levels, apart);
  }

  final List<Level> levels;

  /// Plans hors de la maison.
  final List<String> apart;

  int indexOf(String id) => levels.indexWhere((l) => l.id == id);
  Level? below(String id) {
    final i = indexOf(id);
    return i > 0 ? levels[i - 1] : null;
  }

  Level? above(String id) {
    final i = indexOf(id);
    return i < 0 || i + 1 >= levels.length ? null : levels[i + 1];
  }

  /// Trémies percées dans le plancher du niveau [i].
  List<List<(double, double)>> wells(int i) =>
      i <= 0 ? const [] : stairWells(levels[i - 1].plan);

  /// Toit du niveau [i], hors de ce que couvre le niveau suivant.
  RoofModel? roof(int i) => roofModel(
    levels[i].plan,
    above: i + 1 < levels.length ? levels[i + 1].plan : null,
  );

  /// Escaliers qui n'atteignent pas exactement l'étage suivant.
  List<Bi> get warnings => [
    for (final l in levels)
      if (l != levels.last)
        for (final i in l.plan.items.values)
          if (isStairs(i.type) && i.height != l.plan.storeyHeight)
            Bi(
              '« ${l.name} » : un escalier n’arrive pas au plancher du dessus.',
              '“${l.name}”: a staircase does not reach the floor above.',
            ),
  ];
}

/// Bandeau d'enveloppe entre le haut des murs d'un niveau et le plancher
/// suivant, dans le repère de ce niveau.
List<Face3> bandFaces(Plan plan) {
  final out = <Face3>[], top = plan.ceiling;
  final color = claddingColor(plan.shell);
  final finish = claddings[plan.shell.cladding];
  for (final r in plan.rooms.values) {
    if (r.ceilingHeight == top) continue;
    // Pièce au plafond plus bas : le mur extérieur monte jusqu'en haut.
    for (final w in plan.wallsOf(r)) {
      if (plan.roomsOf(w.id).length > 1 || w.height >= top) continue;
      final u = (plan.end(w) - plan.start(w)).unit;
      final h = w.thickness.toDouble() / 2;
      out.addAll(
        LineFrame(plan.start(w), u).box(
          -h,
          plan.wallLength(w).toDouble() + h,
          -h,
          h,
          w.height.toDouble(),
          top.toDouble(),
          kind: FaceKind.wall,
          right: color,
          left: color,
          end: color,
          edge: color,
          ref: w.id,
          rightFinish: finish,
          leftFinish: finish,
        ),
      );
    }
  }
  return out;
}

/// Épaisseur de plancher sous [plan], vue de l'extérieur.
List<Face3> floorBand(Plan plan, Rational thickness) {
  if (thickness.signum <= 0) return const [];
  final out = <Face3>[], z = -thickness.toDouble();
  final color = claddingColor(plan.shell);
  final finish = claddings[plan.shell.cladding];
  final loops = outlines(plan);
  for (final l in loops) {
    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = l[(i + 1) % l.length];
      final (ax, ay) = (a.x.toDouble(), a.y.toDouble());
      final (bx, by) = (b.x.toDouble(), b.y.toDouble());
      out.add(
        Face3(
          FaceKind.wall,
          [V3(ax, ay, z), V3(bx, by, z), V3(bx, by, 0), V3(ax, ay, 0)],
          color: color,
          finish: finish,
        ),
      );
    }
    if (signedArea(l).signum < 0) continue;
    for (final t in triangulate(l)) {
      out.add(
        Face3(FaceKind.wall, [
          for (final p in t.reversed) V3(p.x.toDouble(), p.y.toDouble(), z),
        ], color: 0xFFE6E2D9),
      );
    }
  }
  return out;
}

/// Joues d'une trémie, du plancher au plafond du dessous.
List<Face3> wellFaces(List<List<(double, double)>> wells, double depth) => [
  for (final w in wells)
    for (var i = 0; i < w.length; i++)
      () {
        final (ax, ay) = w[i];
        final (bx, by) = w[(i + 1) % w.length];
        return Face3(FaceKind.wall, [
          V3(bx, by, -depth),
          V3(ax, ay, -depth),
          V3(ax, ay, 0),
          V3(bx, by, 0),
        ], color: 0xFFEDEBE6);
      }(),
];

/// Relevé de l'enveloppe d'un niveau, aux faces extérieures finies.
@immutable
class ShellTakeoff {
  const ShellTakeoff({
    required this.facade,
    required this.openings,
    required this.gables,
    this.roof,
  });

  /// Façades brutes : contour extérieur × hauteur jusqu'au plancher suivant.
  final Quantity facade;
  final Quantity openings;
  final Quantity gables;
  final RoofModel? roof;
  Quantity get siding => facade + gables;
}

ShellTakeoff shellTakeoff(Building b, int i) {
  final l = b.levels[i], roof = b.roof(i);
  final last = i + 1 >= b.levels.length;
  // Le bandeau de plancher revient au niveau du dessous.
  final height = last ? l.plan.ceiling : l.plan.storeyHeight;
  var length = Rational.zero, open = Rational.zero;
  for (final o in outlines(l.plan)) {
    length += perimeterOf(o);
  }
  for (final o in l.plan.openings.values) {
    if (l.plan.roomsOf(o.wallId).length == 1) open += o.width * o.height;
  }
  Quantity area(Rational r) => Quantity(r, Dimension.area);
  return ShellTakeoff(
    facade: area(length * height),
    openings: area(open),
    gables: area(roof?.gables ?? Rational.zero),
    roof: roof,
  );
}

enum LevelCopy { rooms, outline, empty }

/// Prépare un niveau à partir d'un autre, aligné sur lui. Les meubles, les
/// escaliers et les portes extérieures ne sont pas repris.
Plan levelFrom(
  Plan source,
  LevelCopy copy, {
  LevelRole role = LevelRole.storey,
  String outlineName = 'Niveau',
}) {
  final s = source.shell;
  final shell = Shell(
    role: role,
    floorAbove: s.floorAbove,
    cladding: role == LevelRole.basement ? 'concrete' : s.cladding,
    claddingColor: role == LevelRole.basement ? null : s.claddingColor,
    roof: role == LevelRole.basement ? null : s.roof,
  );
  if (copy == LevelCopy.rooms && source.rooms.isNotEmpty) {
    var p = source;
    for (final i in source.items.keys) {
      p = p.removeItem(i);
    }
    for (final o in source.openings.values) {
      final outside = source.roomsOf(o.wallId).length < 2;
      if (outside &&
          (o.kind != OpeningKind.window || role != LevelRole.storey)) {
        p = p.removeOpening(o.id);
      }
    }
    return p.updateShell(shell);
  }
  var p = Plan.empty;
  if (copy == LevelCopy.outline) {
    for (final l in outlines(source)) {
      if (signedArea(l).signum < 0) continue;
      final outer = source.walls.values.where(
        (w) => source.roomsOf(w.id).length == 1,
      );
      final t = outer.map((w) => w.thickness).reduce(maxR);
      p = p.addPolygon(
        name: outlineName,
        axis: offsetOutward(l, -t / rat(2)),
        height: Quantity(source.ceiling, Dimension.linear),
        thickness: Quantity(t, Dimension.linear),
      );
    }
  }
  return p.updateShell(shell);
}
