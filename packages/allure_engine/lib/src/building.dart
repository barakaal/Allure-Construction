import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'foundation.dart';
import 'geometry.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'placement.dart';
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
    // Une fondation oubliée sur un étage ne compte pas : il repose sur un
    // autre niveau.
    for (var i = 1; i < levels.length; i++) {
      final l = levels[i];
      if (l.plan.shell.foundation == null) continue;
      levels[i] = Level(l.id, l.name, carried(l.plan), l.base);
    }
    return Building._(levels, apart);
  }

  /// [plan] tel qu'il est porté par un autre niveau, sans fondation.
  static Plan carried(Plan plan) => plan.shell.foundation == null
      ? plan
      : plan.updateShell(plan.shell.copyWith(foundation: () => null));

  /// Fondation du niveau le plus bas, dans le repère de ce niveau.
  late final FoundationModel? foundation = levels.isEmpty
      ? null
      : foundationModel(levels.first.plan, toZero: -levels.first.base);

  /// Hauteur du terrain fini; au plancher du rez-de-chaussée sans fondation.
  double get grade => foundation == null
      ? 0
      : -levels.first.plan.shell.foundation!.exposed.toDouble();

  final List<Level> levels;

  /// Même maison, où [plan] remplace celui du niveau [id].
  Building replace(String id, Plan plan) => Building([
    for (final l in levels.reversed)
      if (l.basement) (l.id, l.name, l.id == id ? plan : l.plan),
    for (final l in levels)
      if (!l.basement) (l.id, l.name, l.id == id ? plan : l.plan),
  ]);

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
    // Un étage plus haut encore peut avancer au-dessus de ce toit.
    higher: [
      for (var j = i + 2; j < levels.length; j++)
        (
          levels[j].plan,
          (levels[j].base -
                  levels[j - 1].plan.shell.floorAbove -
                  levels[i].base -
                  levels[i].plan.ceiling)
              .toDouble(),
        ),
    ],
  );

  /// Escaliers qui n'atteignent pas exactement l'étage suivant.
  List<Bi> get warnings => [
    ...?foundation?.notes,
    if (foundation?.type == FoundationType.full &&
        levels.length > 1 &&
        !levels[1].basement &&
        OutlineMeasure(outlines(levels[1].plan)).area() >
            foundation!.measure.area() * rat('102/100'))
      const Bi(
        'Le rez-de-chaussée dépasse du sous-sol : la fondation de cette partie n’est ni dessinée ni comptée.',
        'The ground floor extends past the basement: the foundation of that part is neither drawn nor counted.',
      ),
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
      final i = r.nodeIds.indexOf(w.a);
      final left = r.nodeIds[(i + 1) % r.nodeIds.length] == w.b;
      final away = V3(u.y.toDouble(), -u.x.toDouble(), 0) * (left ? 1 : -1);
      out.addAll([
        for (final f in LineFrame(plan.start(w), u).box(
          -h,
          plan.wallLength(w).toDouble() + h,
          -h,
          h,
          w.height.toDouble(),
          top.toDouble(),
          kind: FaceKind.wall,
          edgeKind: FaceKind.wallEdge,
          right: color,
          left: color,
          end: color,
          edge: color,
          ref: w.id,
          // Il part avec son mur quand celui-ci est escamoté.
          host: w.id,
          rightFinish: finish,
          leftFinish: finish,
        ))
          // Seul le parement se voit : bouts et revers butent sur les murs
          // voisins, qui l'emportent.
          f.normal.dot(away) <= 0
              ? Face3(
                  FaceKind.wallEdge,
                  f.points,
                  ref: f.ref,
                  color: f.color,
                  host: f.host,
                  finish: f.finish,
                )
              : f,
      ]);
    }
  }
  return out;
}

