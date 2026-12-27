import 'package:rational/rational.dart';

import 'calculator.dart';
import 'estimate.dart';
import 'foundation.dart';
import 'framing.dart';
import 'networks.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'shell.dart';
import 'text.dart';

const _nothing = EngineException(
  'nothing_to_compute',
  Bi('Aucune fondation sur ce niveau.', 'No foundation on this level.'),
);
const _noRoof = EngineException(
  'nothing_to_compute',
  Bi('Rien à protéger sur ce toit.', 'Nothing to protect on this roof.'),
);

Calculator _calc(String id, Bi name, Family family, List<ParamSpec> params) =>
    Calculator(
      id: id,
      name: name,
      family: family,
      params: params,
      status: ResultStatus.nonCertified,
      compute: (_) => throw _nothing,
    );

ParamSpec _roll(String key, String fr, String en) =>
    areaParam(key, fr, en, optional: true, source: ParamSource.manufacturer);

/// Matériaux et travaux de la fondation et du toit tels que créés dans la vue
/// Maison 3D : les dimensions viennent du dessin.
final Map<String, Calculator> groundCalculators = {
  for (final c in [
    _calc(
      'foundation_build',
      const Bi('Fondation dessinée', 'Drawn foundation'),
      Family.concrete,
      [
        wasteParam(5),
        lengthParam(
          'bar',
          'Armature : longueur commerciale',
          'Rebar: stock length',
          fallback: const ('20', Unit.foot),
          source: ParamSource.manufacturer,
        ),
        const ParamSpec.percent(
          'laps',
          Bi('Armature : recouvrements et pertes', 'Rebar: laps and waste'),
          fallback: 15,
        ),
        _roll(
          'panel',
          'Isolant rigide : surface d’un panneau',
          'Rigid insulation: panel area',
        ),
      ],
    ),
    _calc(
      'foundation_earth',
      const Bi('Excavation et remblai', 'Excavation and backfill'),
      Family.concrete,
      const [
        ParamSpec.percent(
          'swell',
          Bi('Foisonnement de la terre', 'Soil swell'),
          fallback: 25,
        ),
      ],
    ),
    _calc(
      'foundation_winter',
      const Bi('Béton par temps froid', 'Cold-weather concrete'),
      Family.concrete,
      [
        const ParamSpec.percent(
          'laps',
          Bi('Recouvrement des toiles', 'Cover overlaps'),
          fallback: 10,
        ),
        const ParamSpec.flag(
          'reuse',
          Bi(
            'Réutiliser les couvertures d’une coulée à l’autre',
            'Reuse blankets from one pour to the next',
          ),
          fallback: true,
        ),
        lengthParam(
          'height',
          'Hauteur de l’abri',
          'Enclosure height',
          fallback: const ('8', Unit.foot),
          source: ParamSource.hypothesis,
        ),
        _roll(
          'cover',
          'Surface d’une couverture ou d’une toile',
          'Area of one blanket or tarp',
        ),
      ],
    ),
    _calc(
      'roof_cold',
      const Bi('Toit : glace et hiver', 'Roof: ice and winter'),
      Family.exterior,
      [
        lengthParam(
          'inside',
          'Membrane : au-delà de la face intérieure du mur',
          'Membrane: past the inner wall face',
          fallback: const ('300', Unit.millimetre),
          imperial: Unit.inch,
          metric: Unit.millimetre,
          source: ParamSource.hypothesis,
        ),
        lengthParam(
          'along',
          'Membrane : largeur minimale le long de la pente',
          'Membrane: minimum width up the slope',
          fallback: const ('900', Unit.millimetre),
          imperial: Unit.inch,
          metric: Unit.millimetre,
          source: ParamSource.hypothesis,
        ),
        wasteParam(10),
        _roll(
          'roll',
          'Membrane : surface utile par rouleau',
          'Membrane: net area per roll',
        ),
      ],
    ),
  ])
    c.id: c,
};

