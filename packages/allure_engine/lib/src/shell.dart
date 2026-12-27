import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'numeric.dart';
import 'text.dart';

/// Place d'un plan dans la maison.
enum LevelRole {
  storey(Bi('Étage', 'Storey')),
  basement(Bi('Sous-sol', 'Basement')),

  /// Variante ou bâtiment à part : absent de la maison assemblée.
  separate(Bi('Hors de la maison', 'Not part of the house'));

  const LevelRole(this.label);
  final Bi label;
}

enum RoofType {
  flat(Bi('Toit plat', 'Flat roof')),
  shed(Bi('Un versant', 'Shed')),
  gable(Bi('Deux versants', 'Gable')),
  hip(Bi('Quatre versants', 'Hip'));

  const RoofType(this.label);
  final Bi label;
}

/// Façon de bâtir un toit en pente.
enum RoofFraming {
  rafters(
    Bi('Chevrons', 'Rafters'),
    Bi(
      'Taillés et assemblés sur place, avec solives de plafond.',
      'Cut and assembled on site, with ceiling joists.',
    ),
  ),
  trusses(
    Bi('Fermes', 'Trusses'),
    Bi(
      'Préfabriquées en usine, levées en place. Le fabricant les conçoit.',
      'Prefabricated, lifted into place. Designed by the manufacturer.',
    ),
  ),
  cathedral(
    Bi('Plafond cathédrale', 'Cathedral ceiling'),
    Bi(
      'Chevrons sans solives de plafond : la poutre de faîte doit être conçue.',
      'Rafters without ceiling joists: the ridge beam must be designed.',
    ),
  );

  const RoofFraming(this.label, this.about);
  final Bi label, about;
}

/// Dessin d'une surface extérieure.
enum Texture { laps, boards, bricks, shingles, seams, plain }

/// Revêtement générique : aucune référence à un produit.
@immutable
class SurfaceFinish {
  const SurfaceFinish(this.name, this.color, this.texture, [this.pitch = .2]);
  final Bi name;
  final int color;
  final Texture texture;

  /// Trame dessinée, en mètres. Affichage seulement.
  final double pitch;
}

const defaultCladding = 'siding';
const Map<String, SurfaceFinish> claddings = {
  'siding': SurfaceFinish(
    Bi('Déclin horizontal', 'Horizontal siding'),
    0xFFD8D2C6,
    Texture.laps,
    .15,
  ),
  'wood': SurfaceFinish(
    Bi('Bois à la verticale', 'Vertical wood'),
    0xFFA9764A,
    Texture.boards,
    .15,
  ),
  'wood_horizontal': SurfaceFinish(
    Bi('Bois à l’horizontale', 'Horizontal wood'),
    0xFF8F6A4B,
    Texture.laps,
    .14,
  ),
  'fibre_cement': SurfaceFinish(
    Bi('Fibrociment', 'Fibre cement'),
    0xFF66757F,
    Texture.laps,
    .18,
  ),
  'brick': SurfaceFinish(
    Bi('Brique', 'Brick'),
    0xFF9C5342,
    Texture.bricks,
    .08,
  ),
  'stone': SurfaceFinish(Bi('Pierre', 'Stone'), 0xFFA39C92, Texture.bricks, .2),
  'stucco': SurfaceFinish(
    Bi('Enduit (stucco)', 'Stucco'),
    0xFFEDE6D8,
    Texture.plain,
  ),
  'metal': SurfaceFinish(
    Bi('Acier à la verticale', 'Vertical steel'),
    0xFF3B4249,
    Texture.seams,
    .4,
  ),
  'concrete': SurfaceFinish(Bi('Béton', 'Concrete'), 0xFFB9BDBF, Texture.plain),
};

const defaultRoofing = 'shingle';
const Map<String, SurfaceFinish> roofings = {
  'shingle': SurfaceFinish(
    Bi('Bardeau d’asphalte', 'Asphalt shingle'),
    0xFF454A50,
    Texture.shingles,
    .15,
  ),
  'metal': SurfaceFinish(
    Bi('Tôle à joints debout', 'Standing-seam metal'),
    0xFF59646E,
    Texture.seams,
    .4,
  ),
  'cedar': SurfaceFinish(
    Bi('Bardeau de cèdre', 'Cedar shingle'),
    0xFF8E6B4D,
    Texture.shingles,
    .18,
  ),
  'tile': SurfaceFinish(Bi('Tuile', 'Tile'), 0xFFA85C3F, Texture.bricks, .25),
  'membrane': SurfaceFinish(
    Bi('Membrane', 'Membrane'),
    0xFFD9DCDD,
    Texture.plain,
  ),
};

