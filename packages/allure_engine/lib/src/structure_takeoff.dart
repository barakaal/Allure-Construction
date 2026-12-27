import 'package:rational/rational.dart';

import 'calculator.dart';
import 'cutting.dart';
import 'estimate.dart';
import 'carpentry.dart';
import 'foundation_takeoff.dart';
import 'framing.dart';
import 'framing_estimate.dart';
import 'geometry.dart';
import 'networks.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'stair_framing.dart';
import 'structure.dart';
import 'text.dart';

const _joists = {
  '2x8': Bi('2x8 (réel 1 1/2 × 7 1/4 po)', '2x8 (actual 1 1/2 × 7 1/4 in)'),
  '2x10': Bi('2x10 (réel 1 1/2 × 9 1/4 po)', '2x10 (actual 1 1/2 × 9 1/4 in)'),
  '2x12': Bi(
    '2x12 (réel 1 1/2 × 11 1/4 po)',
    '2x12 (actual 1 1/2 × 11 1/4 in)',
  ),
};
const _rafters = {
  '2x6': Bi('2x6 (réel 1 1/2 × 5 1/2 po)', '2x6 (actual 1 1/2 × 5 1/2 in)'),
  ..._joists,
};

ParamSpec _section(Map<String, Bi> choices, String fallback) =>
    ParamSpec.choice(
      'section',
      const Bi('Section, selon plan approuvé', 'Section, per approved plan'),
      choices: choices,
      fallback: fallback,
    );

ParamSpec _spacing([String key = 'spacing', String? fr, String? en]) =>
    lengthParam(
      key,
      fr ?? 'Entraxe',
      en ?? 'Spacing (on centre)',
      fallback: const ('16', Unit.inch),
      imperial: Unit.inch,
      metric: Unit.millimetre,
      source: ParamSource.hypothesis,
    );

final _stock = lengthParam(
  'stock',
  'Longueur commerciale',
  'Stock length',
  fallback: const ('16', Unit.foot),
  source: ParamSource.manufacturer,
);

ParamSpec _nailStep(String key, String fr, String en, String mm) => lengthParam(
  key,
  fr,
  en,
  fallback: (mm, Unit.millimetre),
  imperial: Unit.inch,
  metric: Unit.millimetre,
  source: ParamSource.hypothesis,
);

const _nothing = EngineException(
  'nothing_to_compute',
  Bi('Aucune pièce de charpente à compter.', 'No framing member to count.'),
);

Calculator _calc(String id, Bi name, List<ParamSpec> params) => Calculator(
  id: id,
  name: name,
  family: Family.framing,
  params: params,
  status: ResultStatus.nonCertified,
  compute: (_) => throw _nothing,
);

/// Charpente comptée sur les pièces mêmes de la vue structure.
final Map<String, Calculator> structureCalculators = {
  for (final c in [
    _calc(
      'floor_framing',
      const Bi('Solives et sous-plancher', 'Joists and subfloor'),
      [_section(_joists, '2x10'), _spacing(), _stock, wasteParam(5)],
    ),
    _calc(
      'roof_framing',
      const Bi('Chevrons et charpente du toit', 'Rafters and roof framing'),
      [_section(_rafters, '2x6'), _spacing(), _stock, wasteParam(5)],
    ),
    _calc(
      'stair_framing',
      const Bi('Escaliers de charpente', 'Framed stairs'),
      [
        _stock,
        lengthParam(
          'boards',
          'Longueur des planches de marche et des poteaux',
          'Tread board and post length',
          fallback: const ('8', Unit.foot),
          source: ParamSource.manufacturer,
        ),
        const ParamSpec.count(
          'perTread',
          Bi(
            'Clous par marche et par contremarche, à chaque limon',
            'Nails per tread and per riser, at each stringer',
          ),
          fallback: 2,
          source: ParamSource.hypothesis,
        ),
        const ParamSpec.count(
          'perEnd',
          Bi('Clous au haut de chaque limon', 'Nails at each stringer top'),
          fallback: 4,
          source: ParamSource.hypothesis,
        ),
        wasteParam(10),
      ],
    ),
    _calc('nails', const Bi('Clous de charpente', 'Framing nails'), [
      _spacing(),
      _nailStep(
        'panelEdge',
        'Sous-plancher : clous aux bouts de panneau',
        'Subfloor: nails at panel ends',
        '150',
      ),
      _nailStep(
        'panelField',
        'Sous-plancher : clous sur les autres solives',
        'Subfloor: nails on other joists',
        '300',
      ),
      const ParamSpec.count(
        'perRafter',
        Bi('Clous par chevron, deux bouts', 'Nails per rafter, both ends'),
        fallback: 6,
        source: ParamSource.hypothesis,
      ),
      wasteParam(10),
    ]),
  ])
    c.id: c,
  ...groundCalculators,
};