/// Listes utiles à ce niveau : [groundCalculators] dont le dessin a besoin.
Set<String> groundListsFor(Plan plan, Storeys? within) => {
  if (_model(plan, within) case final m?) ...{
    'foundation_build',
    if (m.excavation.signum > 0) 'foundation_earth',
    if (m.spec.isWinter) 'foundation_winter',
  },
  if (plan.shell.roof case final r? when _cold(r)) 'roof_cold',
};

bool _cold(RoofSpec r) => (r.ice && r.type != RoofType.flat) || r.winter;

FoundationModel? _model(Plan plan, Storeys? within) => within == null
    ? foundationModel(plan)
    : within.at == 0
    ? within.house.foundation
    : null;

Computed groundTakeoff(String id, Plan plan, Params p, {Storeys? within}) {
  if (id == 'roof_cold') return _roof(plan, p, within);
  final m = _model(plan, within);
  if (m == null) throw _nothing;
  return switch (id) {
    'foundation_build' => _build(m, p),
    'foundation_earth' => _earth(m, p),
    _ => _winter(m, p),
  };
}

Quantity _len(Rational r) => Quantity(r, Dimension.linear);
Quantity _area(Rational r) => Quantity(r, Dimension.area);
Quantity _vol(Rational r) => Quantity(r, Dimension.volume);

const _fromDrawing = Bi(
  'Dimensions de départ modifiables, à remplacer par celles du plan approuvé.',
  'Editable starting dimensions, to be replaced by those of the approved plan.',
);