/// Couleurs extérieures proposées.
const Map<String, Bi> exteriorColors = {
  'F4F3EF': Bi('Blanc', 'White'),
  'D8D2C6': Bi('Sable', 'Sand'),
  'B7A98C': Bi('Beige', 'Beige'),
  '66757F': Bi('Gris bleuté', 'Blue grey'),
  '3B4249': Bi('Anthracite', 'Anthracite'),
  '1F2326': Bi('Noir', 'Black'),
  '7E8F7A': Bi('Vert sauge', 'Sage green'),
  '2F4A3C': Bi('Vert sapin', 'Fir green'),
  '34506B': Bi('Bleu marine', 'Navy'),
  '7A3B2E': Bi('Rouge grange', 'Barn red'),
  '9C5342': Bi('Brique', 'Brick'),
  'A9764A': Bi('Cèdre', 'Cedar'),
};

@immutable
class RoofSpec {
  const RoofSpec({
    required this.type,
    required this.rise,
    required this.overhang,
    this.covering = defaultRoofing,
    this.color,
    this.turn = 0,
    this.framing = RoofFraming.rafters,
    this.ice = false,
    this.winter = false,
  });
  static RoofSpec standard(RoofType type) => RoofSpec(
    type: type,
    rise: rat(type == RoofType.shed ? 3 : 6),
    overhang: rat('4064/10000'),
    covering: type == RoofType.flat ? 'membrane' : defaultRoofing,
  );

  final RoofType type;

  /// Pente : élévation pour 12 de course. Choix du concepteur.
  final Rational rise;

  /// Débord horizontal en mètres.
  final Rational overhang;
  final String covering;
  final String? color;

  /// Quarts de tour du faîte ou de la pente.
  final int turn;

  final RoofFraming framing;

  /// Membrane contre la glace le long des rives basses.
  final bool ice;

  /// Travaux par temps froid : bâches sur le toit ouvert.
  final bool winter;

  /// Un toit plat n'a ni fermes ni faîte : ses solives restent.
  RoofFraming get built =>
      type == RoofType.flat ? RoofFraming.rafters : framing;

  Rational get slope => type == RoofType.flat ? Rational.zero : rise / rat(12);

  /// Surface réelle sur surface projetée.
  Rational get factor => sqrtRational(Rational.one + slope * slope);

  RoofSpec copyWith({
    RoofType? type,
    Rational? rise,
    Rational? overhang,
    String? covering,
    String? Function()? color,
    int? turn,
    RoofFraming? framing,
    bool? ice,
    bool? winter,
  }) => RoofSpec(
    type: type ?? this.type,
    rise: rise ?? this.rise,
    overhang: overhang ?? this.overhang,
    covering: covering ?? this.covering,
    color: color == null ? this.color : color(),
    turn: turn ?? this.turn,
    framing: framing ?? this.framing,
    ice: ice ?? this.ice,
    winter: winter ?? this.winter,
  );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'rise': encodeRational(rise),
    'overhang': encodeRational(overhang),
    'covering': covering,
    if (color != null) 'color': color,
    if (turn != 0) 'turn': turn,
    if (framing != RoofFraming.rafters) 'framing': framing.name,
    if (ice) 'ice': true,
    if (winter) 'winter': true,
  };
}

/// Façon de porter la maison.
enum FoundationType {
  full(
    Bi('Sous-sol', 'Basement'),
    Bi(
      'Murs de béton pleine hauteur, semelles et dalle.',
      'Full-height concrete walls, footings and slab.',
    ),
  ),
  crawl(
    Bi('Vide sanitaire', 'Crawl space'),
    Bi(
      'Murs bas sous un plancher de bois; on y passe pour les réseaux.',
      'Low walls under a wood floor; access for services.',
    ),
  ),
  frostWall(
    Bi('Mur antigel et dalle', 'Frost wall and slab'),
    Bi(
      'Murs descendus sous le gel, dalle posée sur le sol à l’intérieur.',
      'Walls below frost, slab on the ground inside them.',
    ),
  ),
  slab(
    Bi('Dalle monolithique', 'Monolithic slab'),
    Bi(
      'Dalle et bord épaissi coulés ensemble; peu profonde.',
      'Slab and thickened edge poured together; shallow.',
    ),
  ),
  piers(
    Bi('Piliers de béton', 'Concrete piers'),
    Bi(
      'Colonnes coulées dans des tubes, sur semelles.',
      'Columns poured in tubes, on pads.',
    ),
  ),
  screws(
    Bi('Pieux vissés', 'Screw piles'),
    Bi(
      'Acier vissé dans le sol : ni béton, ni excavation.',
      'Steel screwed into the ground: no concrete, no digging.',
    ),
  );

