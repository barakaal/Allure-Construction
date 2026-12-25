import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'calculator.dart';
import 'framing.dart';
import 'framing_estimate.dart';
import 'items.dart';
import 'mesh.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

/// Couches de la vue structure.
enum StructureLayer {
  walls(Bi('Murs', 'Walls')),
  connections(Bi('Assemblages', 'Connections')),
  floor(Bi('Solives de plancher', 'Floor joists')),
  ceiling(Bi('Solives de plafond', 'Ceiling joists')),
  services(Bi('Électricité et plomberie', 'Electrical & plumbing'));

  const StructureLayer(this.label);
  final Bi label;
}

/// Rôle d'une pièce, en mots simples. Descriptions générales : ni section, ni
/// portée, ni patron de clouage ne sont prescrits.
const Map<MemberKind, (Bi, Bi)> memberInfo = {
  MemberKind.stud: (
    Bi('Montant', 'Stud'),
    Bi(
      'Pièce verticale courante du mur. Assemblée en bout à la lisse et à la sablière.',
      'Common vertical wall member, fastened at its ends to the bottom and top plates.',
    ),
  ),
  MemberKind.king: (
    Bi('Poteau (montant royal)', 'King stud'),
    Bi(
      'Montant pleine hauteur de chaque côté d’une ouverture. Le linteau s’y appuie en bout et le jambage y est cloué à plat.',
      'Full-height stud on each side of an opening. The header butts against it and the jack stud is nailed to its face.',
    ),
  ),
  MemberKind.jack: (
    Bi('Jambage', 'Jack stud'),
    Bi(
      'Porte le linteau et transmet sa charge à la lisse basse.',
      'Carries the header and brings its load down to the bottom plate.',
    ),
  ),
  MemberKind.cripple: (
    Bi('Montant nain', 'Cripple stud'),
    Bi(
      'Prolonge la trame des montants au-dessus du linteau ou sous l’appui de fenêtre.',
      'Continues the stud layout above the header or below the window sill.',
    ),
  ),
  MemberKind.extra: (
    Bi('Montant de coin ou de jonction', 'Corner or junction stud'),
    Bi(
      'Relie deux murs et offre un appui de clouage pour le gypse dans l’angle.',
      'Ties two walls together and gives the drywall a nailing surface in the corner.',
    ),
  ),
  MemberKind.bottomPlate: (
    Bi('Lisse basse', 'Bottom plate'),
    Bi(
      'Pièce horizontale fixée au plancher; interrompue aux portes.',
      'Horizontal member fastened to the floor; interrupted at doors.',
    ),
  ),
  MemberKind.topPlate: (
    Bi('Sablière', 'Top plate'),
    Bi(
      'Coiffe les montants. La seconde sablière chevauche les coins pour lier les murs.',
      'Caps the studs. The second top plate laps over corners to tie walls together.',
    ),
  ),
  MemberKind.header: (
    Bi('Linteau', 'Header'),
    Bi(
      'Franchit l’ouverture et reporte la charge sur les jambages. Hauteur illustrative : sa section doit provenir d’un plan validé.',
      'Spans the opening and transfers load to the jack studs. Illustrative depth: its size must come from an approved plan.',
    ),
  ),
  MemberKind.sill: (
    Bi('Appui de fenêtre', 'Rough sill'),
    Bi(
      'Ferme le bas de l’ouverture; repose sur les montants nains.',
      'Closes the bottom of the opening and rests on the cripple studs.',
    ),
  ),
  MemberKind.blocking: (
    Bi('Entretoise', 'Blocking'),
    Bi(
      'Pièce courte entre deux montants : rigidité, coupe-feu ou fond de clouage.',
      'Short piece between studs: stiffness, fire blocking or nailing support.',
    ),
  ),
  MemberKind.joist: (
    Bi('Solive', 'Joist'),
    Bi(
      'Porte le plancher ou le plafond d’un appui à l’autre. Section, portée et entraxe selon plan validé.',
      'Carries the floor or ceiling between supports. Size, span and spacing per approved plan.',
    ),
  ),
  MemberKind.rimJoist: (
    Bi('Solive de rive', 'Rim joist'),
    Bi(
      'Ceinture le plancher et retient le bout des solives.',
      'Encloses the floor and restrains the joist ends.',
    ),
  ),
  MemberKind.nail: (
    Bi('Clouage', 'Nailing'),
    Bi(
      'Symbole d’assemblage cloué. Nombre et longueur des clous selon plan ou code applicable.',
      'Symbol for a nailed joint. Nail count and length per plan or applicable code.',
    ),
  ),
  MemberKind.strap: (
    Bi('Plaque de liaison', 'Tie plate'),
    Bi(
      'Plaque métallique liant deux pièces bout à bout ou dans un angle. Symbole illustratif.',
      'Metal plate tying two members at a joint or corner. Illustrative symbol.',
    ),
  ),
  MemberKind.hanger: (
    Bi('Étrier à solive', 'Joist hanger'),
    Bi(
      'Support métallique au bout d’une solive. Modèle et fixations selon le fabricant et le plan.',
      'Metal support at the end of a joist. Model and fasteners per manufacturer and plan.',
    ),
  ),
  MemberKind.anchor: (
    Bi('Boulon d’ancrage', 'Anchor bolt'),
    Bi(
      'Fixe la lisse basse d’un mur extérieur à son support. Position illustrative.',
      'Fastens an exterior wall’s bottom plate to its support. Illustrative position.',
    ),
  ),
  MemberKind.deviceBox: (
    Bi('Boîte électrique', 'Electrical box'),
    Bi(
      'Boîte d’une prise, d’un interrupteur ou d’un appareil posé sur le plan.',
      'Box for an outlet, switch or device placed on the plan.',
    ),
  ),
  MemberKind.cable: (
    Bi('Câble électrique', 'Electrical cable'),
    Bi(
      'Montée schématique vers le plafond. Circuits et protection à concevoir par un électricien qualifié.',
      'Schematic rise to the ceiling. Circuits and protection to be designed by a qualified electrician.',
    ),
  ),
  MemberKind.pipeCold: (
    Bi('Eau froide', 'Cold water'),
    Bi('Arrivée schématique.', 'Schematic supply.'),
  ),
  MemberKind.pipeHot: (
    Bi('Eau chaude', 'Hot water'),
    Bi('Arrivée schématique.', 'Schematic supply.'),
  ),
  MemberKind.drain: (
    Bi('Évacuation', 'Drain'),
    Bi(
      'Descente schématique. Diamètre, pente et évent selon le code applicable.',
      'Schematic drop. Size, slope and venting per applicable code.',
    ),
  ),
};

