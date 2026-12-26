import 'package:rational/rational.dart';

import 'calculator.dart';
import 'cutting.dart';
import 'estimate.dart';
import 'framing.dart';
import 'quantity.dart';
import 'text.dart';

const framingSections = {
  '2x4': Bi('2x4 (réel 1 1/2 × 3 1/2 po)', '2x4 (actual 1 1/2 × 3 1/2 in)'),
  '2x6': Bi('2x6 (réel 1 1/2 × 5 1/2 po)', '2x6 (actual 1 1/2 × 5 1/2 in)'),
  '2x8': Bi('2x8 (réel 1 1/2 × 7 1/4 po)', '2x8 (actual 1 1/2 × 7 1/4 in)'),
};

/// Épaisseur réelle commune aux sections ci-dessus.
final Quantity studThickness = Quantity.of('3/2', Unit.inch);

/// Paramètres communs au calcul rapide et au calcul depuis un plan.
final List<ParamSpec> framingCommonParams = [
  const ParamSpec.choice(
    'section',
    Bi('Section des montants', 'Stud section'),
    choices: framingSections,
    fallback: '2x4',
  ),
  lengthParam(
    'spacing',
    'Entraxe',
    'Spacing (on centre)',
    fallback: ('16', Unit.inch),
    imperial: Unit.inch,
    metric: Unit.millimetre,
    source: ParamSource.hypothesis,
  ),
  const ParamSpec.count(
    'topPlates',
    Bi('Sablières', 'Top plates'),
    fallback: 2,
    source: ParamSource.hypothesis,
  ),
  const ParamSpec.count(
    'jacks',
    Bi('Jambages par côté d’ouverture', 'Jack studs per opening side'),
    fallback: 1,
    allowZero: true,
    source: ParamSource.approvedPlan,
  ),
  const ParamSpec.count(
    'headerPlies',
    Bi('Plis de linteau', 'Header plies'),
    fallback: 2,
    allowZero: true,
    source: ParamSource.approvedPlan,
  ),
  lengthParam(
    'headerDepth',
    'Hauteur réelle du linteau',
    'Actual header depth',
    imperial: Unit.inch,
    metric: Unit.millimetre,
    optional: true,
    source: ParamSource.approvedPlan,
  ),
  const ParamSpec.count(
    'blockingRows',
    Bi('Rangées d’entretoises', 'Blocking rows'),
    fallback: 0,
    allowZero: true,
    source: ParamSource.hypothesis,
  ),
  const ParamSpec.count(
    'studsPerCorner',
    Bi(
      'Montants ajoutés par coin ou intersection',
      'Extra studs per corner or intersection',
    ),
    fallback: 1,
    allowZero: true,
    source: ParamSource.hypothesis,
  ),
  lengthParam(
    'studStock',
    'Longueur commerciale des montants',
    'Stud stock length',
    fallback: ('8', Unit.foot),
    source: ParamSource.manufacturer,
  ),
  lengthParam(
    'plateStock',
    'Longueur commerciale des lisses',
    'Plate stock length',
    fallback: ('12', Unit.foot),
    source: ParamSource.manufacturer,
  ),
  const ParamSpec.flag('loadBearing', Bi('Mur porteur', 'Load-bearing wall')),
  wasteParam(5),
];