  const FoundationType(this.label, this.about);
  final Bi label, about;

  /// Plancher de béton : ni solives, ni sous-plancher à ce niveau.
  bool get onGround => this == full || this == frostWall || this == slab;
  bool get walls => this == full || this == crawl || this == frostWall;
  bool get posts => this == piers || this == screws;
}

/// Protection d'une coulée par temps froid.
enum WinterMode {
  none(Bi('Temps doux', 'Mild weather')),
  blankets(Bi('Couvertures isolantes', 'Insulated blankets')),
  shelter(Bi('Abri chauffé', 'Heated enclosure'));

  const WinterMode(this.label);
  final Bi label;
}

/// Fondation du niveau le plus bas. Toutes les dimensions sont des valeurs de
/// départ à remplacer par celles d'un plan approuvé : rien n'est dimensionné.
@immutable
class FoundationSpec {
  const FoundationSpec({
    required this.type,
    required this.exposed,
    required this.depth,
    required this.wall,
    required this.footingWidth,
    required this.footingHeight,
    required this.slab,
    required this.gravel,
    required this.floor,
    required this.spacing,
    required this.clearance,
    required this.sideSlope,
    this.frost,
    this.foam,
    this.wing,
    this.icf = false,
    this.drain = true,
    this.footingBars = 2,
    this.barSpacing,
    this.winter = WinterMode.none,
    this.days = 7,
  });

  static FoundationSpec standard(FoundationType t) => FoundationSpec(
    type: t,
    exposed: rat(switch (t) {
      FoundationType.full || FoundationType.crawl => '6096/10000',
      FoundationType.piers || FoundationType.screws => '6096/10000',
      _ => '2032/10000',
    }),
    depth: rat(t == FoundationType.slab ? '3048/10000' : '1524/1000'),
    wall: rat(t.posts ? '254/1000' : '2032/10000'),
    footingWidth: rat(switch (t) {
      FoundationType.slab => '3048/10000',
      FoundationType.piers => '6096/10000',
      _ => '508/1000',
    }),
    footingHeight: rat('2032/10000'),
    slab: rat('1016/10000'),
    gravel: rat('1524/10000'),
    floor: rat('3048/10000'),
    spacing: rat('24384/10000'),
    clearance: rat('6096/10000'),
    sideSlope: Rational.one,
    drain: t == FoundationType.full || t == FoundationType.crawl,
    barSpacing: rat('6096/10000'),
  );

  final FoundationType type;

  /// Du terrain fini au plancher fini du rez-de-chaussée.
  final Rational exposed;

  /// Du terrain fini au dessous de la semelle. Un sous-sol la déduit de sa
  /// hauteur.
  final Rational depth;

  /// Profondeur de gel donnée par la municipalité; jamais supposée.
  final Rational? frost;

  /// Épaisseur des murs, ou diamètre des piliers et pieux.
  final Rational wall;

  /// Largeur de semelle, de bord épaissi, ou côté de la base d'un pilier.
  final Rational footingWidth;
  final Rational footingHeight, slab, gravel;

  /// Épaisseur du plancher de bois posé sur la fondation.
  final Rational floor;

  /// Écart entre les piliers ou pieux.
  final Rational spacing;

  /// Isolant rigide sous la dalle et contre les murs; `null` : aucun.
  final Rational? foam;

  /// Largeur de la jupe isolante posée à plat autour; `null` : aucune.
  final Rational? wing;

  /// Murs coulés dans des coffrages isolants laissés en place.
  final bool icf;
  final bool drain;

  /// Barres filantes par semelle, et maille des murs et de la dalle.
  final int footingBars;
  final Rational? barSpacing;

  /// Espace de travail autour des semelles, et recul des parois de fouille
  /// par mètre de profondeur.
  final Rational clearance, sideSlope;
  final WinterMode winter;

  /// Jours de protection de chaque coulée.
  final int days;

  bool get isWinter =>
      winter != WinterMode.none && type != FoundationType.screws;