/// Pièces dont le plancher est en bois : ni sous-sol, ni dalle de béton.
Iterable<Room> woodFloors(Plan plan, Iterable<Room> rooms) =>
    plan.shell.concreteFloor
    ? const []
    : rooms.where((r) => r.floor != 'concrete');

bool _in(Plan plan, Room r, Pt p) =>
    locate(p, plan.axisPolygon(r)) != Side.outside;

/// Pièces que l'étage suivant ne couvre pas : leur plafond est sous le toit.
Iterable<Room> _open(Plan plan, List<Room> rooms, Storeys? within) {
  final up = within == null || within.at + 1 >= within.house.levels.length
      ? null
      : within.house.levels[within.at + 1].plan;
  if (up == null) return rooms;
  return [
    for (final r in rooms)
      if (!up.rooms.values.any(
        (o) => _in(up, o, interiorPoint(plan.axisPolygon(r))),
      ))
        r,
  ];
}

StructureModel _model(
  Plan plan,
  Quantity spacing,
  Set<StructureLayer> layers,
  Iterable<Room> rooms,
  Storeys? within,
) => structureModel(
  plan,
  Params.validate(framingCommonParams, {'spacing': spacing}),
  layers: layers,
  holes: within?.house.wells(within.at) ?? const [],
  onFoundation: (within?.at ?? 0) <= 0,
  roof: () => _roof(plan, within),
  rooms: {for (final r in rooms) r.id},
);

RoofModel? _roof(Plan plan, Storeys? within) =>
    within == null ? roofModel(plan) : within.house.roof(within.at);

/// Quantités de [id] pour les pièces choisies.
Computed structureTakeoff(
  String id,
  Plan plan,
  List<Room> rooms,
  Params p, {
  Storeys? within,
}) => switch (id) {
  _ when groundCalculators.containsKey(id) => groundTakeoff(
    id,
    plan,
    p,
    within: within,
  ),
  'floor_framing' => _floor(plan, rooms, p, within),
  'stair_framing' => _stairs(plan, rooms, p, within),
  'roof_framing' => _roofing(plan, rooms, p, within),
  _ => _nails(plan, rooms, p, within),
};

/// Pièces découpées dans la longueur commerciale; [long] signale celles qui
/// la dépassent.
List<Quantity> _pieces(
  StructureModel m,
  Set<MemberKind> kinds,
  Quantity stock,
  void Function() long,
) => [
  for (final x in m.parts.values)
    if (kinds.contains(x.kind) && x.length != null)
      if (x.length! > stock) ...[
        ...() {
          long();
          return splitRun(x.length!, stock);
        }(),
      ] else
        x.length!,
];

const _tooLong = Bi(
  'Des pièces dépassent la longueur commerciale : elles sont comptées en morceaux, à joindre sur un appui, ou à commander plus longues.',
  'Some members exceed the stock length: they are counted in parts, to be joined over a support, or ordered longer.',
);
const _asDrawn = Bi(
  'Pièces comptées une à une, telles que dessinées dans la vue structure; section et portée non calculées.',
  'Members counted one by one, as drawn in the structure view; size and span not calculated.',
);

