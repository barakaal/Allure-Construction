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
  }) => RoofSpec(
    type: type ?? this.type,
    rise: rise ?? this.rise,
    overhang: overhang ?? this.overhang,
    covering: covering ?? this.covering,
    color: color == null ? this.color : color(),
    turn: turn ?? this.turn,
  );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'rise': encodeRational(rise),
    'overhang': encodeRational(overhang),
    'covering': covering,
    if (color != null) 'color': color,
    if (turn != 0) 'turn': turn,
  };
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
  });

  /// Épaisseur de plancher de départ : hypothèse modifiable, 12 po.
  static final initial = Shell(floorAbove: rat('3048/10000'));

  final LevelRole role;

  /// Du plafond de ce niveau au plancher fini du dessus, en mètres.
  final Rational floorAbove;
  final String cladding;
  final String? claddingColor;
  final RoofSpec? roof;

  Shell copyWith({
    LevelRole? role,
    Rational? floorAbove,
    String? cladding,
    String? Function()? claddingColor,
    RoofSpec? Function()? roof,
  }) => Shell(
    role: role ?? this.role,
    floorAbove: floorAbove ?? this.floorAbove,
    cladding: cladding ?? this.cladding,
    claddingColor: claddingColor == null ? this.claddingColor : claddingColor(),
    roof: roof == null ? this.roof : roof(),
  );

  Map<String, Object?> toJson() => {
    'role': role.name,
    'floorAbove': encodeRational(floorAbove),
    'cladding': cladding,
    if (claddingColor != null) 'claddingColor': claddingColor,
    if (roof != null) 'roof': roof!.toJson(),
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
    );
  }
}
