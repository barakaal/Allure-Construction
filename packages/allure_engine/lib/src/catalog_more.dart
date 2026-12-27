import 'calculator.dart';
import 'cutting.dart';
import 'estimate.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

const _roll = Bi('rouleau', 'roll');
const _can = Bi('contenant', 'container');
const _tube = Bi('cartouche', 'tube');
const _length = Bi('longueur', 'length');
const _bundle = Bi('paquet', 'bundle');

const _run = Bi(
  'longueur × (1 + pertes) ÷ longueur commerciale',
  'length × (1 + waste) ÷ stock length',
);

const _empty = EngineException(
  'nothing_to_compute',
  Bi('Aucune longueur à compter.', 'No length to count.'),
);

ParamSpec _dim(String key, String fr, String en, {bool optional = false}) =>
    lengthParam(
      key,
      fr,
      en,
      imperial: Unit.inch,
      metric: Unit.millimetre,
      optional: optional,
      source: ParamSource.approvedPlan,
    );

ParamSpec _stock(String key, String fr, String en) =>
    lengthParam(key, fr, en, optional: true, source: ParamSource.manufacturer);

/// Ligne au mètre courant, ou rien si la longueur est nulle.
Iterable<EstimateLine> _line(
  Params p,
  String id,
  Bi label,
  Quantity net, {
  String? stock,
  Bi package = _length,
  List<Bi> assumptions = const [],
}) => [
  if (!net.isZero)
    EstimateLine.compute(
      materialId: id,
      label: label,
      net: net,
      waste: p.pct('waste'),
      packageSize: stock == null ? null : p.maybe(stock),
      packageLabel: package,
      formula: _run,
      assumptions: assumptions,
    ),
];