Computed _floor(Plan plan, List<Room> rooms, Params p, Storeys? within) {
  final wood = woodFloors(plan, rooms).toList();
  if (wood.isEmpty) throw _nothing;
  final m = _model(plan, p.q('spacing'), {StructureLayer.floor}, wood, within);
  final section = p.choice('section'), stock = p.q('stock');
  var long = false;
  int n(MemberKind k) => m.count(k);
  final pieces = _pieces(
    m,
    const {
      MemberKind.joist,
      MemberKind.rimJoist,
      MemberKind.trimmer,
      MemberKind.bridging,
    },
    stock,
    () => long = true,
  );
  return Computed(
    [
      if (pieces.isNotEmpty)
        EstimateLine.fromCuts(
          materialId: 'framing.joist.$section',
          label: Bi('Solives de plancher $section', '$section floor joists'),
          pieces: pieces,
          stock: stock,
          kerf: defaultKerf,
          extra: p.pct('waste'),
          formula: Bi(
            '${n(MemberKind.joist)} solives + ${n(MemberKind.rimJoist)} rives + ${n(MemberKind.trimmer)} autour des trémies + ${n(MemberKind.bridging)} entretoises',
            '${n(MemberKind.joist)} joists + ${n(MemberKind.rimJoist)} rims + ${n(MemberKind.trimmer)} around openings + ${n(MemberKind.bridging)} blocks',
          ),
          assumptions: const [_asDrawn],
        ),
      EstimateLine.compute(
        materialId: 'framing.subfloor',
        label: const Bi('Panneaux de sous-plancher', 'Subfloor panels'),
        net: _floorArea(plan, wood, within),
        waste: p.pct('waste'),
        packageSize: _panel,
        packageLabel: const Bi('panneau', 'panel'),
        formula: const Bi(
          'surface aux axes des murs − trémies, + pertes, en panneaux de 4 × 8 pi',
          'area to wall axes − openings, + waste, in 4 × 8 ft panels',
        ),
        assumptions: const [
          Bi(
            'Épaisseur du panneau à choisir selon l’entraxe et le plan.',
            'Panel thickness to be chosen from the spacing and plan.',
          ),
        ],
      ),
    ],
    warnings: [
      ...m.warnings,
      if (long) _tooLong,
      const Bi(
        'Poutres, colonnes et ancrages au mur de fondation non comptés.',
        'Beams, posts and foundation anchors not counted.',
      ),
    ],
  );
}