/// Pièce désignée dans la vue structure.
@immutable
class StructurePart {
  const StructurePart(this.kind, {this.length, this.plies = 1, this.wallId});
  final MemberKind kind;

  /// Longueur représentée, si elle a un sens pour la pièce.
  final Quantity? length;
  final int plies;
  final String? wallId;
}

class StructureModel {
  const StructureModel(this.faces, this.parts, this.warnings);
  final List<Face3> faces;

  /// Pièces par [Face3.ref].
  final Map<String, StructurePart> parts;
  final List<Bi> warnings;

  int count(MemberKind k) =>
      parts.values.where((p) => p.kind == k).fold(0, (n, p) => n + p.plies);
}

/// Objets raccordés à l'eau : (froide, chaude).
const _plumbed = {
  'sink_cabinet': (true, true),
  'vanity': (true, true),
  'vanity_double': (true, true),
  'pedestal_sink': (true, true),
  'bathtub': (true, true),
  'freestanding_tub': (true, true),
  'shower': (true, true),
  'washer': (true, true),
  'laundry_sink': (true, true),
  'water_heater': (true, true),
  'dishwasher': (false, true),
  'toilet': (true, false),
  'floor_drain': (false, false),
};

/// Suite de murs alignés de même section, montée d'un seul tenant.
class _Run {
  _Run(this.walls, this.nodes, this.starts, this.length, this.thickness);
  final List<(Wall, bool)> walls;
  final List<String> nodes;

  /// Position de chaque nœud le long de la suite.
  final List<Rational> starts;
  final Rational length, thickness;
}

