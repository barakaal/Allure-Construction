import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'calculator.dart';
import 'carpentry.dart';
import 'foundation.dart';
import 'framing.dart';
import 'framing_estimate.dart';
import 'items.dart';
import 'mesh.dart';
import 'networks.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'stair_framing.dart';
import 'text.dart';

/// Couches de la vue structure.
enum StructureLayer {
  walls(Bi('Murs', 'Walls')),
  connections(Bi('Clouage', 'Nailing')),
  floor(Bi('Solives de plancher', 'Floor joists')),
  subfloor(Bi('Sous-plancher', 'Subfloor')),
  stairs(Bi('Escaliers', 'Stairs')),
  ceiling(Bi('Solives de plafond', 'Ceiling joists')),
  roof(Bi('Charpente du toit', 'Roof framing')),
  foundation(Bi('Fondation', 'Foundation')),
  earth(Bi('Excavation', 'Excavation')),
  winter(Bi('Protection d’hiver', 'Winter protection')),
  electrical(Bi('Électricité', 'Electrical')),
  plumbing(Bi('Plomberie', 'Plumbing')),
  hvac(Bi('Chauffage et climatisation', 'Heating & cooling'));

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
    Bi('Montant pleine hauteur (king)', 'King stud'),
    Bi(
      'Montant pleine hauteur de chaque côté d’une ouverture. Le linteau s’y appuie en bout et le poteau d’appui y est cloué à plat.',
      'Full-height stud on each side of an opening. The header butts against it and the jack stud is nailed to its face.',
    ),
  ),
  MemberKind.jack: (
    Bi('Poteau d’appui (jack)', 'Jack stud / trimmer'),
    Bi(
      'Porte le linteau et transmet sa charge à la lisse basse.',
      'Carries the header and brings its load down to the bottom plate.',
    ),
  ),
  MemberKind.cripple: (
    Bi('Petit montant (cripple)', 'Cripple stud'),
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
      'Franchit l’ouverture et reporte la charge sur les poteaux d’appui. Hauteur illustrative : sa section doit provenir d’un plan validé.',
      'Spans the opening and transfers load to the jack studs. Illustrative depth: its size must come from an approved plan.',
    ),
  ),
  MemberKind.sill: (
    Bi('Appui de fenêtre', 'Rough sill'),
    Bi(
      'Ferme le bas de l’ouverture; repose sur les petits montants.',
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
      'Tête de clou à l’endroit où l’on cloue. Touchez une pièce pour lire son clouage.',
      'Nail head where the joint is nailed. Tap a member to read its nailing.',
    ),
  ),
  MemberKind.spacer: (
    Bi('Fourrure de linteau', 'Header spacer'),
    Bi(
      'Remplit le jour entre les plis pour que le linteau affleure les deux faces du mur.',
      'Fills the gap between plies so the header is flush with both wall faces.',
    ),
  ),
  MemberKind.trimmer: (
    Bi('Solive de trémie', 'Trimmer or header joist'),
    Bi(
      'Solive jumelée qui encadre l’ouverture de l’escalier et reprend les solives coupées.',
      'Doubled joist framing the stair opening and carrying the cut joists.',
    ),
  ),
  MemberKind.stringer: (
    Bi('Limon d’escalier', 'Stair stringer'),
    Bi(
      'Pièce inclinée taillée dans un 2x12 : elle porte les marches. Clouée à la planche de suspension en haut, appuyée au plancher ou au palier en bas. Section et portée à faire valider.',
      'Sloped member cut from a 2x12: it carries the treads. Nailed to the hanger board at the top, bearing on the floor or landing at the bottom. Size and span to be validated.',
    ),
  ),
  MemberKind.tread: (
    Bi('Marche', 'Tread'),
    Bi(
      'Planche horizontale clouée sur chaque limon, avec un nez à l’avant.',
      'Horizontal board nailed to every stringer, with a nosing at the front.',
    ),
  ),
  MemberKind.riser: (
    Bi('Contremarche', 'Riser'),
    Bi(
      'Planche verticale qui ferme la marche et raidit l’avant de celle du dessus.',
      'Vertical board closing the step and stiffening the front of the tread above.',
    ),
  ),
  MemberKind.stairHanger: (
    Bi('Planche de suspension', 'Hanger board'),
    Bi(
      'Panneau cloué à la solive de trémie ou au palier. Le haut des limons y est cloué par l’arrière : aucun étrier de métal n’est dessiné.',
      'Panel nailed to the opening header or landing. Stringer tops are nailed to it from behind: no metal hanger is drawn.',
    ),
  ),
  MemberKind.landingJoist: (
    Bi('Cadre de palier', 'Landing framing'),
    Bi(
      'Rives et solives qui portent le palier entre deux volées.',
      'Rims and joists carrying the landing between two flights.',
    ),
  ),
  MemberKind.landingPost: (
    Bi('Poteau de palier', 'Landing post'),
    Bi(
      'Descend la charge du palier au plancher. Ce qui se trouve dessous doit pouvoir la reprendre.',
      'Carries the landing load down to the floor. What lies below must be able to take it.',
    ),
  ),
  MemberKind.landingDeck: (
    Bi('Panneau de palier', 'Landing deck'),
    Bi(
      'Dessus du palier, sous la finition.',
      'Top of the landing, below the finish.',
    ),
  ),
  MemberKind.bridging: (
    Bi('Entretoise de solives', 'Joist blocking'),
    Bi(
      'Pièce pleine entre deux solives : elle les empêche de tourner et partage la charge.',
      'Solid piece between joists: keeps them from twisting and shares the load.',
    ),
  ),
  MemberKind.subfloor: (
    Bi('Panneau de sous-plancher', 'Subfloor panel'),
    Bi(
      'Panneaux de 4 × 8 pi posés en travers des solives, joints décalés d’une rangée à l’autre. Épaisseur selon plan.',
      '4 × 8 ft panels laid across the joists, with staggered joints. Thickness per plan.',
    ),
  ),
  MemberKind.rafter: (
    Bi('Chevron', 'Rafter'),
    Bi(
      'Porte la couverture, de la sablière au faîte. Section, portée et fixation selon plan validé.',
      'Carries the roofing from the top plate to the ridge. Size, span and fastening per approved plan.',
    ),
  ),
  MemberKind.ridge: (
    Bi('Faîte, arêtier ou noue', 'Ridge, hip or valley'),
    Bi(
      'Reçoit le bout des chevrons là où deux versants se rencontrent.',
      'Receives the rafter ends where two roof planes meet.',
    ),
  ),
  MemberKind.fascia: (
    Bi('Bordure de toit', 'Fascia'),
    Bi(
      'Relie le bas des chevrons et reçoit la gouttière.',
      'Ties the rafter tails together and receives the gutter.',
    ),
  ),
  MemberKind.trussChord: (
    Bi('Membrure de ferme', 'Truss top chord'),
    Bi(
      'Dessus de la ferme : elle suit la pente et reçoit les panneaux de toit.',
      'Top of the truss: it follows the slope and receives the roof deck.',
    ),
  ),
  MemberKind.trussTie: (
    Bi('Entrait de ferme', 'Truss bottom chord'),
    Bi(
      'Bas de la ferme : il retient les murs et porte le plafond.',
      'Bottom of the truss: it ties the walls and carries the ceiling.',
    ),
  ),
  MemberKind.trussWeb: (
    Bi('Diagonale de ferme', 'Truss web'),
    Bi(
      'Relie le haut et le bas. Ne jamais couper ni percer une ferme sans l’accord de son concepteur.',
      'Links top and bottom. Never cut or drill a truss without its designer’s approval.',
    ),
  ),
  MemberKind.excavation: (
    Bi('Fouille', 'Excavation'),
    Bi(
      'Trou à ouvrir, espace de travail compris. La pente des parois dépend du sol : à faire valider avant d’y descendre.',
      'Hole to open, working space included. Side slope depends on the soil: have it validated before anyone goes down.',
    ),
  ),
  MemberKind.footing: (
    Bi('Semelle', 'Footing'),
    Bi(
      'Répartit le poids sur le sol. Largeur et épaisseur : plan approuvé.',
      'Spreads the load over the soil. Width and thickness: approved plan.',
    ),
  ),
  MemberKind.foundationWall: (
    Bi('Mur de fondation', 'Foundation wall'),
    Bi(
      'Porte la maison et retient la terre. Épaisseur et armature : plan approuvé.',
      'Carries the house and holds back the earth. Thickness and reinforcement: approved plan.',
    ),
  ),
  MemberKind.pier: (
    Bi('Pilier de béton', 'Concrete pier'),
    Bi(
      'Colonne coulée dans un tube de carton. Écart et diamètre : plan approuvé.',
      'Column poured in a cardboard tube. Spacing and diameter: approved plan.',
    ),
  ),
  MemberKind.screwPile: (
    Bi('Pieu vissé', 'Screw pile'),
    Bi(
      'Tube d’acier à hélice, vissé jusqu’au couple demandé par l’installateur.',
      'Steel tube with a helix, screwed to the torque set by the installer.',
    ),
  ),
  MemberKind.concreteSlab: (
    Bi('Dalle', 'Slab'),
    Bi(
      'Plancher de béton coulé sur le lit de pierre.',
      'Concrete floor poured on the stone bed.',
    ),
  ),
  MemberKind.rebar: (
    Bi('Barre d’armature', 'Rebar'),
    Bi(
      'Acier noyé au milieu du béton. Nombre, diamètre et recouvrements : plan approuvé.',
      'Steel set inside the concrete. Number, diameter and laps: approved plan.',
    ),
  ),
  MemberKind.gravel: (
    Bi('Lit de pierre', 'Stone bed'),
    Bi(
      'Pierre nette compactée : elle draine et coupe l’humidité.',
      'Compacted clean stone: it drains and stops moisture.',
    ),
  ),
  MemberKind.rigidFoam: (
    Bi('Isolant rigide', 'Rigid insulation'),
    Bi(
      'Garde la chaleur et éloigne le gel. Épaisseur et résistance : plan approuvé.',
      'Keeps heat in and frost away. Thickness and strength: approved plan.',
    ),
  ),
  MemberKind.drainTile: (
    Bi('Drain de fondation', 'Foundation drain'),
    Bi(
      'Tuyau perforé au pied des semelles; il mène l’eau loin de la maison.',
      'Perforated pipe at the footings; it carries water away from the house.',
    ),
  ),
  MemberKind.blanket: (
    Bi('Protection contre le froid', 'Cold protection'),
    Bi(
      'Couvertures ou abri chauffé pendant que le béton durcit. Aérer un abri chauffé au combustible.',
      'Blankets or heated enclosure while concrete hardens. Ventilate an enclosure heated with fuel.',
    ),
  ),
  MemberKind.anchor: (
    Bi('Boulon d’ancrage', 'Anchor bolt'),
    Bi(
      'Fixe la lisse du niveau le plus bas à la fondation. Position illustrative.',
      'Fastens the lowest level’s plate to the foundation. Illustrative position.',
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
  MemberKind.duct: (
    Bi('Conduit d’air', 'Supply duct'),
    Bi(
      'Amène l’air chaud ou frais aux grilles. Section et débit à calculer par un spécialiste.',
      'Carries warm or cool air to registers. Size and airflow to be calculated by a specialist.',
    ),
  ),
  MemberKind.ductReturn: (
    Bi('Retour d’air', 'Return duct'),
    Bi(
      'Ramène l’air des pièces à l’appareil.',
      'Brings room air back to the unit.',
    ),
  ),
  MemberKind.exhaust: (
    Bi('Sortie d’air', 'Exhaust duct'),
    Bi(
      'Rejette l’air vicié dehors, par le mur extérieur le plus proche.',
      'Sends stale air outside through the nearest exterior wall.',
    ),
  ),
  MemberKind.refrigerant: (
    Bi('Ligne de réfrigérant', 'Refrigerant line'),
    Bi(
      'Relie la tête murale à l’unité extérieure. Pose réservée à un frigoriste qualifié.',
      'Links the wall head to the outdoor unit. To be installed by a qualified technician.',
    ),
  ),
  MemberKind.hydronic: (
    Bi('Tuyau de chauffage', 'Heating pipe'),
    Bi(
      'Alimente les radiateurs à eau; le retour n’est pas dessiné.',
      'Feeds hot-water radiators; the return is not drawn.',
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

  /// Longueur cumulée des pièces dessinées d'un même rôle.
  Quantity length(MemberKind k) => parts.values.fold(
    Quantity.zero(Dimension.linear),
    (s, p) =>
        p.kind == k && p.length != null ? s + p.length!.scale(p.plies) : s,
  );
}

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

/// Solives de plafond, de la hauteur des chevrons dessinés.
final Rational _ceilingDepth = Quantity.of('11/2', Unit.inch).si;

/// Longueurs de clou citées par [joints].
final Quantity nail63 = _len(rat('0.063')),
    nail76 = _len(rat('0.076')),
    nail82 = _len(rat('0.082'));

/// Ossature complète et assemblages, à titre illustratif.
///
/// Contrairement au métré (longueurs aux axes), les murs sont ici aboutés :
/// un mur file jusqu'à l'angle, l'autre s'y appuie, et la seconde sablière
/// chevauche. Rien n'est dimensionné : voir [memberInfo] et [joints].
///
/// [onFoundation] : niveau le plus bas, boulonné à la fondation; ailleurs la
/// lisse est clouée au plancher. [holes] : trémies du plancher. [roof] : toit
/// du niveau, seulement ce que les étages supérieurs ne couvrent pas. [rooms] :
/// pièces dont le plancher et le plafond sont montés; toutes par défaut.
StructureModel structureModel(
  Plan plan,
  Params p, {
  Set<StructureLayer> layers = const {
    StructureLayer.walls,
    StructureLayer.connections,
  },
  Networks? networks,
  bool onFoundation = true,
  List<List<(double, double)>> holes = const [],
  RoofModel? Function()? roof,
  Set<String>? rooms,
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

  // Des murs coulés ne sont pas charpentés.
  final runs = [
    for (final r in _runs(plan))
      if (!plan.shell.concreteWalls ||
          r.walls.any((w) => plan.roomsOf(w.$1.id).length > 1))
        r,
  ];
  final depth = [for (final r in runs) studDepthFor(r.thickness)];
  final nailed = layers.contains(StructureLayer.connections);
  var wide = false;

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
        if (m.kind == MemberKind.header && m.s1 - m.s0 > rat(3)) wide = true;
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
            if (i + 1 < m.plies && gap > .002) {
              put(
                f,
                StructurePart(
                  MemberKind.spacer,
                  length: m.length,
                  wallId: part.wallId,
                ),
                s0,
                s1,
                d + t,
                d + t + gap,
                z0,
                z1,
              );
            }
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

    if (nailed) {
      const h = .006, eps = .0008;
      final low = bd, top = height.toDouble(), zt = zTop.toDouble();
      // Têtes tournées vers le bout du mur (s), une face (d) ou le haut (z).
      void head(
        Quantity size,
        double s,
        double d,
        double z, {
        int ds = 0,
        int dd = 0,
      }) {
        final ref = 'm${parts.length}';
        parts[ref] = StructurePart(
          MemberKind.nail,
          length: size,
          wallId: wallAt(_r(s)),
        );
        final v = ds != 0
            ? [
                f.at(s, d - h * ds, z - h),
                f.at(s, d + h * ds, z - h),
                f.at(s, d + h * ds, z + h),
                f.at(s, d - h * ds, z + h),
              ]
            : dd != 0
            ? [
                f.at(s + h * dd, d, z - h),
                f.at(s - h * dd, d, z - h),
                f.at(s - h * dd, d, z + h),
                f.at(s + h * dd, d, z + h),
              ]
            : [
                f.at(s - h, d - h, z),
                f.at(s + h, d - h, z),
                f.at(s + h, d + h, z),
                f.at(s - h, d + h, z),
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

      // Clous en biais : deux par côté libre, à chaque bout de la pièce.
      void toe(double s0, double s1, double z0, double z1) {
        final up = math.min(.03, (z1 - z0) / 3);
        for (final z in [z0 + up, z1 - up]) {
          for (final d in [-hd / 2, hd / 2]) {
            head(nail63, s0 - eps, d, z, ds: -1);
            head(nail63, s1 + eps, d, z, ds: 1);
          }
        }
      }

      // Rangée régulière, en quinconce.
      void row(Quantity size, double s0, double s1, double step, double z) {
        final n = math.max(1, ((s1 - s0 - .1) / step).ceil());
        if (s1 - s0 < .12) return;
        for (var i = 0; i <= n; i++) {
          head(
            size,
            s0 + .05 + (s1 - s0 - .1) * i / n,
            i.isEven ? -hd / 2 : hd / 2,
            z,
          );
        }
      }

      for (final (a, c) in extras) {
        toe(a.toDouble(), c.toDouble(), low, zt);
      }
      for (final m in framing.members) {
        final (s0, s1) = (m.s0.toDouble(), m.s1.toDouble());
        final (z0, z1) = (m.z0.toDouble(), m.z1.toDouble());
        final mid = (s0 + s1) / 2;
        switch (m.kind) {
          case MemberKind.stud || MemberKind.cripple:
            if (m.kind == MemberKind.stud &&
                extras.any((e) => m.s1 > e.$1 && m.s0 < e.$2)) {
              break;
            }
            if (m.kind == MemberKind.stud) {
              toe(s0, s1, z0, z1);
              break;
            }
            // Un petit montant de bout n'a qu'un côté libre.
            final up = math.min(.03, (z1 - z0) / 3);
            bool tight(Rational at) => framing.members.any(
              (o) =>
                  o != m &&
                  (o.kind == MemberKind.king || o.kind == MemberKind.jack) &&
                  (o.s0 == at || o.s1 == at),
            );
            final (left, right) = (!tight(m.s0), !tight(m.s1));
            // Sous un appui, le haut est cloué en bout à travers lui.
            final under = framing.members.any(
              (o) =>
                  o.kind == MemberKind.sill &&
                  o.z0 == m.z1 &&
                  o.s0 <= m.s0 &&
                  m.s1 <= o.s1,
            );
            for (final z in [z0 + up, if (!under) z1 - up]) {
              for (final d in [-hd / 2, hd / 2]) {
                if (left) head(nail63, s0 - eps, d, z, ds: -1);
                if (right) head(nail63, s1 + eps, d, z, ds: 1);
              }
            }
          case MemberKind.jack:
            // Poteau d'appui cloué à plat sur le montant pleine hauteur.
            final left = framing.members.any(
              (o) =>
                  o.kind == MemberKind.header &&
                  o.s0 <= m.s0 &&
                  m.s1 <= o.s0 + b * rat(p.count('jacks')),
            );
            final n = math.max(1, ((z1 - z0 - .3) / .75).ceil());
            for (var i = 0; i <= n; i++) {
              final z = z0 + .15 + (z1 - z0 - .3) * i / n;
              head(
                nail76,
                left ? s1 + eps : s0 - eps,
                i.isEven ? -hd / 2 : hd / 2,
                z,
                ds: left ? 1 : -1,
              );
            }
          case MemberKind.header:
            // Deux clous par bout, plantés à travers le montant voisin.
            for (final side in [-1, 1]) {
              for (final k in [.3, .7]) {
                head(
                  nail82,
                  side < 0 ? s0 - bd - eps : s1 + bd + eps,
                  k < .5 ? -hd / 2 : hd / 2,
                  z0 + (z1 - z0) * k,
                  ds: side,
                );
              }
            }
          case MemberKind.sill:
            for (final o in framing.members) {
              if (o.kind != MemberKind.cripple || o.z1 != m.z0) continue;
              if (o.s0 < m.s0 || o.s1 > m.s1) continue;
              final c = ((o.s0 + o.s1) / rat(2)).toDouble();
              for (final d in [-hd / 2, hd / 2]) {
                head(nail82, c, d, z1 + eps);
              }
            }
          case MemberKind.bottomPlate:
            final outer = plan.roomsOf(wallAt(_r(mid))).length < 2;
            if (!outer || !onFoundation) {
              row(nail82, s0, s1, outer ? .4 : .6, z1 + eps);
              break;
            }
            // Boulon, rondelle et écrou, au plus aux 2,4 m.
            final len = s1 - s0;
            if (len < .5) break;
            final n = math.max(1, ((len - .4) / 2.4).ceil());
            for (var i = 0; i <= n; i++) {
              final s = s0 + .2 + (len - .4) * i / n;
              final id = 'm${parts.length}';
              final part = StructurePart(
                MemberKind.anchor,
                wallId: wallAt(_r(s)),
              );
              for (final (r, a, c) in [
                (.025, low, low + .004),
                (.0095, low + .004, low + .015),
                (.00635, low + .015, low + .032),
              ]) {
                put(f, part, s - r, s + r, -r, r, a, c, id: id);
              }
            }
          default:
            break;
        }
      }
      if (plates > 1) {
        row(nail76, 0, length.toDouble(), .6, top + eps);
        // Chevauchement des coins et refends : bois sur bois.
        for (final s in [
          if (e0.signum > 0) e0,
          if (e1.signum > 0) length - e1,
          for (final (c, _) in crossings) c,
        ]) {
          for (final (x, y) in [(-.02, -.02), (.02, .02)]) {
            head(nail76, s.toDouble() + x, y, top + eps);
          }
        }
      }
    }
  }
  if (wide && p.count('jacks') < 2) {
    warnings.add(
      const Bi(
        'Ouverture de plus de 3 m : des montants triplés de chaque côté peuvent être exigés (repère : C.-B. 2012, 9.23.10.6, non validé).',
        'Opening wider than 3 m: tripled studs on each side may be required (reference: BC 2012, 9.23.10.6, not validated).',
      ),
    );
  }

  // ------------------------------------------------ Solives, à titre visuel
  final rims = <String>{};
  if (layers.contains(StructureLayer.floor) ||
      layers.contains(StructureLayer.subfloor)) {
    for (final r in plan.rooms.values) {
      if (rooms != null && !rooms.contains(r.id)) continue;
      // Une dalle n'a ni solives ni sous-plancher.
      if (plan.shell.foundation != null && plan.shell.concreteFloor) break;
      final frame = _JoistFrame.of(plan, r, holes);
      if (layers.contains(StructureLayer.floor)) {
        frame.joists(
          p.q('spacing').si.toDouble(),
          -_joistDepth.toDouble() - .02,
          _joistDepth.toDouble(),
          rims,
          put,
          nail: nailed
              ? (face, ref) {
                  parts[ref] = StructurePart(MemberKind.nail, length: nail82);
                  faces.add(face);
                }
              : null,
          next: () => 'm${parts.length}',
        );
      }
      if (layers.contains(StructureLayer.subfloor)) {
        for (final (n, panel) in frame.panels().indexed) {
          final ref = 'm${parts.length}';
          parts[ref] = const StructurePart(MemberKind.subfloor);
          faces.addAll(_slab(panel, -.019, -.003, ref, n));
        }
      }
    }
  }
  if (layers.contains(StructureLayer.stairs)) {
    final chosen = rooms == null
        ? plan.items.values
        : plan.itemsOf([for (final id in rooms) plan.rooms[id]!]);
    for (final i in chosen.where(isFramedStairs)) {
      if (stringerThroat(i) <= 0) {
        warnings.add(
          const Bi(
            'Un escalier est trop raide pour des limons entaillés : ajoutez des marches ou allongez-le.',
            'A staircase is too steep for notched stringers: add steps or make it longer.',
          ),
        );
        continue;
      }
      frameStairs(
        i,
        put: put,
        add: (part, shape) {
          final ref = 'm${parts.length}';
          parts[ref] = part;
          for (final v in shape) {
            faces.add(Face3(FaceKind.member, v, ref: ref, member: part.kind));
          }
        },
      );
    }
  }
  // Les entraits des fermes portent le plafond; une cathédrale n'en a pas.
  final framing = plan.shell.roof?.built ?? RoofFraming.rafters;
  final covered =
      layers.contains(StructureLayer.roof) ||
          layers.contains(StructureLayer.ceiling)
      ? (roof == null ? roofModel(plan) : roof())
      : null;
  if (layers.contains(StructureLayer.ceiling) &&
      (framing == RoofFraming.rafters || (covered?.isEmpty ?? true))) {
    rims.clear();
    for (final r in plan.rooms.values) {
      if (rooms != null && !rooms.contains(r.id)) continue;
      _JoistFrame.of(plan, r, const []).joists(
        p.q('spacing').si.toDouble(),
        r.ceilingHeight.toDouble(),
        _ceilingDepth.toDouble(),
        rims,
        put,
        next: () => 'm${parts.length}',
      );
    }
  }
  if (layers.contains(StructureLayer.roof)) {
    final model = covered;
    if (model == null) {
      warnings.add(
        const Bi(
          'Aucun toit sur ce niveau : choisissez-en un dans la vue Maison 3D.',
          'No roof on this level: choose one in the 3D house view.',
        ),
      );
    } else {
      warnings.addAll(model.notes);
      final top = V3(0, 0, plan.ceiling.toDouble());
      final gap = p.q('spacing').si.toDouble();
      final beams = framing == RoofFraming.trusses
          ? [
              for (final t in roofTrusses(model, outlines(plan), gap))
                ...t.beams,
              for (final b in roofBeams(model, gap))
                if (b.kind == MemberKind.fascia) b,
            ]
          : roofBeams(model, gap);
      if (framing == RoofFraming.trusses) warnings.add(trussNotice);
      if (framing == RoofFraming.cathedral) warnings.add(ridgeNotice);
      for (final beam in beams) {
        final ref = 'm${parts.length}';
        parts[ref] = StructurePart(
          beam.kind,
          length: _len(fromDouble(beam.length)),
        );
        faces.addAll(
          beamFaces(
            beam,
            ref: ref,
          ).map((f) => f.withPoints([for (final v in f.points) v + top])),
        );
      }
    }
  }

  // ---------------------------------------------------------- Fondation
  final ground = {
    StructureLayer.foundation,
    StructureLayer.earth,
    StructureLayer.winter,
  }.intersection(layers);
  if (ground.isNotEmpty && onFoundation) {
    final base = foundationModel(plan);
    if (base == null) {
      if (!layers.contains(StructureLayer.walls)) {
        warnings.add(
          const Bi(
            'Aucune fondation choisie : créez-la dans la vue Maison 3D.',
            'No foundation chosen: create it in the 3D house view.',
          ),
        );
      }
    } else {
      final on = ground.contains(StructureLayer.foundation);
      for (final x in base.parts(
        concrete: on,
        bars: on,
        earth: ground.contains(StructureLayer.earth),
        winter: ground.contains(StructureLayer.winter),
      )) {
        final ref = 'm${parts.length}';
        parts[ref] = StructurePart(
          x.kind,
          length: x.length == null ? null : _len(fromDouble(x.length!)),
        );
        faces.addAll([
          for (final f in x.faces)
            Face3(FaceKind.member, f, ref: ref, member: x.kind),
        ]);
      }
      warnings.addAll(base.notes);
    }
  }

  // ------------------------------------------------------------- Réseaux
  final trades = {
    if (layers.contains(StructureLayer.electrical)) Trade.electrical,
    if (layers.contains(StructureLayer.plumbing)) Trade.plumbing,
    if (layers.contains(StructureLayer.hvac)) Trade.hvac,
  };
  if (trades.isNotEmpty) {
    final net = networks ?? networksOf(plan);
    // En tête : ce sont les seuls avis qui demandent un geste.
    warnings.insertAll(0, [
      for (final (t, note) in net.notes)
        if (trades.contains(t)) note,
    ]);
    const f = LineFrame.raw(0, 0, 1, 0);
    for (final r in net.runs) {
      if (!trades.contains(r.trade)) continue;
      final (x0, x1, y0, y1, z0, z1) = runBox(r);
      put(
        f,
        StructurePart(r.kind, length: _len(r.length)),
        x0,
        x1,
        y0,
        y1,
        z0,
        z1,
      );
    }
    if (trades.contains(Trade.electrical)) {
      for (final i in plan.items.values) {
        final t = itemType(i.type);
        if (!isPowered(t) && i.type != 'panel') continue;
        final fr = ItemFrame(i), h = i.height.toDouble();
        final wall = t.mount == Mount.wall;
        final (bx, by) = wall ? fr.at(.5, 1) : (fr.x, fr.y);
        final m = i.elevation.toDouble() + h / 2;
        final w = i.type == 'panel' ? fr.w / 2 : math.min(fr.w, .1) / 2;
        final v = i.type == 'panel' ? h / 2 : math.min(h, .12) / 2;
        final top = i.elevation.toDouble() + h;
        // La boîte est noyée dans l'ossature, derrière le parement.
        put(
          LineFrame.raw(bx, by, fr.c, fr.s),
          StructurePart(MemberKind.deviceBox, wallId: i.wallId),
          -w,
          w,
          wall ? .012 : -.05,
          wall ? .07 : .05,
          wall ? m - v : top,
          wall ? m + v : top + .05,
        );
      }
    }
  }
  return StructureModel(faces, parts, {...warnings}.toList());
}

const trussNotice = Bi(
  'Fermes dessinées à titre de principe : le fabricant les conçoit et fournit leur plan de pose et de contreventement.',
  'Trusses drawn in principle only: the manufacturer designs them and supplies the layout and bracing plan.',
);
const ridgeNotice = Bi(
  'Plafond cathédrale : sans solives de plafond, la poutre de faîte et ses appuis doivent être conçus par un professionnel.',
  'Cathedral ceiling: without ceiling joists, the ridge beam and its supports must be designed by a professional.',
);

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

/// Dalle mince de contour [p], antihoraire.
Iterable<Face3> _slab(
  List<(double, double)> p,
  double z0,
  double z1,
  String ref,
  int n,
) sync* {
  // Trois teintes voisines : les joints se lisent sans trait.
  final color = const [0xFF9A7446, 0xFFA98252, 0xFF8D693E][n % 3];
  Face3 f(List<V3> v) => Face3(
    FaceKind.member,
    v,
    ref: ref,
    member: MemberKind.subfloor,
    color: color,
  );
  yield f([for (final (x, y) in p) V3(x, y, z1)]);
  yield f([for (final (x, y) in p.reversed) V3(x, y, z0)]);
  for (var i = 0; i < p.length; i++) {
    final (ax, ay) = p[i];
    final (bx, by) = p[(i + 1) % p.length];
    yield f([V3(ax, ay, z0), V3(bx, by, z0), V3(bx, by, z1), V3(ax, ay, z1)]);
  }
}

/// Plancher ou plafond d'une pièce : u répartit les solives, qui courent selon
/// v, le sens le plus court.
class _JoistFrame {
  _JoistFrame(this.pts, this.keys, this.ux, this.uy, this.holes);

  factory _JoistFrame.of(
    Plan plan,
    Room r,
    List<List<(double, double)>> holes,
  ) {
    final pts = [
      for (final q in plan.axisPolygon(r)) (q.x.toDouble(), q.y.toDouble()),
    ];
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
    final n = r.nodeIds.length;
    final frame = _JoistFrame(
      pts,
      [
        for (var i = 0; i < n; i++)
          ([r.nodeIds[i], r.nodeIds[(i + 1) % n]]..sort()).join('|'),
      ],
      ux,
      uy,
      const [],
    );
    return _JoistFrame(pts, frame.keys, ux, uy, [
      for (final h in holes) ?frame._box(h),
    ]);
  }

  final List<(double, double)> pts;
  final List<String> keys;
  final double ux, uy;

  /// Trémies : (u0, u1, v0, v1).
  final List<(double, double, double, double)> holes;

  static const t = .0381;
  double get vx => -uy;
  double get vy => ux;
  (double, double) world(double u, double v) =>
      (u * ux + v * vx, u * uy + v * vy);

  (double, double, double, double)? _box(List<(double, double)> h) {
    final us = [for (final (x, y) in h) x * ux + y * uy];
    final vs = [for (final (x, y) in h) x * vx + y * vy];
    final box = (
      us.reduce(math.min),
      us.reduce(math.max),
      vs.reduce(math.min),
      vs.reduce(math.max),
    );
    final u = (box.$1 + box.$2) / 2, v = (box.$3 + box.$4) / 2;
    return spans(u).any((s) => s.$1 < v && v < s.$2) ? box : null;
  }

  /// Portées de la pièce à l'abscisse [u].
  List<(double, double)> spans(double u) {
    final hits = <double>[];
    for (var i = 0; i < pts.length; i++) {
      final (ax, ay) = pts[i];
      final (bx, by) = pts[(i + 1) % pts.length];
      final a = ax * ux + ay * uy - u, b = bx * ux + by * uy - u;
      if ((a > 0) == (b > 0)) continue;
      final k = a / (a - b);
      hits.add((ax + (bx - ax) * k) * vx + (ay + (by - ay) * k) * vy);
    }
    hits.sort();
    return [
      for (var i = 0; i + 1 < hits.length; i += 2)
        if (hits[i + 1] - hits[i] > .1 + t)
          (hits[i] + t / 2, hits[i + 1] - t / 2),
    ];
  }

  void joists(
    double gap,
    double z0,
    double depth,
    Set<String> rims,
    _Put put, {
    required String Function() next,
    void Function(Face3 face, String ref)? nail,
  }) {
    final z1 = z0 + depth;
    final us = [for (final (a, b) in pts) a * ux + b * uy];
    final lo = us.reduce(math.min), hi = us.reduce(math.max);
    final (ax, ay) = (LineFrame.raw(0, 0, vx, vy), LineFrame.raw(0, 0, ux, uy));
    // Dans le repère de v, la normale à gauche est -u.
    void along(MemberKind k, double u0, double u1, double a, double b) => put(
      ax,
      StructurePart(k, length: _len(fromDouble(b - a))),
      a,
      b,
      -u1,
      -u0,
      z0,
      z1,
    );
    void across(MemberKind k, double v0, double v1, double a, double b) => put(
      ay,
      StructurePart(k, length: _len(fromDouble(b - a))),
      a,
      b,
      v0,
      v1,
      z0,
      z1,
    );

    // Encadrement jumelé des trémies.
    final busy = <(double, double)>[];
    for (final (u0, u1, v0, v1) in holes) {
      (double, double)? run(double u) =>
          spans(u)
              .where((s) => s.$1 < (v0 + v1) / 2 && (v0 + v1) / 2 < s.$2)
              .firstOrNull;
      for (final (a, b) in [(u0 - 2 * t, u0), (u1, u1 + 2 * t)]) {
        if (a < lo + t / 2 || b > hi - t / 2) continue;
        final s = run((a + b) / 2);
        if (s == null) continue;
        busy.add((a, b));
        along(MemberKind.trimmer, a, a + t, s.$1, s.$2);
        along(MemberKind.trimmer, a + t, b, s.$1, s.$2);
      }
      final s = run((u0 + u1) / 2);
      if (s == null) continue;
      final (e0, e1) = (math.max(u0, lo + t / 2), math.min(u1, hi - t / 2));
      for (final (a, b) in [(v0 - 2 * t, v0), (v1, v1 + 2 * t)]) {
        if (a < s.$1 || b > s.$2) continue;
        across(MemberKind.trimmer, a, a + t, e0, e1);
        across(MemberKind.trimmer, a + t, b, e0, e1);
      }
    }

    final centres = [
      for (var c = lo + gap; c < hi - t; c += gap)
        if (!busy.any((b) => c + t / 2 > b.$1 && c - t / 2 < b.$2)) c,
    ];
    List<(double, double)> open(double c, double margin) {
      var out = spans(c);
      for (final (u0, u1, v0, v1) in holes) {
        if (c + margin <= u0 || c - margin >= u1) continue;
        out = [
          for (final (a, b) in out)
            if (b <= v0 - 2 * t || a >= v1 + 2 * t)
              (a, b)
            else ...[
              if (v0 - 2 * t - a > .1) (a, v0 - 2 * t),
              if (b - v1 - 2 * t > .1) (v1 + 2 * t, b),
            ],
        ];
      }
      return out;
    }

    for (final c in centres) {
      for (final (a, b) in open(c, t / 2)) {
        along(MemberKind.joist, c - t / 2, c + t / 2, a, b);
        if (nail == null) continue;
        // Un clou en biais de chaque côté, à chaque appui.
        for (final v in [a + .04, b - .04]) {
          for (final side in [-1, 1]) {
            const h = .006;
            final u = c + side * (t / 2 + .0008), z = z0 + .03;
            V3 at(double dv, double dz) {
              final (x, y) = world(u, v + dv * side);
              return V3(x, y, z + dz);
            }

            nail(
              Face3(
                FaceKind.member,
                [at(-h, -h), at(h, -h), at(h, h), at(-h, h)],
                ref: next(),
                member: MemberKind.nail,
              ),
              next(),
            );
          }
        }
      }
    }

    // Entretoises pleines : jamais plus de 2,1 m entre deux rangées.
    final lines = [...centres.map((c) => (c - t / 2, c + t / 2)), ...busy]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    for (var i = 0; i + 1 < lines.length; i++) {
      final (u0, u1) = (lines[i].$2, lines[i + 1].$1);
      if (u1 - u0 < .05) continue;
      final mid = (u0 + u1) / 2;
      if (holes.any((h) => h.$1 < mid && mid < h.$2)) continue;
      for (final (a, b) in spans(mid)) {
        final n = ((b - a) / 2.1).ceil() - 1;
        for (var k = 1; k <= n; k++) {
          final v = a + (b - a) * k / (n + 1);
          if ([lines[i], lines[i + 1]].any(
            (l) => !spans((l.$1 + l.$2) / 2).any((s) => s.$1 < v && v < s.$2),
          )) {
            continue;
          }
          across(MemberKind.bridging, v - t / 2, v + t / 2, u0, u1);
        }
      }
    }
    for (var i = 0; i < pts.length; i++) {
      // Une seule solive de rive au-dessus d'un mur commun à deux pièces.
      if (!rims.add(keys[i])) continue;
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

  /// Panneaux de 4 × 8 pi en travers des solives, joints en quinconce.
  Iterable<List<(double, double)>> panels() sync* {
    const long = 2.4384, wide = 1.2192, gap = .0015;
    final us = [for (final (x, y) in pts) x * ux + y * uy];
    final vs = [for (final (x, y) in pts) x * vx + y * vy];
    final (u0, u1) = (us.reduce(math.min), us.reduce(math.max));
    final (v0, v1) = (vs.reduce(math.min), vs.reduce(math.max));
    var odd = false;
    for (var v = v0; v < v1 - .01; v += wide, odd = !odd) {
      for (var u = odd ? u0 - long / 2 : u0; u < u1 - .01; u += long) {
        // Ce que le panneau garde : la pièce moins tout ce qui l'entoure.
        var kept = pts;
        for (final (nu, nv, k) in [
          (1.0, 0.0, u + gap),
          (-1.0, 0.0, -(u + long - gap)),
          (0.0, 1.0, v + gap),
          (0.0, -1.0, -(v + wide - gap)),
        ]) {
          kept = _keep(kept, nu * ux + nv * vx, nu * uy + nv * vy, k);
          if (kept.length < 3) break;
        }
        if (kept.length < 3) continue;
        var parts = [kept];
        for (final (a, b, c, d) in holes) {
          final hole = [world(a, c), world(b, c), world(b, d), world(a, d)];
          parts = [for (final p in parts) ...outsideOf(p, hole)];
        }
        yield* parts;
      }
    }
  }

  static List<(double, double)> _keep(
    List<(double, double)> p,
    double nx,
    double ny,
    double k,
  ) {
    final out = <(double, double)>[];
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      final x = a.$1 * nx + a.$2 * ny - k, y = b.$1 * nx + b.$2 * ny - k;
      if (x >= 0) out.add(a);
      if ((x > 0 && y < 0) || (x < 0 && y > 0)) {
        final s = x / (x - y);
        out.add((a.$1 + (b.$1 - a.$1) * s, a.$2 + (b.$2 - a.$2) * s));
      }
    }
    return out;
  }
}

Quantity _len(Rational r) => Quantity(r, Dimension.linear);
Rational _r(double v) => fromDouble(v);
