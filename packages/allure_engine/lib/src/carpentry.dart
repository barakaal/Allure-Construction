import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'framing.dart';
import 'mesh.dart';
import 'roof.dart';
import 'shell.dart';
import 'text.dart';

/// Origine d'une règle citée, avec son statut.
@immutable
class RuleSource {
  const RuleSource({
    required this.jurisdiction,
    required this.edition,
    required this.effective,
    required this.reference,
    required this.status,
  });
  final Bi jurisdiction, edition, status;

  /// Date d'effet, AAAA-MM-JJ.
  final String effective, reference;

  Bi get label => Bi(
    '${jurisdiction.fr}, ${edition.fr} (en vigueur le $effective), $reference. ${status.fr}',
    '${jurisdiction.en}, ${edition.en} (in force $effective), $reference. ${status.en}',
  );
}

RuleSource _bc(String reference) => RuleSource(
  jurisdiction: const Bi('Colombie-Britannique', 'British Columbia'),
  edition: const Bi('code du bâtiment 2012', 'Building Code 2012'),
  effective: '2012-12-20',
  reference: 'div. B, $reference',
  status: const Bi(
    'Lu par extraits, non validé : suivez l’édition en vigueur chez vous.',
    'Read from excerpts, not validated: follow the edition in force locally.',
  ),
);

/// Assemblage cloué d'une pièce, tel que cité par [source].
@immutable
class Joint {
  const Joint(this.text, this.source);
  final Bi text;
  final RuleSource source;
}

final _table = _bc('tableau 9.23.3.4');

/// Assemblages bois sur bois. Une pièce absente n'a pas de règle vérifiée.
final Map<MemberKind, Joint> joints = {
  for (final k in [MemberKind.stud, MemberKind.cripple, MemberKind.extra])
    k: Joint(
      const Bi(
        'À chaque bout : 4 clous de 63 mm en biais, ou 2 clous de 82 mm en bout à travers la lisse.',
        'Each end: four 63 mm toenails, or two 82 mm nails end-nailed through the plate.',
      ),
      _table,
    ),
  MemberKind.king: Joint(
    const Bi(
      'Cloué au poteau d’appui : clous de 76 mm aux 750 mm. Le linteau est pris par 2 clous de 82 mm à chaque bout.',
      'Nailed to the jack stud: 76 mm nails at 750 mm. The header is held by two 82 mm nails at each end.',
    ),
    _table,
  ),
  MemberKind.jack: Joint(
    const Bi(
      'Cloué au montant pleine hauteur : clous de 76 mm aux 750 mm.',
      'Nailed to the king stud: 76 mm nails at 750 mm.',
    ),
    _table,
  ),
  MemberKind.header: Joint(
    const Bi(
      '2 clous de 82 mm à chaque bout, à travers le montant pleine hauteur. Il repose sur les poteaux d’appui, sans étrier.',
      'Two 82 mm nails at each end, through the king stud. It bears on the jack studs, with no hanger.',
    ),
    _table,
  ),
  MemberKind.topPlate: Joint(
    const Bi(
      'Sablières doublées : clous de 76 mm aux 600 mm. Aux coins, le chevauchement lie les murs; une plaque de métal n’est qu’une solution de rechange.',
      'Doubled top plates: 76 mm nails at 600 mm. At corners the lap ties the walls together; a metal plate is only an alternative.',
    ),
    _bc('tableau 9.23.3.4 et 9.23.11.4'),
  ),
  MemberKind.bottomPlate: Joint(
    const Bi(
      'Clous de 82 mm dans les solives : aux 400 mm sous un mur extérieur, aux 600 mm sous un mur intérieur.',
      'Nailed into the joists with 82 mm nails: at 400 mm under exterior walls, 600 mm under interior walls.',
    ),
    _table,
  ),
  MemberKind.joist: Joint(
    const Bi(
      '2 clous de 82 mm en biais à chaque appui.',
      'Two 82 mm toenails at each support.',
    ),
    _table,
  ),
  MemberKind.rafter: Joint(
    const Bi(
      '3 clous de 82 mm en biais sur la sablière. Au faîte, comptez-en autant : à vérifier dans l’édition en vigueur.',
      'Three 82 mm toenails into the top plate. Allow as many at the ridge: check the edition in force.',
    ),
    _table,
  ),
  MemberKind.trimmer: Joint(
    const Bi(
      'Solives doublées autour de la trémie. Le code admet le clouage selon le tableau ou des étriers.',
      'Doubled joists around the stair opening. The code accepts nailing per the table, or hangers.',
    ),
    _bc('9.23.9.7 et tableau 9.23.3.4'),
  ),
  MemberKind.bridging: Joint(
    const Bi(
      'Rangées à 2,1 m au plus des appuis et l’une de l’autre.',
      'Rows no more than 2.1 m from supports and from each other.',
    ),
    _bc('9.23.9.4'),
  ),
  MemberKind.anchor: Joint(
    const Bi(
      'Boulons de 12,7 mm aux 2,4 m au plus, avec écrou et rondelle, noyés d’au moins 100 mm.',
      '12.7 mm bolts at 2.4 m or less, with nut and washer, embedded at least 100 mm.',
    ),
    _bc('9.23.6.1'),
  ),
};