/// Suite du catalogue : sous-sol, colles, rubans, bordures et terrasse.
final List<Calculator> moreCalculators = [
  Calculator(
    id: 'adhesive',
    name: const Bi('Colle de plancher', 'Floor adhesive'),
    family: Family.floors,
    params: [
      areaParam(
        'area',
        'Surface à coller',
        'Area to glue',
        plan: PlanMeasure.floorArea,
      ),
      coverageParam(
        'coverage',
        'Surface couverte par contenant',
        'Coverage per container',
      ),
      wasteParam(10),
    ],
    compute: (p) => Computed([
      EstimateLine.compute(
        materialId: 'floor.adhesive',
        label: const Bi('Colle de plancher', 'Floor adhesive'),
        net: p.q('area'),
        waste: p.pct('waste'),
        packageSize: p.maybe('coverage'),
        packageLabel: _can,
        formula: const Bi(
          'surface × (1 + pertes) ÷ rendement du contenant',
          'area × (1 + waste) ÷ container coverage',
        ),
        assumptions: const [
          Bi(
            'Le rendement dépend de la truelle et du support : à lire sur la fiche du fabricant.',
            'Coverage depends on the trowel and substrate: read it from the manufacturer’s data sheet.',
          ),
        ],
      ),
    ]),
  ),
  Calculator(
    id: 'sealing',
    name: const Bi('Rubans et scellants', 'Tapes & sealants'),
    family: Family.insulation,
    params: [
      lengthParam(
        'length',
        'Longueur des joints à rubaner',
        'Length of joints to tape',
      ),
      _stock('tapeRoll', 'Longueur d’un rouleau de ruban', 'Tape roll length'),
      lengthParam(
        'bead',
        'Longueur des cordons de scellant',
        'Length of sealant beads',
        optional: true,
      ),
      _stock(
        'tubeYield',
        'Longueur de cordon par cartouche',
        'Bead length per tube',
      ),
      wasteParam(10),
    ],
    compute: (p) => Computed(
      [
        ..._line(
          p,
          'insulation.tape',
          const Bi('Ruban d’étanchéité', 'Sealing tape'),
          p.q('length'),
          stock: 'tapeRoll',
          package: _roll,
        ),
        if (p.maybe('bead') case final bead?)
          ..._line(
            p,
            'insulation.sealant',
            const Bi('Scellant', 'Sealant'),
            bead,
            stock: 'tubeYield',
            package: _tube,
          ),
      ],
      warnings: const [
        Bi(
          'Compatibilité du ruban et du scellant avec la membrane : selon le fabricant.',
          'Tape and sealant compatibility with the membrane: per manufacturer.',
        ),
      ],
    ),
  ),
  Calculator(
    id: 'foundation',
    name: const Bi(
      'Sous-sol : semelles, murs et dalle',
      'Basement: footings, walls & slab',
    ),
    family: Family.concrete,
    status: ResultStatus.nonCertified,
    params: [
      lengthParam(
        'length',
        'Longueur des murs de fondation, à l’axe',
        'Foundation wall length, along the axis',
      ),
      lengthParam('height', 'Hauteur des murs', 'Wall height'),
      areaParam(
        'openings',
        'Ouvertures à déduire',
        'Openings to deduct',
        fallback: ('0', Unit.squareFoot),
        allowZero: true,
      ),
      areaParam('area', 'Surface de la dalle', 'Slab area'),
      _dim('thickness', 'Épaisseur des murs', 'Wall thickness'),
      _dim('footingWidth', 'Largeur de semelle', 'Footing width'),
      _dim('footingHeight', 'Hauteur de semelle', 'Footing height'),
      _dim('slab', 'Épaisseur de dalle', 'Slab thickness', optional: true),
      _dim(
        'base',
        'Épaisseur du lit de granulats',
        'Granular base thickness',
        optional: true,
      ),
      const ParamSpec.flag(
        'forms',
        Bi('Compter les coffrages', 'Include formwork'),
        fallback: true,
      ),
      const ParamSpec.flag(
        'outside',
        Bi(
          'Compter l’enduit extérieur et le drain',
          'Include exterior coating and drain',
        ),
        fallback: true,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final length = p.q('length'), height = p.q('height');
      final t = p.q('thickness'), w = p.q('footingWidth');
      final h = p.q('footingHeight'), gross = length * height;
      final net = gross - p.q('openings');
      if (net.isNegative) {
        throw const EngineException(
          'openings_exceed_area',
          Bi(
            'Les ouvertures dépassent la surface brute.',
            'Openings exceed the gross area.',
          ),
          field: 'openings',
        );
      }
      if (w < t) {
        throw const EngineException(
          'out_of_range',
          Bi(
            'La semelle est plus étroite que le mur : relisez le plan approuvé.',
            'The footing is narrower than the wall: check the approved plan.',
          ),
          field: 'footingWidth',
        );
      }
      EstimateLine line(String id, Bi label, Quantity net, Bi formula) =>
          EstimateLine.compute(
            materialId: id,
            label: label,
            net: net,
            waste: p.pct('waste'),
            formula: formula,
          );
      // Contour fermé à angles droits : chaque face extérieure dépasse l'axe
      // de quatre épaisseurs.
      Quantity around(Quantity width) => length + width.scale(rat(4));
      const loop = Bi(
        'Contour fermé à angles droits supposé pour la face extérieure.',
        'Closed right-angled outline assumed for the outer face.',
      );
      return Computed(
        [
          line(
            'concrete.footing',
            const Bi('Béton de semelles', 'Footing concrete'),
            length * w * h,
            const Bi(
              'longueur × largeur × hauteur de semelle × (1 + pertes)',
              'length × footing width × footing height × (1 + waste)',
            ),
          ),
          line(
            'concrete.wall',
            const Bi('Béton de murs de fondation', 'Foundation wall concrete'),
            net * t,
            const Bi(
              '(longueur × hauteur − ouvertures) × épaisseur × (1 + pertes)',
              '(length × height − openings) × thickness × (1 + waste)',
            ),
          ),
          if (p.maybe('slab') case final s?)
            line(
              'concrete.slab',
              const Bi('Béton de dalle', 'Slab concrete'),
              p.q('area') * s,
              const Bi(
                'surface × épaisseur × (1 + pertes)',
                'area × thickness × (1 + waste)',
              ),
            ),
          if (p.maybe('base') case final b?)
            line(
              'aggregate.volume',
              const Bi('Granulats (volume)', 'Aggregates (volume)'),
              p.q('area') * b,
              const Bi(
                'surface × épaisseur × (1 + pertes)',
                'area × thickness × (1 + waste)',
              ),
            ),
          if (p.flag('forms'))
            EstimateLine.compute(
              materialId: 'concrete.formwork',
              label: const Bi('Surface de coffrage', 'Formwork area'),
              net: (gross + length * h).scale(rat(2)),
              formula: const Bi(
                '2 faces × longueur × (hauteur du mur + hauteur de semelle)',
                '2 faces × length × (wall height + footing height)',
              ),
              assumptions: const [
                Bi(
                  'Ouvertures non déduites; étaiement non dimensionné.',
                  'Openings not deducted; bracing not designed.',
                ),
              ],
            ),
          if (p.flag('outside')) ...[
            EstimateLine.compute(
              materialId: 'foundation.coating',
              label: const Bi(
                'Enduit ou membrane de fondation',
                'Foundation coating or membrane',
              ),
              net: around(t) * height,
              waste: p.pct('waste'),
              formula: const Bi(
                '(longueur + 4 × épaisseur) × hauteur × (1 + pertes)',
                '(length + 4 × thickness) × height × (1 + waste)',
              ),
              assumptions: const [
                loop,
                Bi(
                  'Mur enduit sur toute sa hauteur; niveau du sol inconnu.',
                  'Wall coated over its full height; grade level unknown.',
                ),
              ],
            ),
            EstimateLine.compute(
              materialId: 'foundation.drain',
              label: const Bi('Drain de fondation', 'Foundation drain'),
              net: around(w),
              waste: p.pct('waste'),
              formula: const Bi(
                '(longueur + 4 × largeur de semelle) × (1 + pertes)',
                '(length + 4 × footing width) × (1 + waste)',
              ),
              assumptions: const [loop],
            ),
          ],
        ],
        warnings: const [
          Bi(
            'Dimensions du béton à lire sur un plan approuvé. Armature, ancrages, semelles intérieures, colonnes et excavation non comptés.',
            'Concrete dimensions to be read from an approved plan. Reinforcement, anchors, interior footings, columns and excavation not counted.',
          ),
          Bi(
            'La dalle est comprise ici : ne l’ajoutez pas aussi avec « Dalle de béton ».',
            'The slab is included here: do not also add it with “Concrete slab”.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'roof_edges',
    name: const Bi(
      'Faîtières, noues et bordures de toit',
      'Ridges, valleys & roof edges',
    ),
    family: Family.exterior,
    params: [
      for (final (key, fr, en) in const [
        ('ridge', 'Longueur des faîtes et arêtiers', 'Ridge and hip length'),
        ('valley', 'Longueur des noues', 'Valley length'),
        ('eaves', 'Longueur des rives basses', 'Eave length'),
        ('rakes', 'Longueur des rives en pente', 'Rake length'),
      ])
        lengthParam(key, fr, en, allowZero: true),
      _stock(
        'capCoverage',
        'Faîtières : longueur couverte par paquet',
        'Ridge caps: length covered per bundle',
      ),
      _stock(
        'valleyRoll',
        'Membrane de noue : longueur du rouleau',
        'Valley membrane: roll length',
      ),
      _stock(
        'edgeStock',
        'Larmier : longueur commerciale',
        'Drip edge: stock length',
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final lines = [
        ..._line(
          p,
          'roof.cap',
          const Bi('Faîtières', 'Ridge caps'),
          p.q('ridge'),
          stock: 'capCoverage',
          package: _bundle,
        ),
        ..._line(
          p,
          'roof.valley',
          const Bi('Membrane ou solin de noue', 'Valley membrane or flashing'),
          p.q('valley'),
          stock: 'valleyRoll',
          package: _roll,
        ),
        ..._line(
          p,
          'roof.dripedge',
          const Bi('Larmier', 'Drip edge'),
          p.q('eaves') + p.q('rakes'),
          stock: 'edgeStock',
        ),
      ];
      if (lines.isEmpty) throw _empty;
      return Computed(
        lines,
        warnings: const [
          Bi(
            'Solins de murs, évents, protection contre la glace et fixations non comptés.',
            'Wall flashing, vents, ice protection and fasteners not counted.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'siding_trim',
    name: const Bi('Coins et moulures de revêtement', 'Siding corners & trims'),
    family: Family.exterior,
    params: [
      const ParamSpec.count(
        'outer',
        Bi('Coins extérieurs', 'Outside corners'),
        allowZero: true,
      ),
      const ParamSpec.count(
        'inner',
        Bi('Coins intérieurs', 'Inside corners'),
        fallback: 0,
        allowZero: true,
      ),
      lengthParam('height', 'Hauteur des coins', 'Corner height'),
      lengthParam(
        'starter',
        'Longueur de départ',
        'Starter length',
        allowZero: true,
      ),
      lengthParam(
        'around',
        'Tour des portes et fenêtres',
        'Around doors and windows',
        allowZero: true,
      ),
      _stock('stock', 'Longueur commerciale', 'Stock length'),
      wasteParam(10),
    ],
    compute: (p) {
      final lines = [
        for (final (id, key, label) in const [
          (
            'siding.corner.outside',
            'outer',
            Bi('Coins extérieurs', 'Outside corners'),
          ),
          (
            'siding.corner.inside',
            'inner',
            Bi('Coins intérieurs', 'Inside corners'),
          ),
        ])
          ..._line(
            p,
            id,
            label,
            p.q('height').scale(p.count(key)),
            stock: 'stock',
          ),
        ..._line(
          p,
          'siding.starter',
          const Bi('Bande de départ', 'Starter strip'),
          p.q('starter'),
          stock: 'stock',
        ),
        ..._line(
          p,
          'siding.jtrim',
          const Bi('Moulure en J', 'J-trim'),
          p.q('around'),
          stock: 'stock',
        ),
      ];
      if (lines.isEmpty) throw _empty;
      return Computed(
        lines,
        warnings: const [
          Bi(
            'Pour un revêtement à clins ou à planches; moulure sous les soffites et fixations non comptées.',
            'For lap or board siding; trim under soffits and fasteners not counted.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'downspouts',
    name: const Bi('Descentes de gouttière', 'Downspouts'),
    family: Family.exterior,
    params: [
      const ParamSpec.count(
        'count',
        Bi('Descentes au plan', 'Downspouts on plan'),
        source: ParamSource.approvedPlan,
      ),
      lengthParam('height', 'Hauteur d’une descente', 'Downspout height'),
      const ParamSpec.count(
        'elbows',
        Bi('Coudes par descente', 'Elbows per downspout'),
        allowZero: true,
      ),
      _stock('stock', 'Longueur commerciale', 'Stock length'),
      wasteParam(5),
    ],
    compute: (p) => Computed(
      [
        ..._line(
          p,
          'eaves.downspout',
          const Bi('Descentes', 'Downspouts'),
          p.q('height').scale(p.count('count')),
          stock: 'stock',
        ),
        if (p.count('elbows') > 0)
          EstimateLine.compute(
            materialId: 'eaves.elbow',
            label: const Bi('Coudes', 'Elbows'),
            net: Quantity.count(p.count('count') * p.count('elbows')),
            formula: const Bi('descentes × coudes', 'downspouts × elbows'),
          ),
      ],
      warnings: const [
        Bi(
          'Évacuation non dimensionnée; supports non comptés.',
          'Drainage not sized; brackets not counted.',
        ),
      ],
    ),
  ),
  Calculator(
    id: 'deck_framing',
    name: const Bi('Charpente de terrasse', 'Deck framing'),
    family: Family.exterior,
    status: ResultStatus.nonCertified,
    params: [
      lengthParam('length', 'Longueur des rives', 'Rim length'),
      lengthParam('span', 'Longueur des solives', 'Joist length'),
      lengthParam(
        'spacing',
        'Entraxe des solives',
        'Joist spacing (on centre)',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'beams',
        Bi('Poutres au plan', 'Beams on plan'),
        allowZero: true,
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'plies',
        Bi('Plis par poutre', 'Plies per beam'),
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'posts',
        Bi('Poteaux au plan', 'Posts on plan'),
        allowZero: true,
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'postLength',
        'Longueur d’un poteau',
        'Post length',
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        fallback: ('12', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final stock = p.q('stock');
      final joists = ceilInt((p.q('length') / p.q('spacing')).si) + 1;
      final beams = p.count('beams') * p.count('plies');
      EstimateLine cuts(String id, Bi label, List<Quantity> pieces, Bi f) =>
          EstimateLine.fromCuts(
            materialId: id,
            label: label,
            pieces: pieces,
            stock: stock,
            kerf: defaultKerf,
            extra: p.pct('waste'),
            formula: f,
          );
      return Computed(
        [
          cuts(
            'deck.joist',
            const Bi('Solives et rives de terrasse', 'Deck joists and rims'),
            [
              for (var i = 0; i < joists; i++) ...splitRun(p.q('span'), stock),
              for (var i = 0; i < 2; i++) ...splitRun(p.q('length'), stock),
            ],
            Bi(
              '(plafond(longueur ÷ entraxe) + 1) = $joists solives + 2 rives',
              '(ceil(length ÷ spacing) + 1) = $joists joists + 2 rims',
            ),
          ),
          if (beams > 0)
            cuts('deck.beam', const Bi('Poutres de terrasse', 'Deck beams'), [
              for (var i = 0; i < beams; i++) ...splitRun(p.q('length'), stock),
            ], const Bi('poutres × plis × longueur', 'beams × plies × length')),
          if (p.count('posts') > 0)
            cuts('deck.post', const Bi('Poteaux de terrasse', 'Deck posts'), [
              for (var i = 0; i < p.count('posts'); i++)
                ...splitRun(p.q('postLength'), stock),
            ], const Bi('nombre × longueur', 'count × length')),
        ],
        warnings: const [
          Bi(
            'Sections, portées, assemblages, fondations et garde-corps à lire sur un plan approuvé; non calculés.',
            'Sections, spans, connections, foundations and guards to be read from an approved plan; not calculated.',
          ),
          Bi(
            'Une pièce plus longue que la longueur commerciale est comptée en morceaux, à joindre sur un appui.',
            'A member longer than the stock length is counted in parts, to be joined over a support.',
          ),
        ],
      );
    },
  ),
];
