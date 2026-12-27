import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

enum MemberKind {
  stud,
  king,
  jack,
  cripple,
  extra,
  bottomPlate,
  topPlate,
  header,
  sill,
  blocking,

  // Vue structure seulement : jamais comptés dans les matériaux.
  joist,
  rimJoist,
  trimmer,
  bridging,
  stringer,
  tread,
  riser,
  stairHanger,
  landingJoist,
  landingPost,
  landingDeck,
  subfloor,
  spacer,
  rafter,
  ridge,
  fascia,
  trussChord,
  trussTie,
  trussWeb,
  excavation,
  footing,
  foundationWall,
  pier,
  screwPile,
  concreteSlab,
  rebar,
  gravel,
  rigidFoam,
  drainTile,
  blanket,
  nail,
  anchor,
  deviceBox,
  cable,
  pipeCold,
  pipeHot,
  drain,
  duct,
  ductReturn,
  exhaust,
  refrigerant,
  hydronic,
}

/// Pièce positionnée dans le repère du mur (s le long du mur, z vertical).
@immutable
class FramingMember {
  const FramingMember(
    this.kind,
    this.s0,
    this.s1,
    this.z0,
    this.z1, {
    this.plies = 1,
  });
  final MemberKind kind;
  final Rational s0, s1, z0, z1;

  /// Pièces identiques superposées dans l'épaisseur du mur.
  final int plies;

  bool get vertical => switch (kind) {
    MemberKind.stud ||
    MemberKind.king ||
    MemberKind.jack ||
    MemberKind.cripple ||
    MemberKind.extra => true,
    _ => false,
  };

  /// Longueur de coupe.
  Quantity get length =>
      Quantity(vertical ? z1 - z0 : s1 - s0, Dimension.linear);
}

@immutable
class FramingOpening {
  const FramingOpening({
    required this.offset,
    required this.width,
    required this.height,
    required this.sill,
  });
  final Quantity offset, width, height, sill;
}

/// Entrées d'ossature d'un mur; toutes les sections sont des dimensions
/// réelles (un 2x4 nominal mesure 1 1/2 × 3 1/2 po).
@immutable
class FramingSpec {
  const FramingSpec({
    required this.length,
    required this.height,
    required this.spacing,
    required this.memberThickness,
    this.topPlates = 2,
    this.jacksPerSide = 1,
    this.headerPlies = 2,
    this.headerDepth,
    this.blockingRows = 0,
    this.extraStuds = 0,
    this.openings = const [],
  });
  final Quantity length, height, spacing, memberThickness;
  final int topPlates, jacksPerSide, headerPlies, blockingRows, extraStuds;

  /// Hauteur réelle du linteau, à lire sur un plan validé.
  final Quantity? headerDepth;
  final List<FramingOpening> openings;
}

class WallFraming {
  const WallFraming(this.members, this.warnings);
  final List<FramingMember> members;
  final List<Bi> warnings;

  /// Pièces à couper pour les [kinds] demandés.
  List<Quantity> pieces(Set<MemberKind> kinds) => [
    for (final m in members)
      if (kinds.contains(m.kind))
        for (var i = 0; i < m.plies; i++) m.length,
  ];

  int count(MemberKind k) =>
      members.where((m) => m.kind == k).fold(0, (s, m) => s + m.plies);
}

const verticalKinds = {
  MemberKind.stud,
  MemberKind.king,
  MemberKind.jack,
  MemberKind.cripple,
  MemberKind.extra,
};

EngineException _err(String code, String fr, String en) =>
    EngineException(code, Bi(fr, en));