List<_Run> _runs(Plan plan) {
  final used = <String>{}, out = <_Run>[];
  for (final w in plan.walls.values) {
    if (!used.add(w.id)) continue;
    final dir = plan.end(w) - plan.start(w);
    final chain = [(w, true)];
    final nodes = [w.a, w.b];
    for (final forward in [true, false]) {
      while (true) {
        final n = forward ? nodes.last : nodes.first;
        Wall? next;
        for (final x in plan.walls.values) {
          if (used.contains(x.id) || (x.a != n && x.b != n)) continue;
          if (x.thickness != w.thickness || x.height != w.height) continue;
          if ((plan.end(x) - plan.start(x)).cross(dir) != Rational.zero) {
            continue;
          }
          next = x;
          break;
        }
        if (next == null) break;
        used.add(next.id);
        final far = next.a == n ? next.b : next.a;
        if (forward) {
          chain.add((next, next.a == n));
          nodes.add(far);
        } else {
          chain.insert(0, (next, next.b == n));
          nodes.insert(0, far);
        }
      }
    }
    final starts = [Rational.zero];
    for (final (x, _) in chain) {
      starts.add(starts.last + plan.wallLength(x));
    }
    out.add(_Run(chain, nodes, starts, starts.last, w.thickness));
  }
  return out;
}

/// Profondeur réelle d'un montant qui loge dans l'épaisseur totale du mur,
/// parements déduits; parmi les sections courantes du calculateur.
Rational studDepthFor(Rational wallThickness) {
  final sizes = [
    for (final s in ['7/2', '11/2', '29/4']) Quantity.of(s, Unit.inch).si,
  ];
  final room = wallThickness - Quantity.of('1/2', Unit.inch).si;
  return sizes.lastWhere((s) => s <= room, orElse: () => sizes.first);
}

/// Hauteur de linteau dessinée faute de valeur validée.
final Rational _illustrativeHeader = Quantity.of('37/4', Unit.inch).si;
final Rational _joistDepth = Quantity.of('37/4', Unit.inch).si;