Computed _stairs(Plan plan, List<Room> rooms, Params p, Storeys? within) {
  final built = [
    for (final i in plan.itemsOf(rooms))
      if (isFramedStairs(i) && stringerThroat(i) > 0) i,
  ];
  final m = _model(
    plan,
    Quantity.of('16', Unit.inch),
    {StructureLayer.stairs},
    rooms,
    within,
  );
  if (built.isEmpty) {
    if (m.warnings.isEmpty) throw _nothing;
    throw EngineException('stairs_too_steep', m.warnings.first);
  }
  var long = false;
  int n(MemberKind k) => m.count(k);
  EstimateLine? line(
    String id,
    Bi label,
    MemberKind kind,
    String stock,
    Bi formula,
  ) {
    final pieces = _pieces(m, {kind}, p.q(stock), () => long = true);
    return pieces.isEmpty
        ? null
        : EstimateLine.fromCuts(
            materialId: id,
            label: label,
            pieces: pieces,
            stock: p.q(stock),
            kerf: defaultKerf,
            extra: p.pct('waste'),
            formula: formula,
            assumptions: const [_asDrawn],
          );
  }

  // Croisements d'une marche et d'un limon.
  final crossings = built.fold(
    0,
    (s, i) =>
        s + i.stringers! * stairFlights(i).$1.fold(0, (s, f) => s + f.treads),
  );
  final each = p.count('perTread'), end = p.count('perEnd');
  return Computed(
    [
      ?line(
        'framing.stringer.2x12',
        const Bi(
          'Limons 2x12 (réel 1 1/2 × 11 1/4 po)',
          '2x12 stringers (actual 1 1/2 × 11 1/4 in)',
        ),
        MemberKind.stringer,
        'stock',
        Bi(
          '${n(MemberKind.stringer)} limons, mesurés le long de la pente',
          '${n(MemberKind.stringer)} stringers, measured along the slope',
        ),
      ),
      ?line(
        'framing.stair.tread',
        const Bi(
          'Planches de marche de 1 po (réel)',
          '1 in tread boards (actual)',
        ),
        MemberKind.tread,
        'boards',
        Bi('${n(MemberKind.tread)} marches', '${n(MemberKind.tread)} treads'),
      ),
      ?line(
        'framing.stair.riser',
        const Bi(
          'Planches de contremarche de 3/4 po (réel)',
          '3/4 in riser boards (actual)',
        ),
        MemberKind.riser,
        'boards',
        Bi(
          '${n(MemberKind.riser)} contremarches; la dernière de chaque volée est la planche de suspension',
          '${n(MemberKind.riser)} risers; the last of each flight is the hanger board',
        ),
      ),
      ?line(
        'framing.joist.2x10',
        const Bi(
          'Cadre de palier 2x10 (réel 1 1/2 × 9 1/4 po)',
          '2x10 landing framing (actual 1 1/2 × 9 1/4 in)',
        ),
        MemberKind.landingJoist,
        'stock',
        Bi(
          '${n(MemberKind.landingJoist)} rives et solives de palier',
          '${n(MemberKind.landingJoist)} landing rims and joists',
        ),
      ),
      ?line(
        'framing.post.4x4',
        const Bi(
          'Poteaux de palier 4x4 (réel 3 1/2 × 3 1/2 po)',
          '4x4 landing posts (actual 3 1/2 × 3 1/2 in)',
        ),
        MemberKind.landingPost,
        'boards',
        Bi(
          '${n(MemberKind.landingPost)} poteaux',
          '${n(MemberKind.landingPost)} posts',
        ),
      ),
      EstimateLine.compute(
        materialId: 'framing.stair.panel',
        label: const Bi(
          'Panneaux de 3/4 po : suspension et paliers',
          '3/4 in panels: hanger boards and landings',
        ),
        net: built.fold(
          Quantity.zero(Dimension.area),
          (s, i) => s + stairPanels(i),
        ),
        waste: p.pct('waste'),
        packageSize: _panel,
        packageLabel: const Bi('panneau', 'panel'),
        formula: const Bi(
          'planches de suspension + dessus de palier, + pertes, en panneaux de 4 × 8 pi',
          'hanger boards + landing tops, + waste, in 4 × 8 ft panels',
        ),
      ),
      EstimateLine.compute(
        materialId: 'nail.stairs',
        label: const Bi('Clous d’escalier', 'Stair nails'),
        net: Quantity.count(
          crossings * each * 2 + n(MemberKind.stringer) * end,
        ),
        waste: p.pct('waste'),
        formula: Bi(
          '$crossings appuis de marche × $each × 2 (marche et contremarche) + ${n(MemberKind.stringer)} limons × $end',
          '$crossings tread bearings × $each × 2 (tread and riser) + ${n(MemberKind.stringer)} stringers × $end',
        ),
        assumptions: const [
          Bi(
            'Nombre et longueur des clous : hypothèses modifiables, à vérifier selon le code en vigueur.',
            'Nail count and length: editable assumptions, to check against the code in force.',
          ),
        ],
      ),
    ],
    warnings: [
      ...m.warnings,
      if (long) _tooLong,
      const Bi(
        'Garde-corps, mains courantes, finition, clous du palier et renfort du plancher sous l’escalier non comptés. La trémie renforcée est comptée avec le plancher de l’étage du dessus.',
        'Guards, handrails, finishing, landing nails and floor reinforcement below the stair not counted. The reinforced opening is counted with the floor of the storey above.',
      ),
    ],
  );
}

final Quantity _panel = Quantity.of('32', Unit.squareFoot);

/// Surface aux axes, trémies déduites dans la pièce qui contient leur centre.
Quantity _floorArea(Plan plan, List<Room> rooms, Storeys? within) {
  var out = Rational.zero;
  for (final r in rooms) {
    out += signedArea(plan.axisPolygon(r)).abs();
  }
  final wells =
      within?.house.wells(within.at) ?? const <List<(double, double)>>[];
  for (final w in wells) {
    final pts = [for (final (x, y) in w) Pt(fromDouble(x), fromDouble(y))];
    if (rooms.any((r) => _in(plan, r, interiorPoint(pts)))) {
      out -= signedArea(pts).abs();
    }
  }
  return Quantity(maxR(out, Rational.zero), Dimension.area);
}