/// Positionne explicitement chaque pièce d'un mur.
///
/// Montants courants : premier bord à 0, axes aux multiples de l'entraxe,
/// dernier bord à L. Ils sont retirés de la zone jambages + poteaux de
/// chaque ouverture, puis prolongés en montants nains selon la même trame.
WallFraming frameWall(FramingSpec w) {
  final len = w.length.si, b = w.memberThickness.si, sp = w.spacing.si;
  final h = w.height.si;
  final zTop = h - b * rat(w.topPlates);
  if (b.signum <= 0 || len < b * rat(2)) {
    throw _err('wall_too_short', 'Mur trop court.', 'Wall is too short.');
  }
  if (sp <= b) {
    throw _err(
      'invalid_spacing',
      'L’entraxe doit dépasser l’épaisseur des montants.',
      'Spacing must exceed the stud thickness.',
    );
  }
  if (zTop <= b) {
    throw _err('wall_too_low', 'Mur trop bas.', 'Wall is too low.');
  }
  if (len / sp > rat(5000)) {
    throw _err('out_of_range', 'Mur trop long.', 'Wall is too long.');
  }
  final warnings = <Bi>[];
  final half = b / rat(2);
  final openings = [...w.openings]
    ..sort((x, y) => x.offset.compareTo(y.offset));

  // Axes des montants courants.
  final centres = <Rational>[half];
  for (var x = sp; x + half <= len - b; x += sp) {
    if (x - half >= b) centres.add(x);
  }
  // Dernier montant : si l'écart restant dépasse l'entraxe, le montant courant
  // qui l'aurait chevauché est décalé contre lui.
  if (len - half - centres.last > sp) centres.add(len - half - b);
  centres.add(len - half);

  final members = <FramingMember>[
    for (var i = 0; i < w.topPlates; i++)
      FramingMember(
        MemberKind.topPlate,
        Rational.zero,
        len,
        zTop + b * rat(i),
        zTop + b * rat(i + 1),
      ),
  ];

  // Zones occupées par les poteaux, jambages et vides.
  final zones = <(Rational, Rational)>[];
  final sides = b * rat(w.jacksPerSide + 1);
  Rational? previousEnd;
  var plateStart = Rational.zero;
  for (final o in openings) {
    final a = o.offset.si, e = a + o.width.si;
    final z0 = o.sill.si, z1 = z0 + o.height.si;
    if (a.signum < 0 ||
        e > len ||
        o.width.si.signum <= 0 ||
        o.height.si.signum <= 0 ||
        z0.signum < 0) {
      throw _err(
        'opening_outside_wall',
        'Une ouverture sort du mur.',
        'An opening lies outside the wall.',
      );
    }
    if (z1 > zTop) {
      throw _err(
        'opening_too_high',
        'Une ouverture atteint la sablière.',
        'An opening reaches the top plate.',
      );
    }
    if (previousEnd != null && a < previousEnd) {
      throw _err(
        'openings_overlap',
        'Des ouvertures se chevauchent.',
        'Openings overlap.',
      );
    }
    if (a - sides <
            (previousEnd == null ? Rational.zero : previousEnd + sides) ||
        e + sides > len) {
      warnings.add(
        const Bi(
          'Ouverture trop près d’une extrémité ou d’une autre ouverture : poteaux et jambages à vérifier.',
          'Opening too close to an end or another opening: check king and jack studs.',
        ),
      );
    }
    previousEnd = e;
    zones.add((a - sides, e + sides));

    // Poteaux (pleine hauteur) et jambages (sous linteau), de chaque côté.
    for (final left in [true, false]) {
      Rational at(int i) => left ? a - b * rat(i + 1) : e + b * rat(i);
      for (var i = 0; i < w.jacksPerSide; i++) {
        members.add(FramingMember(MemberKind.jack, at(i), at(i) + b, b, z1));
      }
      final k = at(w.jacksPerSide);
      members.add(FramingMember(MemberKind.king, k, k + b, b, zTop));
    }
    final depth = w.headerDepth?.si;
    var headerTop = z1;
    if (w.headerPlies > 0) {
      headerTop = z1 + (depth ?? Rational.zero);
      if (headerTop > zTop) {
        throw _err(
          'header_too_deep',
          'Le linteau ne tient pas sous la sablière.',
          'The header does not fit under the top plate.',
        );
      }
      members.add(
        FramingMember(
          MemberKind.header,
          a - b * rat(w.jacksPerSide),
          e + b * rat(w.jacksPerSide),
          z1,
          headerTop,
          plies: w.headerPlies,
        ),
      );
    }
    final hasSill = z0 > b * rat(2);
    if (hasSill) {
      members.add(FramingMember(MemberKind.sill, a, e, z0 - b, z0));
    } else if (z0.signum > 0) {
      warnings.add(
        const Bi(
          'Allège trop basse pour un appui et des montants nains : à détailler.',
          'Sill too low for a sill plate and cripples: needs detailing.',
        ),
      );
    }
    // Petits montants : un à chaque bout, contre le poteau, puis la trame.
    void cripples(Rational lo, Rational hi, Rational from, Rational to) {
      final ends = hi - lo >= b * rat(2);
      final free0 = ends ? lo + b : lo, free1 = ends ? hi - b : hi;
      for (final s in [
        if (ends) lo,
        for (final c in centres)
          if (c - half >= free0 && c + half <= free1) c - half,
        if (ends) hi - b,
      ]) {
        members.add(FramingMember(MemberKind.cripple, s, s + b, from, to));
      }
    }

    if (headerTop < zTop) {
      final over = w.headerPlies > 0 ? b * rat(w.jacksPerSide) : Rational.zero;
      cripples(a - over, e + over, headerTop, zTop);
    }
    if (hasSill) cripples(a, e, b, z0 - b);
    // Une porte interrompt la lisse basse.
    if (z0.signum == 0) {
      if (a > plateStart) {
        members.add(
          FramingMember(
            MemberKind.bottomPlate,
            plateStart,
            a,
            Rational.zero,
            b,
          ),
        );
      }
      plateStart = e;
    }
  }
  if (len > plateStart) {
    members.add(
      FramingMember(MemberKind.bottomPlate, plateStart, len, Rational.zero, b),
    );
  }

  for (final c in centres) {
    if (zones.any((z) => c + half > z.$1 && c - half < z.$2)) continue;
    members.add(FramingMember(MemberKind.stud, c - half, c + half, b, zTop));
  }
  for (var i = 0; i < w.extraStuds; i++) {
    // Position indicative : contre l'extrémité, à détailler au plan.
    members.add(FramingMember(MemberKind.extra, Rational.zero, b, b, zTop));
  }
  for (var r = 1; r <= w.blockingRows; r++) {
    final z = b + (zTop - b) * Rational.fromInt(r, w.blockingRows + 1);
    // Entretoises entre pièces verticales, hors ouvertures.
    final verticals =
        members
            .where(
              (m) => verticalKinds.contains(m.kind) && m.z0 <= z && m.z1 >= z,
            )
            .toList()
          ..sort((x, y) => x.s0.compareTo(y.s0));
    Rational? end;
    for (final m in [...verticals]) {
      final from = end;
      if (from != null && m.s0 > from) {
        final open = openings.any(
          (o) =>
              from < o.offset.si + o.width.si &&
              m.s0 > o.offset.si &&
              z >= o.sill.si &&
              z <= o.sill.si + o.height.si,
        );
        if (!open) {
          members.add(
            FramingMember(MemberKind.blocking, from, m.s0, z - half, z + half),
          );
        }
      }
      if (end == null || m.s1 > end) end = m.s1;
    }
  }
  return WallFraming(List.unmodifiable(members), warnings);
}