  FoundationSpec copyWith({
    FoundationType? type,
    Rational? exposed,
    Rational? depth,
    Rational? wall,
    Rational? footingWidth,
    Rational? footingHeight,
    Rational? slab,
    Rational? gravel,
    Rational? floor,
    Rational? spacing,
    Rational? clearance,
    Rational? sideSlope,
    Rational? Function()? frost,
    Rational? Function()? foam,
    Rational? Function()? wing,
    bool? icf,
    bool? drain,
    int? footingBars,
    Rational? Function()? barSpacing,
    WinterMode? winter,
    int? days,
  }) => FoundationSpec(
    type: type ?? this.type,
    exposed: exposed ?? this.exposed,
    depth: depth ?? this.depth,
    wall: wall ?? this.wall,
    footingWidth: footingWidth ?? this.footingWidth,
    footingHeight: footingHeight ?? this.footingHeight,
    slab: slab ?? this.slab,
    gravel: gravel ?? this.gravel,
    floor: floor ?? this.floor,
    spacing: spacing ?? this.spacing,
    clearance: clearance ?? this.clearance,
    sideSlope: sideSlope ?? this.sideSlope,
    frost: frost == null ? this.frost : frost(),
    foam: foam == null ? this.foam : foam(),
    wing: wing == null ? this.wing : wing(),
    icf: icf ?? this.icf,
    drain: drain ?? this.drain,
    footingBars: footingBars ?? this.footingBars,
    barSpacing: barSpacing == null ? this.barSpacing : barSpacing(),
    winter: winter ?? this.winter,
    days: days ?? this.days,
  );

  /// Ce qui relève du terrain et du chantier passe d'un mode à l'autre; les
  /// dimensions propres au mode repartent de ses valeurs de départ.
  FoundationSpec as(FoundationType t) => t == type
      ? this
      : standard(t).copyWith(
          frost: () => frost,
          foam: () => foam,
          winter: winter,
          days: days,
          clearance: clearance,
          sideSlope: sideSlope,
        );

  /// Dimension fautive, ou `null`.
  String? get fault {
    for (final (k, v) in [
      ('depth', depth),
      ('wall', wall),
      ('footingWidth', footingWidth),
      ('footingHeight', footingHeight),
      ('slab', slab),
      ('spacing', spacing),
      if (frost != null) ('frost', frost!),
      if (foam != null) ('foam', foam!),
      if (wing != null) ('wing', wing!),
      if (barSpacing != null) ('barSpacing', barSpacing!),
    ]) {
      if (v.signum <= 0) return k;
    }
    for (final (k, v) in [
      ('exposed', exposed),
      ('gravel', gravel),
      ('floor', floor),
      ('clearance', clearance),
      ('sideSlope', sideSlope),
    ]) {
      if (v.signum < 0) return k;
    }
    // Des valeurs minuscules feraient des milliers de pièces.
    if (spacing < rat('3/10')) return 'spacing';
    if (barSpacing != null && barSpacing! < rat('1/20')) return 'barSpacing';
    if (footingBars < 0 || footingBars > 20) return 'footingBars';
    if (days < 1 || days > 60) return 'days';
    return null;
  }

  Map<String, Object?> toJson() => {
    'type': type.name,
    for (final (k, v) in [
      ('exposed', exposed),
      ('depth', depth),
      ('wall', wall),
      ('footingWidth', footingWidth),
      ('footingHeight', footingHeight),
      ('slab', slab),
      ('gravel', gravel),
      ('floor', floor),
      ('spacing', spacing),
      ('clearance', clearance),
      ('sideSlope', sideSlope),
      ('frost', frost),
      ('foam', foam),
      ('wing', wing),
      ('barSpacing', barSpacing),
    ])
      if (v != null) k: encodeRational(v),
    if (icf) 'icf': true,
    'drain': drain,
    'footingBars': footingBars,
    if (winter != WinterMode.none) 'winter': winter.name,
    'days': days,
  };