/// Épaisseur de plancher sous [plan], vue de l'extérieur. Le dessous s'ouvre
/// aux trémies [wells] et s'arrête à ce que couvre déjà [under].
List<Face3> floorBand(
  Plan plan,
  Rational thickness, {
  List<List<(double, double)>> wells = const [],
  Plan? under,
}) {
  if (thickness.signum <= 0) return const [];
  final out = <Face3>[], z = -thickness.toDouble();
  final color = claddingColor(plan.shell);
  final finish = claddings[plan.shell.cladding];
  final loops = outlines(plan);
  final open = [
    for (final w in wells) column(w),
    if (under != null) ...columns(under),
  ];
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
      for (final part in outsideAll([
        for (final p in t.reversed) V3(p.x.toDouble(), p.y.toDouble(), z),
      ], open)) {
        out.add(Face3(FaceKind.wallEdge, part, color: 0xFFE6E2D9));
      }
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

/// Dalle neutre là où le toit choisi ne peut pas être construit, dans le
/// repère du dessus des murs : la maison ne reste pas ouverte à la pluie.
List<Face3> lidFaces(Plan plan, Plan? above) {
  final out = <Face3>[], over = above == null ? <Solid>[] : columns(above);
  const color = 0xFFB4B8BB;
  void add(List<V3> p) => out.addAll([
    for (final q in outsideAll(p, over)) Face3(FaceKind.wall, q, color: color),
  ]);
  for (final l in outlines(plan)) {
    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = l[(i + 1) % l.length];
      final (ax, ay) = (a.x.toDouble(), a.y.toDouble());
      final (bx, by) = (b.x.toDouble(), b.y.toDouble());
      add([
        V3(ax, ay, 0),
        V3(bx, by, 0),
        V3(bx, by, roofEdge),
        V3(ax, ay, roofEdge),
      ]);
    }
    if (signedArea(l).signum < 0) continue;
    for (final t in triangulate(l)) {
      add([for (final p in t) V3(p.x.toDouble(), p.y.toDouble(), roofEdge)]);
    }
  }
  return out;
}

/// Relevé de l'enveloppe d'un niveau, aux faces extérieures finies.
@immutable
class ShellTakeoff {
  const ShellTakeoff({
    required this.facade,
    required this.openings,
    required this.gables,
    required this.height,
    required this.outerCorners,
    required this.innerCorners,
    required this.starter,
    required this.around,
    required this.axis,
    required this.slab,
    this.roof,
  });

  /// Façades brutes : contour extérieur × hauteur jusqu'au plancher suivant.
  final Quantity facade;
  final Quantity openings;
  final Quantity gables;

  /// Hauteur de façade du niveau.
  final Quantity height;

  /// Coins saillants et rentrants du contour.
  final int outerCorners, innerCorners;

  /// Contour moins les portes; tour des ouvertures, sans le seuil des portes.
  final Quantity starter, around;

  /// Murs extérieurs mesurés à l'axe, et surface qu'ils entourent.
  final Quantity axis, slab;
  final RoofModel? roof;
  Quantity get siding => facade + gables;
}

ShellTakeoff shellTakeoff(Building b, int i) {
  final l = b.levels[i], roof = b.roof(i);
  final last = i + 1 >= b.levels.length;
  // Le bandeau de plancher revient au niveau du dessous.
  final height = last ? l.plan.ceiling : l.plan.storeyHeight;
  final z = Rational.zero, two = rat(2);
  var length = z, open = z, sills = z, around = z, axis = z, slab = z;
  var outer = 0, inner = 0;
  for (final o in outlines(l.plan)) {
    length += perimeterOf(o);
    slab += signedArea(o);
    for (var j = 0; j < o.length; j++) {
      final p = o[j], u = p - o[(j + o.length - 1) % o.length];
      final v = o[(j + 1) % o.length] - p;
      final turn = (u.x * v.y - u.y * v.x).signum;
      if (turn > 0) outer++;
      if (turn < 0) inner++;
    }
  }
  for (final w in l.plan.walls.values) {
    if (l.plan.roomsOf(w.id).length != 1) continue;
    final n = l.plan.wallLength(w);
    axis += n;
    slab -= n * w.thickness;
    for (final o in l.plan.openingsOf(w.id)) {
      open += o.width * o.height;
      final onFloor = o.sill == z;
      if (onFloor) sills += o.width;
      around += o.height * two + o.width * (onFloor ? Rational.one : two);
    }
  }
  Quantity area(Rational r) => Quantity(r, Dimension.area);
  Quantity line(Rational r) => Quantity(r, Dimension.linear);
  return ShellTakeoff(
    facade: area(length * height),
    openings: area(open),
    gables: area(roof?.gables ?? z),
    height: line(height),
    outerCorners: outer,
    innerCorners: inner,
    starter: line(maxR(z, length - sills)),
    around: line(around),
    axis: line(axis),
    slab: area(maxR(z, slab)),
    roof: roof,
  );
}