Computed _roofing(Plan plan, List<Room> rooms, Params p, Storeys? within) {
  final roof = _roof(plan, within);
  if (roof == null || roof.isEmpty) throw _nothing;
  final flat = roof.spec.type == RoofType.flat;
  final section = p.choice('section'), stock = p.q('stock');
  final framing = roof.spec.built, top = _open(plan, rooms, within);
  final m = _model(
    plan,
    p.q('spacing'),
    {StructureLayer.roof, StructureLayer.ceiling},
    top,
    within,
  );
  var long = false;
  EstimateLine? line(String id, Bi label, Set<MemberKind> kinds, Bi formula) {
    final pieces = _pieces(m, kinds, stock, () => long = true);
    return pieces.isEmpty
        ? null
        : EstimateLine.fromCuts(
            materialId: 'framing.$id.$section',
            label: label,
            pieces: pieces,
            stock: stock,
            kerf: defaultKerf,
            extra: p.pct('waste'),
            formula: formula,
            assumptions: const [_asDrawn],
          );
  }

  int n(MemberKind k) => m.count(k);
  // Fermes comptées à la pièce, par portée arrondie au centimètre.
  final trusses = <int, int>{};
  if (framing == RoofFraming.trusses) {
    for (final t in roofTrusses(
      roof,
      outlines(plan),
      p.q('spacing').si.toDouble(),
    )) {
      trusses.update((t.span * 100).round(), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return Computed(
    [
      for (final cm in trusses.keys.toList()..sort((a, b) => b - a))
        EstimateLine.compute(
          materialId: 'roof.truss.$cm',
          label: Bi(
            'Ferme préfabriquée, portée ${formatRational(rat(cm) / rat(100), decimals: 2, separator: ',')} m',
            'Prefabricated truss, span ${formatRational(rat(cm) / rat(100), decimals: 2, separator: '.')} m',
          ),
          net: Quantity.count(trusses[cm]!),
          packageSize: Quantity.count(1),
          packageLabel: const Bi('ferme', 'truss'),
          formula: const Bi(
            'nombre de fermes dessinées à cette portée',
            'number of trusses drawn at this span',
          ),
          assumptions: const [trussNotice],
        ),
      ?line(
        'rafter',
        Bi('Chevrons $section', '$section rafters'),
        const {MemberKind.rafter},
        Bi(
          '${n(MemberKind.rafter)} chevrons, mesurés le long de la pente',
          '${n(MemberKind.rafter)} rafters, measured along the slope',
        ),
      ),
      ?line(
        'ridge',
        Bi(
          'Faîte, arêtiers, noues et bordures $section',
          '$section ridge, hips, valleys and fascia',
        ),
        const {MemberKind.ridge, MemberKind.fascia},
        Bi(
          '${n(MemberKind.ridge)} faîtes, arêtiers et noues + ${n(MemberKind.fascia)} bordures',
          '${n(MemberKind.ridge)} ridges, hips and valleys + ${n(MemberKind.fascia)} fascia boards',
        ),
      ),
      ?line(
        'ceiling',
        flat
            ? Bi('Solives du toit plat $section', '$section flat roof joists')
            : Bi('Solives de plafond $section', '$section ceiling joists'),
        const {MemberKind.joist, MemberKind.rimJoist, MemberKind.bridging},
        Bi(
          '${n(MemberKind.joist)} solives + ${n(MemberKind.rimJoist)} rives + ${n(MemberKind.bridging)} entretoises',
          '${n(MemberKind.joist)} joists + ${n(MemberKind.rimJoist)} rims + ${n(MemberKind.bridging)} blocks',
        ),
      ),
      EstimateLine.compute(
        materialId: 'framing.roofdeck',
        label: const Bi('Panneaux de toit', 'Roof deck panels'),
        net: Quantity(roof.projected, Dimension.area).scale(roof.spec.factor),
        waste: p.pct('waste'),
        packageSize: _panel,
        packageLabel: const Bi('panneau', 'panel'),
        formula: const Bi(
          'surface projetée × √(1 + pente²) × (1 + pertes), en panneaux de 4 × 8 pi',
          'projected area × √(1 + slope²) × (1 + waste), in 4 × 8 ft panels',
        ),
      ),
    ],
    warnings: [
      ...m.warnings,
      if (long) _tooLong,
      if (framing == RoofFraming.trusses)
        const Bi(
          'Contreventement, attaches, fermes maîtresses et échelles de débord de pignon non comptés : ils viennent avec le plan du fabricant.',
          'Bracing, ties, girder trusses and gable overhang ladders not counted: they come with the manufacturer’s plan.',
        )
      else
        const Bi(
          'Entraits, poteaux de faîte, pignons, porte-à-faux et contreventement non comptés; des fermes préfabriquées remplaceraient ces pièces.',
          'Collar ties, ridge posts, gable framing, overhang framing and bracing not counted; prefabricated trusses would replace these members.',
        ),
    ],
  );
}

Computed _nails(Plan plan, List<Room> rooms, Params p, Storeys? within) {
  final wood = woodFloors(plan, rooms).toList(), gap = p.q('spacing');
  final m = _model(
    plan,
    gap,
    {StructureLayer.connections, StructureLayer.floor},
    wood,
    within,
  );
  final roof = _roof(plan, within);
  var rafters = 0, joists = 0;
  if (roof != null && !roof.isEmpty) {
    final r = _model(
      plan,
      gap,
      {StructureLayer.roof, StructureLayer.ceiling},
      _open(plan, rooms, within),
      within,
    );
    rafters = r.count(MemberKind.rafter);
    joists = r.count(MemberKind.joist);
  }
  int drawn(Quantity q) => m.parts.values
      .where((x) => x.kind == MemberKind.nail && x.length == q)
      .length;
  final floors = m.count(MemberKind.joist) * 4;
  final big = drawn(nail82) - floors, perRafter = p.count('perRafter');
  // Un panneau : deux bouts sur solive, puis chaque solive entre les deux.
  final four = Quantity.of('4', Unit.foot).si;
  int along(String key) => (four / p.q(key).si).floor().toInt() + 1;
  final inner = ceilInt(Quantity.of('8', Unit.foot).si / gap.si) - 1;
  final perPanel = 2 * along('panelEdge') + inner * along('panelField');
  final panels = wood.isEmpty
      ? 0
      : ceilInt((_floorArea(plan, wood, within) / _panel).si);
  const source = Bi(
    'Clouage tel que cité dans la vue structure (C.-B. 2012, tableau 9.23.3.4, lu par extraits, non validé) : suivez l’édition en vigueur chez vous.',
    'Nailing as cited in the structure view (BC 2012, table 9.23.3.4, read from excerpts, not validated): follow the edition in force locally.',
  );
  EstimateLine line(
    String id,
    Bi label,
    int n,
    Bi formula, [
    Bi note = source,
  ]) => EstimateLine.compute(
    materialId: id,
    label: label,
    net: Quantity.count(n),
    waste: p.pct('waste'),
    formula: formula,
    assumptions: [note],
  );
  final lines = [
    line(
      'nail.82',
      const Bi('Clous de 82 mm (3 1/4 po)', '82 mm (3-1/4 in) nails'),
      big + floors + joists * 4 + rafters * perRafter,
      Bi(
        '$big aux lisses, linteaux et appuis + $floors aux solives + ${joists * 4} aux solives de plafond + ${rafters * perRafter} aux chevrons',
        '$big at plates, headers and sills + $floors at joists + ${joists * 4} at ceiling joists + ${rafters * perRafter} at rafters',
      ),
    ),
    line(
      'nail.76',
      const Bi('Clous de 76 mm (3 po)', '76 mm (3 in) nails'),
      drawn(nail76),
      const Bi(
        'sablières doublées + poteaux d’appui',
        'doubled top plates + jack studs',
      ),
    ),
    line(
      'nail.63',
      const Bi('Clous de 63 mm (2 1/2 po)', '63 mm (2-1/2 in) nails'),
      drawn(nail63),
      const Bi(
        'montants cloués en biais, 4 par bout',
        'toenailed studs, 4 per end',
      ),
    ),
    line(
      'nail.51',
      const Bi(
        'Clous de sous-plancher de 51 mm (2 po)',
        '51 mm (2 in) subfloor nails',
      ),
      panels * perPanel,
      Bi(
        '$panels panneaux × $perPanel clous',
        '$panels panels × $perPanel nails',
      ),
      const Bi(
        'Longueur et espacement : hypothèses modifiables, à vérifier selon le code en vigueur et le fabricant.',
        'Length and spacing: editable assumptions, to check against the code in force and the manufacturer.',
      ),
    ),
  ].where((l) => !l.net.isZero).toList();
  if (lines.isEmpty) throw _nothing;
  return Computed(
    lines,
    warnings: [
      ...m.warnings,
      const Bi(
        'Non comptés : clous des rives et trémies, des plis de linteau, du revêtement mural, des panneaux de toit et de la finition.',
        'Not counted: nails for rims and stair openings, header plies, wall sheathing, roof deck and finishing.',
      ),
    ],
  );
}