Computed _build(FoundationModel m, Params p) {
  final s = m.spec,
      waste = p.pct('waste'),
      slab = m.type == FoundationType.slab;
  final lines = <EstimateLine>[];
  void add(
    String id,
    Bi label,
    Quantity net,
    Bi formula, {
    Rational? extra,
    Quantity? size,
    Bi? unit,
  }) {
    if (net.si.signum <= 0) return;
    lines.add(
      EstimateLine.compute(
        materialId: id,
        label: label,
        net: net,
        waste: extra ?? waste,
        packageSize: size,
        packageLabel: unit,
        formula: formula,
        assumptions: const [_fromDrawing],
      ),
    );
  }

  final posts = m.posts.length;
  add(
    'concrete.footing',
    slab
        ? const Bi('Béton du bord épaissi', 'Thickened edge concrete')
        : const Bi('Béton de semelles', 'Footing concrete'),
    _vol(m.footingVolume),
    m.type == FoundationType.piers
        ? Bi(
            '$posts bases × côté² × épaisseur',
            '$posts pads × side² × thickness',
          )
        : const Bi(
            'surface de la bande vue de dessus × épaisseur',
            'strip area seen from above × thickness',
          ),
  );
  add(
    'concrete.wall',
    m.type == FoundationType.piers
        ? const Bi('Béton de piliers', 'Pier concrete')
        : const Bi('Béton de murs de fondation', 'Foundation wall concrete'),
    _vol(m.wallVolume),
    m.type == FoundationType.piers
        ? Bi(
            '$posts piliers × π × diamètre² ÷ 4 × hauteur',
            '$posts piers × π × diameter² ÷ 4 × height',
          )
        : const Bi(
            'surface du mur vue de dessus × hauteur − ouvertures × épaisseur',
            'wall area seen from above × height − openings × thickness',
          ),
  );
  add(
    'concrete.slab',
    const Bi('Béton de dalle', 'Slab concrete'),
    _vol(m.slabVolume),
    const Bi('surface × épaisseur', 'area × thickness'),
  );
  add(
    'concrete.formwork',
    const Bi('Surface de coffrage', 'Formwork area'),
    _area(m.footingForms + (s.icf ? Rational.zero : m.wallForms)),
    const Bi(
      'faces de semelles + deux faces de murs',
      'footing faces + both wall faces',
    ),
    extra: Rational.zero,
  );
  if (s.icf) {
    add(
      'concrete.icf',
      const Bi('Coffrage isolant (face du mur)', 'Insulated forms (wall face)'),
      _area(m.wallForms),
      const Bi(
        'contour × hauteur − ouvertures',
        'perimeter × height − openings',
      ),
    );
  }
  add(
    'concrete.tube',
    const Bi('Tubes de coffrage', 'Form tubes'),
    _len(m.tubes),
    Bi('$posts piliers × hauteur', '$posts piers × height'),
  );
  if (m.type == FoundationType.screws) {
    lines.add(
      EstimateLine.compute(
        materialId: 'foundation.screw_pile',
        label: const Bi('Pieux vissés, posés', 'Screw piles, installed'),
        net: Quantity.count(posts),
        packageSize: Quantity.count(1),
        packageLabel: const Bi('pieu', 'pile'),
        formula: const Bi('nombre de pieux dessinés', 'number of piles drawn'),
        assumptions: const [_fromDrawing],
      ),
    );
  }
  // Longueurs dessinées, arrondies au millimètre.
  final bars = [
    for (final x in m.parts(concrete: false))
      if (x.kind == MemberKind.rebar) x.length!,
  ];
  add(
    'concrete.rebar',
    const Bi('Barres d’armature', 'Rebar'),
    _len(
      bars.fold(
        Rational.zero,
        (n, v) => n + rat((v * 1000).round()) / rat(1000),
      ),
    ),
    Bi(
      '${bars.length} barres dessinées × (1 + recouvrements et pertes)',
      '${bars.length} bars drawn × (1 + laps and waste)',
    ),
    extra: p.pct('laps'),
    size: p.q('bar'),
    unit: const Bi('barre', 'bar'),
  );
  add(
    'aggregate.volume',
    const Bi('Granulats (volume)', 'Aggregates (volume)'),
    _vol(m.gravelVolume),
    const Bi('surface × épaisseur du lit', 'area × bed thickness'),
  );
  add(
    'foundation.foam',
    const Bi('Isolant rigide', 'Rigid insulation'),
    _area(m.wallFoam + m.slabFoam + m.wingFoam),
    const Bi(
      'murs sous terre + dessous de dalle + jupe autour',
      'walls below grade + under slab + skirt around',
    ),
    size: p.maybe('panel'),
    unit: const Bi('panneau', 'panel'),
  );
  add(
    'foundation.sheet',
    const Bi('Feuille pare-vapeur au sol', 'Ground vapour barrier'),
    _area(m.sheet),
    const Bi('surface à l’intérieur des murs', 'area inside the walls'),
  );
  add(
    'foundation.coating',
    const Bi(
      'Enduit ou membrane de fondation',
      'Foundation coating or membrane',
    ),
    _area(m.coating),
    const Bi(
      'contour × hauteur de mur sous terre',
      'perimeter × wall height below grade',
    ),
  );
  add(
    'foundation.drain',
    const Bi('Drain de fondation', 'Foundation drain'),
    _len(m.drain),
    const Bi('tour extérieur des semelles', 'outer perimeter of footings'),
  );
  if (lines.isEmpty) throw _nothing;
  return Computed(
    lines,
    warnings: [
      ...m.notes,
      const Bi(
        'Non comptés : semelles intérieures, colonnes, poutres, ancrages, attaches de coffrage, escalier extérieur et finition.',
        'Not counted: interior footings, columns, beams, anchors, form ties, exterior steps and finishing.',
      ),
    ],
  );
}