/// Met les pièces de [other] sur le même étage que [plan], à sa droite. Une
/// pièce seule s'y accole et partage le mur quand c'est possible; les autres
/// restent à un mètre, à glisser au doigt.
Plan joinPlans(Plan plan, Plan other) {
  if (other.rooms.isEmpty) return plan;
  if (plan.rooms.isEmpty) return plan.absorb(other, Pt.of(0, 0));
  Rational edge(Plan p, Rational Function(Pt) k, bool high) =>
      p.nodes.values.map(k).reduce(high ? maxR : minR);
  final gap = Rational.one;
  final out = plan.absorb(
    other,
    Pt(
      edge(plan, (p) => p.x, true) - edge(other, (p) => p.x, false) + gap,
      edge(plan, (p) => p.y, false) - edge(other, (p) => p.y, false),
    ),
  );
  if (other.rooms.length > 1) return out;
  try {
    return slideRoom(
      out,
      out.rooms.keys.last,
      Pt(-gap, Rational.zero),
      step: rat('1/1000'),
      reach: rat('1/100'),
    );
  } on EngineException {
    return out;
  }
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

/// Tranche horizontale de la maison, dans le repère de son niveau. Les
/// tranches ne se chevauchent pas en hauteur : on peut les peindre une à une.
class HouseSlice {
  HouseSlice(this.level, this.wells) : base = level.base.toDouble();
  final Level level;
  final double base;

  /// Trémies de son plancher.
  final List<List<(double, double)>> wells;

  /// Bandeaux, toits et joues de trémies qui tombent dans cette tranche.
  final List<Face3> shell = [];

  /// Haut des objets du niveau du dessous qui dépasse de ce plancher : la
  /// main courante d'un escalier. Leur référence est [fromBelow].
  final List<Face3> raised = [];
  static const fromBelow = '*dessous';

  /// Hauteur du plancher suivant, où s'arrêtent les objets de ce niveau.
  double? top;

  /// Joues de trémies à peindre avec son plancher; nul quand la tranche du
  /// dessous les porte déjà.
  double depth = .3;
}

/// Découpe la maison jusqu'au niveau [top] compris. Sans [basements], on part
/// du premier étage hors sol. [inside] : pour une visite, rien ne bouche les
/// trémies. [spread] : étages écartés, chacun avec son propre plancher.
List<HouseSlice> houseSlices(
  Building b, {
  int? top,
  bool roofs = true,
  bool basements = true,
  bool inside = false,
  bool spread = false,
}) {
  final last = top ?? b.levels.length - 1;
  final out = <HouseSlice>[
    for (var i = 0; i <= last; i++)
      if (basements || !b.levels[i].basement)
        HouseSlice(b.levels[i], b.wells(i)),
  ];
  // Pose des faces données dans le repère d'un niveau, coupées à chaque
  // plancher pour que chaque morceau aille dans sa tranche.
  void put(List<Face3> faces, double base) {
    if (spread) {
      out.firstWhere((s) => s.base == base).shell.addAll(faces);
      return;
    }
    for (var k = 0; k < out.length; k++) {
      final s = out[k];
      final from = k == 0 ? double.negativeInfinity : s.base;
      final to = k + 1 == out.length ? double.infinity : out[k + 1].base;
      for (final f in faces) {
        final p = betweenHeights(
          [for (final v in f.points) V3(v.x, v.y, v.z + base)],
          from,
          to,
        );
        if (p.length < 3) continue;
        s.shell.add(
          f.withPoints([for (final v in p) V3(v.x, v.y, v.z - s.base)]),
        );
      }
    }
  }

  for (var k = 0; k < out.length; k++) {
    final s = out[k], i = b.levels.indexOf(s.level);
    if (k + 1 < out.length || roofs) put(bandFaces(s.level.plan), s.base);
    if (k > 0) {
      final under = out[k - 1].level.plan;
      final thick = under.shell.floorAbove.toDouble();
      s.depth = spread ? thick : 0;
      put(
        floorBand(
          s.level.plan,
          under.shell.floorAbove,
          wells: s.wells,
          // En visite, le plafond de la pièce tient lieu de dessous.
          under: inside ? under : null,
        ),
        s.base,
      );
      if (!spread) {
        put(wellFaces(s.wells, thick), s.base);
        final z = out[k - 1].top = s.base - out[k - 1].base;
        for (final i in under.items.values) {
          for (final f in itemMesh(i)) {
            if (!f.points.any((v) => v.z > z + 1e-6)) continue;
            final p = betweenHeights(f.points, z, double.infinity);
            if (p.length < 3) continue;
            s.raised.add(
              Face3(
                f.kind,
                [for (final v in p) V3(v.x, v.y, v.z - z)],
                ref: isStairs(i.type) ? HouseSlice.fromBelow : null,
                color: f.color,
                finish: f.finish,
              ),
            );
          }
        }
      }
    }
    if (roofs) {
      final r = b.roof(i);
      put(
        r != null && r.isEmpty
            ? lidFaces(s.level.plan, b.above(s.level.id)?.plan)
            : r?.faces ?? const [],
        s.base + s.level.plan.ceiling.toDouble(),
      );
    }
  }
  return out;
}

/// Partie d'un polygone convexe entre deux hauteurs.
List<V3> betweenHeights(List<V3> p, double from, double to) {
  const e = 1e-7;
  List<V3> clip(List<V3> p, double Function(V3) d) {
    if (p.every((v) => d(v) >= -e)) return p;
    final out = <V3>[];
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length], da = d(a), db = d(b);
      if (da >= 0) out.add(a);
      if ((da > e && db < -e) || (da < -e && db > e)) {
        out.add(a + (b - a) * (da / (da - db)));
      }
    }
    return out;
  }

  var q = p;
  if (from.isFinite) q = clip(q, (v) => v.z - from);
  if (q.length >= 3 && to.isFinite) q = clip(q, (v) => to - v.z);
  // Une face couchée exactement sur un plancher va au-dessus seulement.
  if (to.isFinite && q.every((v) => (v.z - to).abs() < e)) return const [];
  return q;
}