/// Ossature complète et assemblages, à titre illustratif.
///
/// Contrairement au métré (longueurs aux axes), les murs sont ici aboutés :
/// un mur file jusqu'à l'angle, l'autre s'y appuie, et la seconde sablière
/// chevauche. Rien n'est dimensionné : voir [memberInfo].
StructureModel structureModel(
  Plan plan,
  Params p, {
  Set<StructureLayer> layers = const {
    StructureLayer.walls,
    StructureLayer.connections,
  },
}) {
  final faces = <Face3>[], parts = <String, StructurePart>{};
  final warnings = <Bi>[];
  final b = studThickness.si;
  void put(
    LineFrame f,
    StructurePart part,
    double s0,
    double s1,
    double d0,
    double d1,
    double z0,
    double z1, {
    String? id,
  }) {
    final ref = id ?? 'm${parts.length}';
    parts[ref] ??= part;
    faces.addAll(
      f.box(
        s0,
        s1,
        d0,
        d1,
        z0,
        z1,
        kind: FaceKind.member,
        ref: ref,
        member: part.kind,
        host: part.wallId,
      ),
    );
  }

  final runs = _runs(plan);
  final depth = [for (final r in runs) studDepthFor(r.thickness)];
  final joints = layers.contains(StructureLayer.connections);

  for (var ri = 0; ri < runs.length; ri++) {
    final r = runs[ri], half = depth[ri] / rat(2);
    final first = plan.nodes[r.nodes.first]!, last = plan.nodes[r.nodes.last]!;
    final u = (last - first).unit;

    // Aboutements : prolongé au coin s'il file, reculé s'il bute.
    Rational end(String node) {
      var out = Rational.zero;
      var butts = false;
      for (var k = 0; k < runs.length; k++) {
        if (k == ri || !runs[k].nodes.contains(node)) continue;
        final o = runs[k];
        final v = (plan.nodes[o.nodes.last]! - plan.nodes[o.nodes.first]!).unit;
        final sine = v.cross(u).abs();
        if (sine < rat('3/10')) continue;
        final reach = depth[k] / rat(2) / sine;
        final ends = o.nodes.first == node || o.nodes.last == node;
        if (!ends || k < ri) butts = true;
        out = maxR(out, reach);
      }
      return butts ? -out : out;
    }

    final e0 = end(r.nodes.first), e1 = end(r.nodes.last);
    final length = r.length + e0 + e1;
    final f = LineFrame(first - u * e0, u);
    final height = r.walls.first.$1.height;
    final plates = p.count('topPlates');
    final zTop = height - b * rat(plates);

    // Ouvertures dans le repère de la suite.
    final openings = <(FramingOpening, String)>[];
    for (var i = 0; i < r.walls.length; i++) {
      final (w, forward) = r.walls[i];
      final len = plan.wallLength(w);
      for (final o in plan.openingsOf(w.id)) {
        final s = forward ? o.offset : len - o.end;
        openings.add((
          FramingOpening(
            offset: _len(r.starts[i] + s + e0),
            width: _len(o.width),
            height: _len(o.height),
            sill: _len(o.sill),
          ),
          w.id,
        ));
      }
    }
    final given = p.maybe('headerDepth')?.si;
    var room = given ?? _illustrativeHeader;
    for (final (o, _) in openings) {
      room = minR(room, zTop - o.sill.si - o.height.si);
    }
    final headers = room > b / rat(2);
    WallFraming framing;
    try {
      framing = frameWall(
        FramingSpec(
          length: _len(length),
          height: _len(height),
          spacing: p.q('spacing'),
          memberThickness: studThickness,
          topPlates: plates,
          jacksPerSide: p.count('jacks'),
          headerPlies: headers ? p.count('headerPlies') : 0,
          headerDepth: headers ? _len(room) : null,
          blockingRows: p.count('blockingRows'),
          openings: [for (final (o, _) in openings) o],
        ),
      );
      warnings.addAll(framing.warnings);
    } on EngineException catch (e) {
      warnings.add(e.message);
      continue;
    }

    String wallAt(Rational s) {
      final x = s - e0;
      for (var i = 0; i < r.walls.length; i++) {
        if (x < r.starts[i + 1]) return r.walls[i].$1.id;
      }
      return r.walls.last.$1.id;
    }

    // Montants de jonction : fond de clouage aux coins et aux refends.
    final extras = <(Rational, Rational)>[], blocks = <(Rational, Rational)>[];
    final crossings = <(Rational, Rational)>[]; // axe, demi-profondeur
    bool clear(Rational a, Rational c) =>
        a.signum >= 0 &&
        c <= length &&
        !openings.any((x) {
          final sides = b * rat(p.count('jacks') + 1);
          final o = x.$1;
          return c > o.offset.si - sides &&
              a < o.offset.si + o.width.si + sides;
        });
    void extra(Rational a) {
      if (clear(a, a + b)) extras.add((a, a + b));
    }

    if (p.count('studsPerCorner') > 0) {
      if (e0.signum > 0) {
        extra(e0 * rat(2));
        if (clear(b, e0 * rat(2))) blocks.add((b, e0 * rat(2)));
      }
      if (e1.signum > 0) {
        extra(length - e1 * rat(2) - b);
        if (clear(length - e1 * rat(2), length - b)) {
          blocks.add((length - e1 * rat(2), length - b));
        }
      }
    }
    for (var i = 1; i < r.nodes.length - 1; i++) {
      for (var k = 0; k < runs.length; k++) {
        if (k == ri || !runs[k].nodes.contains(r.nodes[i])) continue;
        final c = r.starts[i] + e0, h = depth[k] / rat(2);
        crossings.add((c, h));
        if (p.count('studsPerCorner') > 0) {
          extra(c - h - b);
          extra(c + h);
        }
        break;
      }
    }

    final hd = half.toDouble(), bd = b.toDouble();
    if (layers.contains(StructureLayer.walls)) {
      for (final m in framing.members) {
        if (m.kind == MemberKind.topPlate) continue;
        if (m.kind == MemberKind.stud &&
            extras.any((e) => m.s1 > e.$1 && m.s0 < e.$2)) {
          continue;
        }
        final part = StructurePart(
          m.kind,
          length: m.length,
          plies: m.plies,
          wallId: wallAt((m.s0 + m.s1) / rat(2)),
        );
        final id = 'm${parts.length}';
        final (s0, s1) = (m.s0.toDouble(), m.s1.toDouble());
        final (z0, z1) = (m.z0.toDouble(), m.z1.toDouble());
        if (m.plies < 2) {
          put(f, part, s0, s1, -hd, hd, z0, z1, id: id);
        } else {
          // Plis répartis dans l'épaisseur, le jour restant visible.
          final t = math.min(bd, 2 * hd / m.plies);
          final gap = (2 * hd - t * m.plies) / (m.plies - 1);
          for (var i = 0; i < m.plies; i++) {
            final d = -hd + i * (t + gap);
            put(f, part, s0, s1, d, d + t, z0, z1, id: id);
          }
        }
      }
      for (final (a, c) in extras) {
        put(
          f,
          StructurePart(
            MemberKind.extra,
            length: _len(zTop - b),
            wallId: wallAt(a),
          ),
          a.toDouble(),
          c.toDouble(),
          -hd,
          hd,
          bd,
          zTop.toDouble(),
        );
      }
      for (final (a, c) in blocks) {
        for (final z in ['1/6', '1/2', '5/6']) {
          final at = (b + (zTop - b) * rat(z)).toDouble();
          put(
            f,
            StructurePart(
              MemberKind.blocking,
              length: _len(c - a),
              wallId: wallAt(a),
            ),
            a.toDouble(),
            c.toDouble(),
            -hd,
            hd,
            at - .15,
            at + .15,
          );
        }
      }
      for (var i = 0; i < plates; i++) {
        final z = zTop + b * rat(i);
        final cuts = <(Rational, Rational)>[];
        var s0 = Rational.zero, s1 = length;
        if (i.isOdd) {
          // Chevauchement : la sablière du mur qui bute passe par-dessus.
          s0 = e0 * rat(2);
          s1 = length - e1 * rat(2);
          for (final (c, h) in crossings) {
            cuts.add((c - h, c + h));
          }
        }
        var from = s0;
        for (final (a, c) in [...cuts, (s1, s1)]) {
          if (a > from) {
            put(
              f,
              StructurePart(
                MemberKind.topPlate,
                length: _len(a - from),
                wallId: wallAt((from + a) / rat(2)),
              ),
              from.toDouble(),
              a.toDouble(),
              -hd,
              hd,
              z.toDouble(),
              (z + b).toDouble(),
            );
          }
          from = c;
        }
      }
    }

    if (joints) {
      final top = height.toDouble(), low = bd;
      void nail(double s, double d, double z, {bool up = false, int side = 1}) {
        const h = .006;
        final ref = 'm${parts.length}';
        parts[ref] = StructurePart(MemberKind.nail, wallId: wallAt(_r(s)));
        final v = up
            ? [
                f.at(s - h, d - h, z),
                f.at(s + h, d - h, z),
                f.at(s + h, d + h, z),
                f.at(s - h, d + h, z),
              ]
            : side > 0
            ? [
                f.at(s + h, d, z - h),
                f.at(s - h, d, z - h),
                f.at(s - h, d, z + h),
                f.at(s + h, d, z + h),
              ]
            : [
                f.at(s - h, d, z - h),
                f.at(s + h, d, z - h),
                f.at(s + h, d, z + h),
                f.at(s - h, d, z + h),
              ];
        faces.add(
          Face3(
            FaceKind.member,
            v,
            ref: ref,
            member: MemberKind.nail,
            host: parts[ref]!.wallId,
          ),
        );
      }

      const eps = .0008;
      for (final m in framing.members) {
        final c = ((m.s0 + m.s1) / rat(2)).toDouble();
        switch (m.kind) {
          case MemberKind.stud || MemberKind.king:
            for (final side in [-1, 1]) {
              final d = side * (hd + eps);
              nail(c, d, low / 2, side: side);
              nail(c, d, zTop.toDouble() + low / 2, side: side);
            }
            if (plates > 0) nail(c, hd / 2, top + eps, up: true);
          case MemberKind.header:
            // Clous répartis entre les plis et plaque vers chaque poteau.
            final z0 = m.z0.toDouble(), z1 = m.z1.toDouble();
            final n = math.max(2, ((m.s1 - m.s0).toDouble() / .3).round());
            for (var i = 0; i <= n; i++) {
              final s =
                  m.s0.toDouble() +
                  .04 +
                  ((m.s1 - m.s0).toDouble() - .08) * i / n;
              for (final side in [-1, 1]) {
                for (final z in [z0 + (z1 - z0) * .25, z0 + (z1 - z0) * .75]) {
                  nail(s, side * (hd + eps), z, side: side);
                }
              }
            }
            for (final s in [m.s0.toDouble(), m.s1.toDouble()]) {
              put(
                f,
                StructurePart(MemberKind.strap, wallId: wallAt(_r(s))),
                s - .06,
                s + .06,
                hd + .001,
                hd + .003,
                (z0 + z1) / 2 - .02,
                (z0 + z1) / 2 + .02,
              );
            }
          case MemberKind.bottomPlate:
            final outer = plan.roomsOf(wallAt((m.s0 + m.s1) / rat(2)));
            if (outer.length > 1) break;
            final len = (m.s1 - m.s0).toDouble();
            final n = math.max(1, (len / 1.8).ceil());
            for (var i = 0; i <= n; i++) {
              final s = m.s0.toDouble() + .2 + (len - .4) * i / n;
              if (len < .5) break;
              put(
                f,
                StructurePart(MemberKind.anchor, wallId: wallAt(_r(s))),
                s - .025,
                s + .025,
                -.025,
                .025,
                bd,
                bd + .006,
              );
              put(
                f,
                StructurePart(MemberKind.anchor, wallId: wallAt(_r(s))),
                s - .007,
                s + .007,
                -.007,
                .007,
                bd + .006,
                bd + .035,
              );
            }
          default:
            break;
        }
      }
      // Plaques de liaison sur la sablière haute, aux coins et refends.
      for (final s in [
        if (e0.signum > 0) e0,
        if (e1.signum > 0) length - e1,
        for (final (c, _) in crossings) c,
      ]) {
        final x = s.toDouble();
        put(
          f,
          StructurePart(MemberKind.strap, wallId: wallAt(s)),
          x - .035,
          x + .035,
          -math.min(.12, hd * 2),
          math.min(.12, hd * 2),
          top + .001,
          top + .004,
        );
      }
    }
  }

  // ------------------------------------------------ Solives, à titre visuel
  for (final (layer, z0) in [
    (StructureLayer.floor, null),
    (StructureLayer.ceiling, true),
  ]) {
    if (!layers.contains(layer)) continue;
    for (final r in plan.rooms.values) {
      final base = z0 == null
          ? -_joistDepth.toDouble() - .02
          : r.ceilingHeight.toDouble();
      _joists(plan, r, p, base, (f, part, a, c, d0, d1, lo, hi) {
        if (part.kind == MemberKind.hanger && (!joints || z0 != null)) return;
        put(f, part, a, c, d0, d1, lo, hi);
      });
    }
  }

  if (layers.contains(StructureLayer.services)) {
    for (final i in plan.items.values) {
      final t = itemType(i.type), fr = ItemFrame(i);
      final (bx, by) = fr.at(.5, 1);
      final f = LineFrame.raw(bx, by, fr.c, fr.s);
      final room = plan.roomAt(i.at);
      final top = (room?.ceilingHeight ?? rat('2438/1000')).toDouble();
      final z = i.elevation.toDouble(), h = i.height.toDouble();
      if (t.category == ItemCategory.electrical ||
          i.type == 'exterior_light' ||
          i.type == 'baseboard_heater' ||
          i.type == 'heat_pump') {
        final wall = i.wallId;
        if (t.mount == Mount.wall) {
          final w = math.min(fr.w, .1), m = z + h / 2;
          // La boîte est noyée dans l'ossature, derrière le parement.
          put(
            f,
            StructurePart(MemberKind.deviceBox, wallId: wall),
            -w / 2,
            w / 2,
            .012,
            .07,
            m - math.min(h, .12) / 2,
            m + math.min(h, .12) / 2,
          );
          put(
            f,
            StructurePart(
              MemberKind.cable,
              length: _len(fromDouble(math.max(.01, top - m - .06))),
              wallId: wall,
            ),
            -.006,
            .006,
            .04,
            .05,
            m + math.min(h, .12) / 2,
            top,
          );
        } else if (t.mount == Mount.ceiling) {
          final g = LineFrame.raw(fr.x, fr.y, fr.c, fr.s);
          put(
            g,
            const StructurePart(MemberKind.deviceBox),
            -.05,
            .05,
            -.05,
            .05,
            top,
            top + .05,
          );
        }
        continue;
      }
      final water = _plumbed[i.type];
      if (water == null) continue;
      final (cold, hot) = water;
      final tank = i.type == 'water_heater';
      final reach = tank ? h : math.min(h * .75, .6);
      if (cold) {
        put(
          f,
          const StructurePart(MemberKind.pipeCold),
          .09,
          .11,
          .03,
          .05,
          0,
          reach,
        );
      }
      if (hot) {
        put(
          f,
          const StructurePart(MemberKind.pipeHot),
          -.11,
          -.09,
          .03,
          .05,
          0,
          reach,
        );
      }
      if (tank) continue;
      final g = i.wallId == null
          ? LineFrame.raw(fr.x, fr.y, fr.c, fr.s)
          : LineFrame.raw(bx, by, fr.c, fr.s);
      put(
        g,
        const StructurePart(MemberKind.drain),
        -.03,
        .03,
        i.wallId == null ? -.03 : -.2,
        i.wallId == null ? .03 : -.14,
        -.25,
        i.type == 'toilet' || i.type == 'floor_drain' ? .02 : .4,
      );
    }
  }
  return StructureModel(faces, parts, {...warnings}.toList());
}