/// Ordre de montage. Chaque étape ajoute ses pièces aux précédentes.
const List<(Bi, Bi, Set<MemberKind>)> assemblySteps = [
  (
    Bi('Plancher', 'Floor'),
    Bi(
      'Solives et ceinture, trémie doublée, entretoises, puis sous-plancher.',
      'Joists and rim, doubled stair opening, blocking, then subfloor.',
    ),
    {
      MemberKind.joist,
      MemberKind.rimJoist,
      MemberKind.trimmer,
      MemberKind.bridging,
      MemberKind.subfloor,
    },
  ),
  (
    Bi('Escaliers', 'Stairs'),
    Bi(
      'Palier sur poteaux, planche de suspension, limons, puis contremarches et marches de bas en haut.',
      'Landing on posts, hanger board, stringers, then risers and treads from the bottom up.',
    ),
    {
      MemberKind.landingPost,
      MemberKind.landingJoist,
      MemberKind.landingDeck,
      MemberKind.stairHanger,
      MemberKind.stringer,
      MemberKind.riser,
      MemberKind.tread,
    },
  ),
  (
    Bi('Lisses', 'Bottom plates'),
    Bi(
      'Tracer les murs, puis poser la lisse basse; elle s’arrête aux portes.',
      'Lay out the walls and set the bottom plate; it stops at doors.',
    ),
    {MemberKind.bottomPlate, MemberKind.anchor},
  ),
  (
    Bi('Montants et coins', 'Studs and corners'),
    Bi(
      'Montants à l’entraxe; coins et jonctions gardent un appui pour le gypse.',
      'Studs on layout; corners and junctions keep backing for drywall.',
    ),
    {MemberKind.stud, MemberKind.extra, MemberKind.blocking},
  ),
  (
    Bi('Côtés des ouvertures', 'Opening sides'),
    Bi(
      'Montant pleine hauteur, puis poteau d’appui cloué contre lui.',
      'Full-height king stud, then the jack stud nailed against it.',
    ),
    {MemberKind.king, MemberKind.jack},
  ),
  (
    Bi('Linteaux', 'Headers'),
    Bi(
      'Le linteau et ses fourrures reposent sur les poteaux d’appui.',
      'The header and its spacers rest on the jack studs.',
    ),
    {MemberKind.header, MemberKind.spacer},
  ),
  (
    Bi('Appuis et petits montants', 'Sills and cripples'),
    Bi(
      'Appui de fenêtre, puis petits montants dessous et au-dessus du linteau.',
      'Rough sill, then cripples below it and above the header.',
    ),
    {MemberKind.sill, MemberKind.cripple},
  ),
  (
    Bi('Sablières', 'Top plates'),
    Bi(
      'La seconde sablière chevauche les coins et lie les murs, bois sur bois.',
      'The second top plate laps the corners and ties walls, wood to wood.',
    ),
    {MemberKind.topPlate},
  ),
  (
    Bi('Plafond et toit', 'Ceiling and roof'),
    Bi(
      'Chevrons à l’entraxe, faîte, arêtiers et noues, puis bordure de toit.',
      'Rafters on layout, ridge, hips and valleys, then fascia.',
    ),
    {MemberKind.rafter, MemberKind.ridge, MemberKind.fascia},
  ),
];