/// Regroupe l'ossature d'un ou plusieurs murs en lignes d'achat.
Computed framingLines(
  List<WallFraming> walls,
  int cornerStuds,
  Quantity studLength,
  Params p,
) {
  final section = p.choice('section');
  final vertical = [
    for (final w in walls) ...w.pieces(verticalKinds),
    for (var i = 0; i < cornerStuds; i++) studLength,
  ];
  final blocking = [
    for (final w in walls) ...w.pieces({MemberKind.blocking}),
  ];
  final runs = [
    for (final w in walls)
      ...w.pieces({
        MemberKind.bottomPlate,
        MemberKind.topPlate,
        MemberKind.sill,
      }),
  ];
  final headers = [
    for (final w in walls) ...w.pieces({MemberKind.header}),
  ];
  int n(MemberKind k) => walls.fold(0, (s, w) => s + w.count(k));

  final seen = <Bi>{};
  return Computed(
    [
      EstimateLine.fromCuts(
        materialId: 'framing.$section.studs',
        label: Bi(
          'Montants et entretoises $section',
          '$section studs and blocking',
        ),
        pieces: [...vertical, ...blocking],
        stock: p.q('studStock'),
        kerf: defaultKerf,
        extra: p.pct('waste'),
        formula: Bi(
          '${n(MemberKind.stud)} courants + ${n(MemberKind.king)} poteaux + ${n(MemberKind.jack)} jambages + ${n(MemberKind.cripple)} nains + $cornerStuds aux coins + ${blocking.length} entretoises',
          '${n(MemberKind.stud)} common + ${n(MemberKind.king)} king + ${n(MemberKind.jack)} jack + ${n(MemberKind.cripple)} cripple + $cornerStuds at corners + ${blocking.length} blocks',
        ),
        assumptions: const [
          Bi(
            'Chaque montant est positionné selon l’entraxe; dimensions réelles, pas nominales.',
            'Every stud is positioned from the spacing; actual, not nominal, dimensions.',
          ),
        ],
      ),
      EstimateLine.fromCuts(
        materialId: 'framing.$section.plates',
        label: Bi(
          'Lisses, sablières et appuis $section',
          '$section plates and sills',
        ),
        pieces: [for (final r in runs) ...splitRun(r, p.q('plateStock'))],
        stock: p.q('plateStock'),
        kerf: defaultKerf,
        extra: p.pct('waste'),
        formula: const Bi(
          'lisse basse interrompue aux portes + sablières + appuis de fenêtres',
          'bottom plate broken at doors + top plates + window sills',
        ),
      ),
      if (headers.isNotEmpty)
        EstimateLine.compute(
          materialId: 'framing.header',
          label: const Bi(
            'Linteaux (section selon plan)',
            'Headers (size per plan)',
          ),
          net: headers.fold(Quantity.zero(Dimension.linear), (s, h) => s + h),
          waste: Rational.zero,
          formula: const Bi(
            '(largeur + jambages) × plis, par ouverture',
            '(width + jack studs) × plies, per opening',
          ),
          assumptions: [
            const Bi(
              'Longueur seulement : la section du linteau n’est pas dimensionnée.',
              'Length only: the header section is not sized.',
            ),
            if (p.maybe('headerDepth') == null)
              const Bi(
                'Hauteur du linteau inconnue : montants nains supérieurs surestimés d’autant.',
                'Unknown header depth: upper cripples are overestimated accordingly.',
              ),
          ],
        ),
    ],
    warnings: [
      for (final w in walls)
        for (final m in w.warnings)
          if (seen.add(m)) m,
      if (p.flag('loadBearing'))
        const Bi(
          'Mur porteur : section, entraxe, linteaux et appuis doivent provenir d’un plan validé.',
          'Load-bearing wall: section, spacing, headers and bearing must come from an approved plan.',
        ),
    ],
  );
}

/// Applique les paramètres communs à un mur donné.
WallFraming frameWallWith(
  Params p, {
  required Quantity length,
  required Quantity height,
  List<FramingOpening> openings = const [],
}) => frameWall(
  FramingSpec(
    length: length,
    height: height,
    spacing: p.q('spacing'),
    memberThickness: studThickness,
    topPlates: p.count('topPlates'),
    jacksPerSide: p.count('jacks'),
    headerPlies: p.count('headerPlies'),
    headerDepth: p.maybe('headerDepth'),
    blockingRows: p.count('blockingRows'),
    openings: openings,
  ),
);

Quantity studLengthFor(Params p, Quantity height) =>
    height - studThickness.scale(p.count('topPlates') + 1);

Computed quickFraming(Params p) {
  final length = p.q('length'), height = p.q('height');
  final doors = p.count('doors'), windows = p.count('windows');
  final widths = [
    for (var i = 0; i < doors; i++)
      (p.q('doorWidth'), p.q('doorHeight'), Quantity.zero(Dimension.linear)),
    for (var i = 0; i < windows; i++)
      (p.q('windowWidth'), p.q('windowHeight'), p.q('windowSill')),
  ];
  final total = widths.fold(
    Quantity.zero(Dimension.linear),
    (s, o) => s + o.$1,
  );
  if (total >= length) {
    throw const EngineException(
      'openings_exceed_wall',
      Bi(
        'Les ouvertures dépassent la longueur du mur.',
        'Openings exceed the wall length.',
      ),
      field: 'length',
    );
  }
  final gap = (length - total).scale(Rational.fromInt(1, widths.length + 1));
  var x = gap;
  final openings = <FramingOpening>[];
  for (final (w, h, s) in widths) {
    openings.add(FramingOpening(offset: x, width: w, height: h, sill: s));
    x = x + w + gap;
  }
  final c = framingLines(
    [frameWallWith(p, length: length, height: height, openings: openings)],
    p.count('corners') * p.count('studsPerCorner'),
    studLengthFor(p, height),
    p,
  );
  return Computed(
    c.lines,
    warnings: [
      ...c.warnings,
      if (openings.isNotEmpty)
        const Bi(
          'Ouvertures réparties uniformément; utilisez un plan pour leur position réelle.',
          'Openings are evenly spread; use a plan for their real positions.',
        ),
    ],
  );
}