/// Tous les niveaux côte à côte sur un même plan, à la même échelle.
class FlatHouse {
  FlatHouse(this.house, this.columns) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (final l in house.levels) {
      for (final n in l.plan.nodes.values) {
        final x = n.x.toDouble(), y = n.y.toDouble();
        x0 = math.min(x0, x);
        x1 = math.max(x1, x);
        y0 = math.min(y0, y);
        y1 = math.max(y1, y);
      }
    }
    // Case commune : un escalier garde sa place d'un niveau à l'autre.
    final wide = x1 - x0 + gap, deep = y1 - y0 + gap;
    for (var i = 0; i < house.levels.length; i++) {
      shifts.add((i % columns * wide, i ~/ columns * deep));
    }
    low = (x0, y0);
    plan = Plan.sheet([
      for (final (i, l) in house.levels.indexed)
        (l.plan, Pt(fromDouble(shifts[i].$1), fromDouble(shifts[i].$2))),
    ]);
    wells = [
      for (var i = 0; i < house.levels.length; i++)
        for (final w in house.wells(i))
          [for (final (x, y) in w) (x + shifts[i].$1, y + shifts[i].$2)],
    ];
    rooms = [
      for (final r in plan.rooms.values)
        (
          r,
          [
            for (final p in plan.interior(r).points)
              (p.x.toDouble(), p.y.toDouble()),
          ],
        ),
    ];
  }

  /// Distance entre deux niveaux voisins, en mètres.
  static const gap = 1.6;

  /// Colonnes qui laissent la plus grande échelle dans [width] × [height].
  static int columnsFor(Building b, double width, double height) {
    var w = 1.0, h = 1.0;
    for (final l in b.levels) {
      final xs = l.plan.nodes.values.map((n) => n.x.toDouble());
      final ys = l.plan.nodes.values.map((n) => n.y.toDouble());
      w = math.max(w, xs.reduce(math.max) - xs.reduce(math.min) + gap);
      h = math.max(h, ys.reduce(math.max) - ys.reduce(math.min) + gap);
    }
    var best = 0.0, out = 1;
    for (var c = 1; c <= b.levels.length; c++) {
      final rows = (b.levels.length / c).ceil();
      final s = math.min(width / (c * w), height / (rows * h));
      if (s > best + 1e-9) (best, out) = (s, c);
    }
    return out;
  }

  final Building house;
  final int columns;

  /// Décalage de chaque niveau, en mètres.
  final List<(double, double)> shifts = [];

  /// Coin avant gauche commun, avant décalage.
  late final (double, double) low;
  late final Plan plan;
  late final List<List<(double, double)>> wells;

  /// Pièces du plan réuni et leur contour intérieur.
  late final List<(Room, List<(double, double)>)> rooms;

  /// Niveau et pièce d'origine d'une pièce du plan réuni.
  (int, Room) origin(String id) {
    final cut = id.indexOf(':'), i = int.parse(id.substring(0, cut));
    return (i, house.levels[i].plan.rooms[id.substring(cut + 1)]!);
  }
}