  static FoundationSpec fromJson(Map<String, Object?> j) {
    Rational r(String k) => decodeRational(j[k]! as String);
    Rational? o(String k) => j[k] == null ? null : r(k);
    final out = FoundationSpec(
      type: FoundationType.values.byName(j['type']! as String),
      exposed: r('exposed'),
      depth: r('depth'),
      wall: r('wall'),
      footingWidth: r('footingWidth'),
      footingHeight: r('footingHeight'),
      slab: r('slab'),
      gravel: r('gravel'),
      floor: r('floor'),
      spacing: r('spacing'),
      clearance: r('clearance'),
      sideSlope: r('sideSlope'),
      frost: o('frost'),
      foam: o('foam'),
      wing: o('wing'),
      barSpacing: o('barSpacing'),
      icf: j['icf'] as bool? ?? false,
      drain: j['drain'] as bool? ?? true,
      footingBars: j['footingBars'] as int? ?? 2,
      winter: WinterMode.values.byName(j['winter'] as String? ?? 'none'),
      days: j['days'] as int? ?? 7,
    );
    if (out.fault != null) throw const FormatException('Fondation invalide');
    return out;
  }
}

/// Enveloppe d'un niveau : place dans la maison, plancher au-dessus,
/// revêtement extérieur et toit.
@immutable
class Shell {
  const Shell({
    this.role = LevelRole.storey,
    required this.floorAbove,
    this.cladding = defaultCladding,
    this.claddingColor,
    this.roof,
    this.foundation,
  });

  /// Épaisseur de plancher de départ : hypothèse modifiable, 12 po.
  static final initial = Shell(floorAbove: rat('3048/10000'));

  final LevelRole role;

  /// Du plafond de ce niveau au plancher fini du dessus, en mètres.
  final Rational floorAbove;
  final String cladding;
  final String? claddingColor;
  final RoofSpec? roof;

  /// Sert seulement au niveau le plus bas de la maison.
  final FoundationSpec? foundation;

  /// Fondation telle que bâtie : un sous-sol a ses murs pleine hauteur, et
  /// rien d'autre ne peut en avoir.
  FoundationType? get base => foundation == null
      ? null
      : role == LevelRole.basement
      ? FoundationType.full
      : foundation!.type == FoundationType.full
      ? FoundationType.crawl
      : foundation!.type;

  /// Le plancher de ce niveau est une dalle.
  bool get concreteFloor =>
      role == LevelRole.basement || (base?.onGround ?? false);

  /// Les murs extérieurs de ce niveau sont coulés, pas charpentés.
  bool get concreteWalls => base == FoundationType.full;

  Shell copyWith({
    LevelRole? role,
    Rational? floorAbove,
    String? cladding,
    String? Function()? claddingColor,
    RoofSpec? Function()? roof,
    FoundationSpec? Function()? foundation,
  }) => Shell(
    role: role ?? this.role,
    floorAbove: floorAbove ?? this.floorAbove,
    cladding: cladding ?? this.cladding,
    claddingColor: claddingColor == null ? this.claddingColor : claddingColor(),
    roof: roof == null ? this.roof : roof(),
    foundation: foundation == null ? this.foundation : foundation(),
  );

  Map<String, Object?> toJson() => {
    'role': role.name,
    'floorAbove': encodeRational(floorAbove),
    'cladding': cladding,
    if (claddingColor != null) 'claddingColor': claddingColor,
    if (roof != null) 'roof': roof!.toJson(),
    if (foundation != null) 'foundation': foundation!.toJson(),
  };

  static Shell fromJson(
    Map<String, Object?> j,
    String? Function(Object?) color,
  ) {
    final r = (j['roof'] as Map?)?.cast<String, Object?>();
    final floor = decodeRational(j['floorAbove']! as String);
    if (floor.signum < 0) throw const FormatException('Plancher invalide');
    RoofSpec? roof;
    if (r != null) {
      roof = RoofSpec(
        type: RoofType.values.byName(r['type']! as String),
        rise: decodeRational(r['rise']! as String),
        overhang: decodeRational(r['overhang']! as String),
        covering: r['covering']! as String,
        color: color(r['color']),
        turn: (r['turn'] as int? ?? 0) % 4,
        framing: RoofFraming.values.byName(
          r['framing'] as String? ?? RoofFraming.rafters.name,
        ),
        ice: r['ice'] as bool? ?? false,
        winter: r['winter'] as bool? ?? false,
      );
      if (roof.rise.signum < 0 || roof.overhang.signum < 0) {
        throw const FormatException('Toit invalide');
      }
    }
    return Shell(
      role: LevelRole.values.byName(j['role']! as String),
      floorAbove: floor,
      cladding: j['cladding']! as String,
      claddingColor: color(j['claddingColor']),
      roof: roof,
      foundation: j['foundation'] == null
          ? null
          : FoundationSpec.fromJson((j['foundation']! as Map).cast()),
    );
  }
}