typedef _Put = void Function(
  LineFrame f,
  StructurePart part,
  double s0,
  double s1,
  double d0,
  double d1,
  double z0,
  double z1,
);

/// Solives dans le sens le plus court de la pièce, à l'entraxe demandé.
void _joists(Plan plan, Room r, Params p, double z0, _Put put) {
  final pts = [
    for (final q in plan.axisPolygon(r)) (q.x.toDouble(), q.y.toDouble()),
  ];
  // Repère du plus long côté.
  var ux = 1.0, uy = 0.0, best = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final (ax, ay) = pts[i];
    final (bx, by) = pts[(i + 1) % pts.length];
    final l = math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
    if (l > best) (best, ux, uy) = (l, (bx - ax) / l, (by - ay) / l);
  }
  double span(double x, double y) {
    final v = [for (final (a, b) in pts) a * x + b * y];
    return v.reduce(math.max) - v.reduce(math.min);
  }

  if (span(ux, uy) < span(-uy, ux)) (ux, uy) = (-uy, ux);
  // u : direction de répartition; les solives courent selon v.
  final (vx, vy) = (-uy, ux);
  final us = [for (final (a, b) in pts) a * ux + b * uy];
  final lo = us.reduce(math.min), hi = us.reduce(math.max);
  final t = studThickness.si.toDouble(), z1 = z0 + _joistDepth.toDouble();
  final gap = p.q('spacing').si.toDouble();
  final centres = <double>[for (var c = lo + gap; c < hi - t; c += gap) c];
  for (final c in centres) {
    final hits = <double>[];
    for (var i = 0; i < pts.length; i++) {
      final (ax, ay) = pts[i];
      final (bx, by) = pts[(i + 1) % pts.length];
      final a = ax * ux + ay * uy - c, b = bx * ux + by * uy - c;
      if ((a > 0) == (b > 0)) continue;
      final k = a / (a - b);
      hits.add((ax + (bx - ax) * k) * vx + (ay + (by - ay) * k) * vy);
    }
    hits.sort();
    for (var i = 0; i + 1 < hits.length; i += 2) {
      final a = hits[i] + t / 2, b = hits[i + 1] - t / 2;
      if (b - a < .1) continue;
      final f = LineFrame.raw(c * ux, c * uy, vx, vy);
      put(
        f,
        StructurePart(MemberKind.joist, length: _len(fromDouble(b - a))),
        a,
        b,
        -t / 2,
        t / 2,
        z0,
        z1,
      );
      for (final (s0, s1) in [(a, a + .05), (b - .05, b)]) {
        for (final (d0, d1) in [
          (-t / 2 - .003, -t / 2 - .0005),
          (t / 2 + .0005, t / 2 + .003),
        ]) {
          put(
            f,
            const StructurePart(MemberKind.hanger),
            s0,
            s1,
            d0,
            d1,
            z0,
            z0 + (z1 - z0) * .7,
          );
        }
      }
    }
  }
  for (var i = 0; i < pts.length; i++) {
    final (ax, ay) = pts[i];
    final (bx, by) = pts[(i + 1) % pts.length];
    final l = math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
    put(
      LineFrame.raw(ax, ay, (bx - ax) / l, (by - ay) / l),
      StructurePart(MemberKind.rimJoist, length: _len(fromDouble(l))),
      0,
      l,
      -t / 2,
      t / 2,
      z0,
      z1,
    );
  }
}

Quantity _len(Rational r) => Quantity(r, Dimension.linear);
Rational _r(double v) => fromDouble(v);