/// Pièces visibles à l'étape [i]; `null` à la fin du montage.
Set<MemberKind>? membersAt(int i) => i >= assemblySteps.length
    ? null
    : {for (final s in assemblySteps.take(i + 1)) ...s.$3};

typedef Beam = ({MemberKind kind, List<V3> low, List<V3> high, double length});

/// Boîte entre deux sections de quatre points dans le même ordre.
List<Face3> beamFaces(Beam b, {String? ref}) {
  Face3 f(List<V3> p) => Face3(FaceKind.member, p, ref: ref, member: b.kind);
  final (a, c) = (b.low, b.high);
  final out = [
    f([a[3], a[2], a[1], a[0]]),
    f(c),
    for (var i = 0; i < 4; i++) f([a[i], a[(i + 1) % 4], c[(i + 1) % 4], c[i]]),
  ];
  // Normales vers l'extérieur, quel que soit le sens reçu.
  final mid = [...a, ...c].reduce((x, y) => x + y) * (1 / 8);
  return (out.first.points.first - mid).dot(out.first.normal) < 0
      ? [for (final x in out) f(x.points.reversed.toList())]
      : out;
}

const _t = .0381;

/// Chevrons, faîte et bordures sous les versants de [roof]. Purement
/// illustratif : ni section, ni portée, ni contreventement.
List<Beam> roofBeams(RoofModel roof, double gap) {
  const deck = .02, depth = .139;
  final out = <Beam>[];
  final groups = <String, List<List<V3>>>{};
  final tops = [
    for (final f in roof.faces)
      if (f.finish != null && f.normal.z > f.normal.length * .1) f,
  ];
  V3 unit(V3 v) => v * (1 / v.length);
  for (final f in tops) {
    final n = unit(f.normal), k = n.dot(f.points.first);
    final key = [
      n.x, n.y, n.z, k, //
    ].map((v) => (v * 200).round()).join(',');
    (groups[key] ??= []).add(f.points);
  }
  final edges = <(V3, V3, String)>[];
  for (final MapEntry(:key, value: polys) in groups.entries) {
    for (final p in polys) {
      for (var i = 0; i < p.length; i++) {
        edges.add((p[i], p[(i + 1) % p.length], key));
      }
    }
    final p = polys.first;
    final n = unit((p[1] - p[0]).cross(p[2] - p[1]));
    final flat = n.z > .9999;
    if (roof.spec.type == RoofType.flat) continue;
    // d monte la pente, h la suit à l'horizontale.
    final d = flat ? const V3(0, 1, 0) : unit(const V3(0, 0, 1) - n * n.z);
    final h = flat ? const V3(1, 0, 0) : unit(d.cross(n));
    final base = n * n.dot(p.first);
    final across = [
      for (final q in polys)
        for (final v in q) v.dot(h),
    ];
    final lo = across.reduce(math.min) + _t / 2;
    final hi = across.reduce(math.max) - _t / 2;
    final at = [for (var c = lo; c < hi - _t; c += gap) c, hi];
    for (final c in at) {
      final spans = <(double, double)>[];
      for (final q in polys) {
        final hits = <double>[];
        for (var i = 0; i < q.length; i++) {
          final a = q[i], b = q[(i + 1) % q.length];
          final x = a.dot(h) - c, y = b.dot(h) - c;
          if ((x > 0) == (y > 0)) continue;
          hits.add((a + (b - a) * (x / (x - y))).dot(d));
        }
        hits.sort();
        for (var i = 0; i + 1 < hits.length; i += 2) {
          spans.add((hits[i], hits[i + 1]));
        }
      }
      spans.sort((a, b) => a.$1.compareTo(b.$1));
      final joined = <(double, double)>[];
      for (final s in spans) {
        if (joined.isNotEmpty && s.$1 <= joined.last.$2 + 1e-4) {
          joined.last = (joined.last.$1, math.max(joined.last.$2, s.$2));
        } else {
          joined.add(s);
        }
      }
      for (final (a, b) in joined) {
        // Retrait pour laisser la place au faîte et à la bordure.
        final s0 = a + _t, s1 = b - _t / 2;
        if (s1 - s0 < .15) continue;
        List<V3> cut(double s) {
          final o = base + h * c + d * s - const V3(0, 0, deck);
          final down = V3(0, 0, -depth / n.z);
          final side = h * (_t / 2);
          return [o - side, o + side, o + side + down, o - side + down];
        }

        out.add((
          kind: MemberKind.rafter,
          low: cut(s0),
          high: cut(s1),
          length: s1 - s0,
        ));
      }
    }
  }

  // Arêtes : partagées par deux versants, elles portent un faîte, un arêtier
  // ou une noue; seules et de niveau, une bordure.
  final done = <String>{};
  void board(MemberKind k, V3 a, V3 b, double inward) {
    final u = b - a, flat = math.sqrt(u.x * u.x + u.y * u.y);
    if (flat < .15) return;
    final ends =
        [a, b]
            .map((v) => (v * 100))
            .map((v) => '${v.x.round()},${v.y.round()},${v.z.round()}')
            .toList()
          ..sort();
    if (!done.add(ends.join(' '))) return;
    final side = V3(-u.y / flat, u.x / flat, 0);
    List<V3> cut(V3 at) {
      final o = at - const V3(0, 0, deck);
      const down = V3(0, 0, -.16);
      final (p, q) = inward == 0
          ? (side * (-_t / 2), side * (_t / 2))
          : (const V3(0, 0, 0), side * _t);
      return [o + p, o + q, o + q + down, o + p + down];
    }

    out.add((kind: k, low: cut(a), high: cut(b), length: u.length));
  }

  for (final (a, b, g) in edges) {
    final len = (b - a).length;
    if (len < .05) continue;
    final u = (b - a) * (1 / len);
    final free = [(0.0, len)];
    for (final (c, e, k) in edges) {
      if (identical(a, c) && identical(b, e)) continue;
      final (x, y) = ((c - a).dot(u), (e - a).dot(u));
      if ((c - a - u * x).length > .004 || (e - a - u * y).length > .004) {
        continue;
      }
      final (s0, s1) = (
        math.max(0.0, math.min(x, y)),
        math.min(len, math.max(x, y)),
      );
      if (s1 - s0 < .02) continue;
      if (k != g) board(MemberKind.ridge, a + u * s0, a + u * s1, 0);
      for (var i = free.length - 1; i >= 0; i--) {
        final (p, q) = free[i];
        if (s1 <= p || s0 >= q) continue;
        free.replaceRange(i, i + 1, [
          if (s0 - p > .02) (p, s0),
          if (q - s1 > .02) (s1, q),
        ]);
      }
    }
    if ((b.z - a.z).abs() > .01) continue;
    // Contour antihoraire : l'intérieur du versant est à gauche.
    for (final (p, q) in free) {
      board(MemberKind.fascia, a + u * p, a + u * q, 1);
    }
  }
  return out;
}