Computed _earth(FoundationModel m, Params p) {
  final out = m.excavation, back = m.backfill;
  if (out.signum <= 0) throw _nothing;
  final away = maxR(Rational.zero, out - back);
  final missing = maxR(Rational.zero, back - out);
  return Computed(
    [
      EstimateLine.compute(
        materialId: 'earth.excavation',
        label: const Bi('Excavation (terre en place)', 'Excavation (in place)'),
        net: _vol(out),
        formula: const Bi(
          'fouille : semelles + espace de travail, parois en pente jusqu’au terrain',
          'pit: footings + working space, sloped sides up to grade',
        ),
        assumptions: const [
          Bi(
            'Espace de travail et pente des parois : hypothèses modifiables. La stabilité de la fouille dépend du sol et doit être validée.',
            'Working space and side slope: editable assumptions. Pit stability depends on the soil and must be validated.',
          ),
        ],
      ),
      EstimateLine.compute(
        materialId: 'earth.backfill',
        label: const Bi('Remblai compacté', 'Compacted backfill'),
        net: _vol(back),
        formula: const Bi(
          'fouille − ce que la fondation occupe sous terre, + remblai sous la dalle',
          'pit − what the foundation occupies below grade, + fill under the slab',
        ),
        assumptions: const [
          Bi(
            'La terre sortie peut ne pas convenir comme remblai drainant.',
            'Excavated soil may not be suitable as draining backfill.',
          ),
        ],
      ),
      if (away.signum > 0)
        EstimateLine.compute(
          materialId: 'earth.removal',
          label: const Bi('Terre à transporter', 'Soil to haul away'),
          net: _vol(away),
          waste: p.pct('swell'),
          formula: const Bi(
            '(excavation − remblai) × (1 + foisonnement)',
            '(excavation − backfill) × (1 + swell)',
          ),
        ),
      if (missing.signum > 0)
        EstimateLine.compute(
          materialId: 'earth.import',
          label: const Bi('Remblai à apporter', 'Fill to bring in'),
          net: _vol(missing),
          waste: p.pct('swell'),
          formula: const Bi(
            '(remblai − excavation) × (1 + foisonnement)',
            '(backfill − excavation) × (1 + swell)',
          ),
        ),
    ],
    warnings: [
      ...m.notes,
      const Bi(
        'Terrain supposé plat. Roc, eau, blindage, fouilles qui se rejoignent et accès des camions non comptés.',
        'Level ground assumed. Rock, water, shoring, pits that meet and truck access not counted.',
      ),
    ],
  );
}

Computed _winter(FoundationModel m, Params p) {
  final s = m.spec;
  if (!s.isWinter) throw _nothing;
  final shelter = s.winter == WinterMode.shelter;
  final all = m.exposedSurfaces;
  final cover = shelter
      ? m.shelter(p.q('height').si)
      : p.flag('reuse')
      ? all.fold(Rational.zero, maxR)
      : all.fold(Rational.zero, (a, b) => a + b);
  const time = Bi(
    'Durée : hypothèse modifiable. Les sources lues donnent de 3 à 7 jours selon l’ouvrage; le fournisseur de béton confirme.',
    'Duration: editable assumption. Sources read give 3 to 7 days depending on the work; the concrete supplier confirms.',
  );
  return Computed(
    [
      EstimateLine.compute(
        materialId: shelter ? 'winter.shelter' : 'winter.blanket',
        label: shelter
            ? const Bi('Toile de l’abri', 'Enclosure tarp')
            : const Bi('Couvertures isolantes', 'Insulated blankets'),
        net: _area(cover),
        waste: p.pct('laps'),
        packageSize: p.maybe('cover'),
        packageLabel: const Bi('toile', 'cover'),
        formula: shelter
            ? const Bi(
                'dessus + tour × hauteur, espace de travail compris',
                'top + perimeter × height, working space included',
              )
            : p.flag('reuse')
            ? const Bi(
                'surface de la plus grande coulée',
                'area of the largest pour',
              )
            : const Bi(
                'surface de toutes les coulées',
                'area of all the pours',
              ),
        assumptions: [
          if (shelter)
            const Bi(
              'Ossature de l’abri non comptée ni dimensionnée.',
              'Enclosure frame neither counted nor designed.',
            ),
        ],
      ),
      EstimateLine.compute(
        materialId: shelter ? 'winter.heating' : 'winter.protection',
        label: shelter
            ? const Bi('Jours de chauffage', 'Heating days')
            : const Bi('Jours sous couverture', 'Days under cover'),
        net: Quantity.count(m.pours * s.days),
        formula: Bi(
          '${m.pours} coulées × ${s.days} jours',
          '${m.pours} pours × ${s.days} days',
        ),
        assumptions: const [time],
      ),
      EstimateLine.compute(
        materialId: 'concrete.winter',
        label: const Bi(
          'Supplément béton d’hiver, au volume',
          'Winter concrete surcharge, by volume',
        ),
        net: _vol(m.concrete),
        formula: const Bi(
          'tout le béton de la fondation; déjà compté comme béton ailleurs',
          'all the foundation concrete; already counted as concrete elsewhere',
        ),
        assumptions: const [
          Bi(
            'Béton livré chaud, avec ou sans accélérateur : le fournisseur choisit le mélange. Un accélérateur n’est pas un antigel.',
            'Concrete delivered warm, with or without accelerator: the supplier chooses the mix. An accelerator is not an antifreeze.',
          ),
        ],
      ),
    ],
    warnings: [
      ...m.notes,
      const Bi(
        'Non comptés : dégel du sol, combustible, ventilation de l’abri, suivi des températures et déneigement.',
        'Not counted: ground thawing, fuel, enclosure ventilation, temperature monitoring and snow removal.',
      ),
    ],
  );
}

Computed _roof(Plan plan, Params p, Storeys? within) {
  final roof = within == null ? roofModel(plan) : within.house.roof(within.at);
  if (roof == null || roof.isEmpty || !_cold(roof.spec)) throw _noRoof;
  final spec = roof.spec, ice = spec.ice && spec.type != RoofType.flat;
  // Mur le plus épais : la membrane va au moins jusque-là partout.
  final wall = plan.walls.values
      .where((w) => plan.roomsOf(w.id).length == 1)
      .fold(Rational.zero, (t, w) => maxR(t, w.thickness));
  final width = maxR(
    p.q('along').si,
    (spec.overhang + wall + p.q('inside').si) * spec.factor,
  );
  final lines = [
    if (ice && roof.eaves.signum > 0)
      EstimateLine.compute(
        materialId: 'roof.ice',
        label: const Bi(
          'Membrane contre la glace, rives basses',
          'Ice membrane, eaves',
        ),
        net: _area(roof.eaves * width),
        waste: p.pct('waste'),
        packageSize: p.maybe('roll'),
        packageLabel: const Bi('rouleau', 'roll'),
        formula: const Bi(
          'rives basses × la plus grande de : largeur minimale, ou (débord + mur + intérieur) × √(1 + pente²)',
          'eaves × the larger of: minimum width, or (overhang + wall + inside) × √(1 + slope²)',
        ),
        assumptions: const [
          Bi(
            'Départs de 900 et 300 mm : voir « Protection des débords de toit » dans les références; lus par extrait, non validés.',
            'Starting values of 900 and 300 mm: see “Eave protection” in the references; read from an excerpt, not validated.',
          ),
        ],
      ),
    if (spec.winter)
      EstimateLine.compute(
        materialId: 'winter.roof_tarp',
        label: const Bi('Bâches de toit temporaires', 'Temporary roof tarps'),
        net: _area(roof.area),
        waste: p.pct('waste'),
        formula: const Bi('surface réelle du toit', 'actual roof area'),
      ),
  ];
  if (lines.isEmpty) throw _noRoof;
  return Computed(
    lines,
    warnings: const [
      Bi(
        'Noues, solins et bas de pente contre un mur non comptés. Température de pose des bardeaux et membranes : suivre le fabricant.',
        'Valleys, flashing and low slopes against a wall not counted. Installation temperature of shingles and membranes: follow the manufacturer.',
      ),
    ],
  );
}
