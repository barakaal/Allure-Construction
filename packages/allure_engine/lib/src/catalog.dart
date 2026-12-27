import 'package:rational/rational.dart';

import 'calculator.dart';
import 'catalog_more.dart';
import 'cutting.dart';
import 'estimate.dart';
import 'framing_estimate.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

const _box = Bi('boîte', 'box');
const _bag = Bi('sac', 'bag');
const _sheet = Bi('feuille', 'sheet');
const _roll = Bi('rouleau', 'roll');
const _can = Bi('contenant', 'container');
const _bundle = Bi('paquet', 'bundle');
const _length = Bi('longueur', 'length');

const _areaWaste = Bi(
  'surface × (1 + pertes) ÷ couverture',
  'area × (1 + waste) ÷ coverage',
);
const _netWaste = Bi(
  '(surface − ouvertures) × (1 + pertes) ÷ couverture',
  '(area − openings) × (1 + waste) ÷ coverage',
);
const _byProduct = Bi(
  'Rendement propre au produit, à lire sur la fiche du fabricant.',
  'Product-specific coverage, to be read from the manufacturer’s data sheet.',
);

final Rational _one = Rational.one;

/// Catalogue initial. L'identifiant d'un calculateur est stable : il est
/// enregistré dans les projets.
final List<Calculator> catalog = List.unmodifiable([
  // ---------------------------------------------------------------- Planchers
  Calculator(
    id: 'floor_covering',
    name: const Bi('Revêtement de sol', 'Floor covering'),
    family: Family.floors,
    params: [
      const ParamSpec.choice(
        'product',
        Bi('Produit', 'Product'),
        choices: {
          'laminate': Bi('Plancher flottant', 'Laminate / floating floor'),
          'vinyl': Bi('Vinyle', 'Vinyl'),
          'hardwood': Bi('Bois franc', 'Hardwood'),
          'carpet': Bi('Tapis', 'Carpet'),
        },
        fallback: 'laminate',
      ),
      areaParam(
        'area',
        'Surface du plancher',
        'Floor area',
        plan: PlanMeasure.floorArea,
      ),
      coverageParam(
        'boxCoverage',
        'Surface couverte par boîte ou rouleau',
        'Coverage per box or roll',
      ),
      coverageParam(
        'underlayCoverage',
        'Sous-couche : surface par rouleau',
        'Underlay: coverage per roll',
      ),
      wasteParam(10),
    ],
    compute: (p) {
      const names = {
        'laminate': Bi('Plancher flottant', 'Laminate / floating floor'),
        'vinyl': Bi('Vinyle', 'Vinyl'),
        'hardwood': Bi('Bois franc', 'Hardwood'),
        'carpet': Bi('Tapis', 'Carpet'),
      };
      final product = p.choice('product');
      return Computed(
        [
          EstimateLine.compute(
            materialId: 'floor.$product',
            label: names[product]!,
            net: p.q('area'),
            waste: p.pct('waste'),
            packageSize: p.maybe('boxCoverage'),
            packageLabel: product == 'carpet' ? _roll : _box,
            formula: _areaWaste,
          ),
          if (p.maybe('underlayCoverage') != null)
            EstimateLine.compute(
              materialId: 'floor.underlay',
              label: const Bi('Sous-couche', 'Underlay'),
              net: p.q('area'),
              waste: p.pct('waste'),
              packageSize: p.maybe('underlayCoverage'),
              packageLabel: _roll,
              formula: _areaWaste,
            ),
        ],
        warnings: [
          if (product == 'carpet')
            const Bi(
              'Tapis : la largeur du rouleau, les joints et le sens du poil exigent un plan de pose.',
              'Carpet: roll width, seams and pile direction require a layout plan.',
            ),
        ],
      );
    },
  ),
  Calculator(
    id: 'tile',
    name: const Bi('Céramique', 'Ceramic tile'),
    family: Family.floors,
    params: [
      areaParam(
        'area',
        'Surface à carreler',
        'Area to tile',
        plan: PlanMeasure.floorArea,
      ),
      lengthParam(
        'tileLength',
        'Longueur réelle du carreau',
        'Actual tile length',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'tileWidth',
        'Largeur réelle du carreau',
        'Actual tile width',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'joint',
        'Largeur du joint',
        'Joint width',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        fallback: ('1/8', Unit.inch),
        allowZero: true,
        source: ParamSource.hypothesis,
      ),
      lengthParam(
        'tileThickness',
        'Épaisseur du carreau (pour le coulis)',
        'Tile thickness (for grout)',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        optional: true,
        source: ParamSource.manufacturer,
      ),
      const ParamSpec.count(
        'tilesPerBox',
        Bi('Carreaux par boîte', 'Tiles per box'),
        optional: true,
        source: ParamSource.manufacturer,
      ),
      coverageParam(
        'mortarCoverage',
        'Colle : surface par sac',
        'Mortar: coverage per bag',
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final area = p.q('area'),
          l = p.q('tileLength'),
          w = p.q('tileWidth'),
          j = p.q('joint');
      final module = (l + j) * (w + j);
      final depth = p.maybe('tileThickness');
      return Computed([
        EstimateLine.compute(
          materialId: 'tile.unit',
          label: const Bi('Carreaux', 'Tiles'),
          net: area / module,
          waste: p.pct('waste'),
          packageSize: p.maybe('tilesPerBox'),
          packageLabel: _box,
          formula: const Bi(
            'surface ÷ ((longueur + joint) × (largeur + joint)) × (1 + pertes)',
            'area ÷ ((length + joint) × (width + joint)) × (1 + waste)',
          ),
          assumptions: const [
            Bi(
              'Calcul par surface; un plan de pose peut exiger davantage de coupes.',
              'Area-based; a layout plan may require more cuts.',
            ),
          ],
        ),
        if (depth != null && !j.isZero)
          EstimateLine.compute(
            materialId: 'tile.grout',
            label: const Bi(
              'Coulis (volume des joints)',
              'Grout (joint volume)',
            ),
            net: (area - area.scale(((l * w) / module).si)) * depth,
            waste: p.pct('waste'),
            formula: const Bi(
              'surface × part des joints × épaisseur × (1 + pertes)',
              'area × joint share × thickness × (1 + waste)',
            ),
            assumptions: const [
              Bi(
                'Joints remplis sur toute l’épaisseur du carreau.',
                'Joints filled over the full tile thickness.',
              ),
            ],
          ),
        if (p.maybe('mortarCoverage') != null)
          EstimateLine.compute(
            materialId: 'tile.mortar',
            label: const Bi('Colle à carrelage', 'Tile mortar'),
            net: area,
            waste: p.pct('waste'),
            packageSize: p.maybe('mortarCoverage'),
            packageLabel: _bag,
            formula: _areaWaste,
            assumptions: const [_byProduct],
          ),
      ]);
    },
  ),
  Calculator(
    id: 'transitions',
    name: const Bi('Transitions et seuils', 'Transitions'),
    family: Family.floors,
    params: [
      const ParamSpec.count(
        'count',
        Bi('Nombre de passages', 'Number of openings'),
      ),
      lengthParam(
        'width',
        'Largeur par passage',
        'Width per opening',
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        source: ParamSource.manufacturer,
      ),
    ],
    compute: (p) => Computed([
      EstimateLine.fromCuts(
        materialId: 'floor.transition',
        label: const Bi('Moulures de transition', 'Transition strips'),
        pieces: List.filled(p.count('count'), p.q('width')),
        stock: p.q('stock'),
        kerf: defaultKerf,
        formula: const Bi('nombre × largeur', 'count × width'),
      ),
    ]),
  ),

  // --------------------------------------------------------- Murs et plafonds
  Calculator(
    id: 'drywall',
    name: const Bi('Gypse', 'Drywall'),
    family: Family.wallsCeilings,
    params: [
      areaParam(
        'area',
        'Surface brute',
        'Gross area',
        plan: PlanMeasure.wallGrossArea,
      ),
      areaParam(
        'openings',
        'Ouvertures',
        'Openings',
        fallback: ('0', Unit.squareFoot),
        allowZero: true,
        plan: PlanMeasure.wallOpeningArea,
      ),
      const ParamSpec.flag(
        'deduct',
        Bi(
          'Déduire les ouvertures (plan de coupe disponible)',
          'Deduct openings (cut layout available)',
        ),
      ),
      const ParamSpec.count('layers', Bi('Couches', 'Layers'), fallback: 1),
      lengthParam(
        'sheetLength',
        'Longueur de feuille',
        'Sheet length',
        fallback: ('8', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'sheetWidth',
        'Largeur de feuille',
        'Sheet width',
        fallback: ('4', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      const ParamSpec.count(
        'screwsPerSheet',
        Bi('Vis par feuille', 'Screws per sheet'),
        optional: true,
        source: ParamSource.manufacturer,
      ),
      const ParamSpec.count(
        'screwsPerBox',
        Bi('Vis par boîte', 'Screws per box'),
        optional: true,
        source: ParamSource.manufacturer,
      ),
      coverageParam(
        'compoundCoverage',
        'Composé à joints : surface par contenant',
        'Joint compound: coverage per container',
      ),
      coverageParam(
        'tapeCoverage',
        'Ruban : surface de gypse par rouleau',
        'Tape: drywall area per roll',
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final net = netArea(p);
      final base = (p.flag('deduct') ? net : p.q('area')).scale(
        p.count('layers'),
      );
      final sheet = p.q('sheetLength') * p.q('sheetWidth');
      final sheets = EstimateLine.compute(
        materialId: 'drywall.sheet',
        label: const Bi('Feuilles de gypse', 'Drywall sheets'),
        net: base,
        waste: p.pct('waste'),
        packageSize: sheet,
        packageLabel: _sheet,
        formula: const Bi(
          'surface × couches × (1 + pertes) ÷ surface d’une feuille',
          'area × layers × (1 + waste) ÷ sheet area',
        ),
        assumptions: [
          p.flag('deduct')
              ? const Bi(
                  'Ouvertures déduites à votre demande.',
                  'Openings deducted at your request.',
                )
              : const Bi(
                  'Ouvertures non déduites : les découpes proviennent de feuilles entières.',
                  'Openings not deducted: cut-outs come from full sheets.',
                ),
        ],
      );
      return Computed([
        sheets,
        if (p.maybe('screwsPerSheet') != null)
          EstimateLine.compute(
            materialId: 'drywall.screw',
            label: const Bi('Vis à gypse', 'Drywall screws'),
            net: Quantity.count(sheets.packages! * p.count('screwsPerSheet')),
            packageSize: p.maybe('screwsPerBox'),
            packageLabel: _box,
            formula: const Bi(
              'feuilles achetées × vis par feuille',
              'purchased sheets × screws per sheet',
            ),
          ),
        // La finition ne porte que sur la dernière couche visible.
        for (final (key, id, label, pack) in const [
          (
            'compoundCoverage',
            'drywall.compound',
            Bi('Composé à joints', 'Joint compound'),
            _can,
          ),
          (
            'tapeCoverage',
            'drywall.tape',
            Bi('Ruban à joints', 'Joint tape'),
            _roll,
          ),
        ])
          if (p.maybe(key) != null)
            EstimateLine.compute(
              materialId: id,
              label: label,
              net: net,
              waste: p.pct('waste'),
              packageSize: p.maybe(key),
              packageLabel: pack,
              formula: _netWaste,
              assumptions: const [_byProduct],
            ),
      ]);
    },
  ),
  Calculator(
    id: 'paint',
    name: const Bi('Peinture et apprêt', 'Paint & primer'),
    family: Family.wallsCeilings,
    params: [
      areaParam(
        'area',
        'Surface brute',
        'Gross area',
        plan: PlanMeasure.wallGrossArea,
      ),
      openingsParam(),
      const ParamSpec.count(
        'coats',
        Bi('Couches de peinture', 'Paint coats'),
        fallback: 2,
      ),
      const ParamSpec.count(
        'primerCoats',
        Bi('Couches d’apprêt', 'Primer coats'),
        fallback: 0,
        allowZero: true,
      ),
      const ParamSpec.quantity(
        'spread',
        Bi('Rendement', 'Spread rate'),
        imperial: Unit.squareFootPerUsGallon,
        metric: Unit.squareMetrePerLitre,
        dimension: Dimension.spread,
        fallback: ('350', Unit.squareFootPerUsGallon),
        source: ParamSource.manufacturer,
      ),
      const ParamSpec.quantity(
        'canSize',
        Bi('Format du contenant', 'Container size'),
        imperial: Unit.usGallon,
        metric: Unit.litre,
        dimension: Dimension.volume,
        optional: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(0),
    ],
    compute: (p) {
      final net = netArea(p);
      EstimateLine coat(String id, Bi label, int coats) => EstimateLine.compute(
        materialId: id,
        label: label,
        net: net.scale(coats) / p.q('spread'),
        waste: p.pct('waste'),
        packageSize: p.maybe('canSize'),
        packageLabel: _can,
        formula: const Bi(
          '(surface − ouvertures) × couches ÷ rendement × (1 + pertes)',
          '(area − openings) × coats ÷ spread rate × (1 + waste)',
        ),
        assumptions: const [
          Bi(
            'Rendement de 350 pi²/gal US proposé par défaut : remplacez-le par celui du produit.',
            'Default spread rate of 350 ft²/US gal: replace it with the product’s own.',
          ),
        ],
      );
      return Computed([
        coat('paint.finish', const Bi('Peinture', 'Paint'), p.count('coats')),
        if (p.count('primerCoats') > 0)
          coat(
            'paint.primer',
            const Bi('Apprêt', 'Primer'),
            p.count('primerCoats'),
          ),
      ]);
    },
  ),
  Calculator(
    id: 'suspended_ceiling',
    name: const Bi('Plafond suspendu', 'Suspended ceiling'),
    family: Family.wallsCeilings,
    params: [
      lengthParam('length', 'Longueur de la pièce', 'Room length'),
      lengthParam('width', 'Largeur de la pièce', 'Room width'),
      const ParamSpec.choice(
        'module',
        Bi('Module', 'Module'),
        choices: {
          '2x4': Bi('2 × 4 pi', '2 × 4 ft'),
          '2x2': Bi('2 × 2 pi', '2 × 2 ft'),
        },
        fallback: '2x4',
      ),
      const ParamSpec.count(
        'tilesPerBox',
        Bi('Tuiles par boîte', 'Tiles per box'),
        optional: true,
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'mainStock',
        'Longueur d’un té principal',
        'Main tee length',
        fallback: ('12', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'angleStock',
        'Longueur d’une cornière',
        'Wall angle length',
        fallback: ('10', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final l = p.q('length'), w = p.q('width');
      final two = Quantity.of(2, Unit.foot), four = Quantity.of(4, Unit.foot);
      final small = p.choice('module') == '2x2';
      // Tés principaux parallèles à la longueur, à 4 pi d'axe en axe.
      int cells(Quantity d, Quantity m) => ceilInt((d / m).si);
      final bays = cells(w, four), mains = bays - 1;
      final crossLines = cells(l, two) - 1;
      final cross4 = crossLines * bays;
      final tiles = small
          ? cells(l, two) * cells(w, two)
          : cells(l, two) * bays;
      EstimateLine units(String id, Bi label, int n, Bi f, {Quantity? pack}) =>
          EstimateLine.compute(
            materialId: id,
            label: label,
            net: Quantity.count(n),
            waste: p.pct('waste'),
            packageSize: pack,
            packageLabel: pack == null ? null : _box,
            formula: f,
          );
      return Computed(
        [
          units(
            'ceiling.tile.${p.choice('module')}',
            const Bi('Tuiles de plafond', 'Ceiling tiles'),
            tiles,
            const Bi(
              'modules entiers ou coupés en longueur × en largeur',
              'full or cut modules, length × width',
            ),
            pack: p.maybe('tilesPerBox'),
          ),
          if (mains > 0)
            EstimateLine.fromCuts(
              materialId: 'ceiling.main',
              label: const Bi('Tés principaux', 'Main tees'),
              pieces: [
                for (var i = 0; i < mains; i++)
                  ...splitRun(l, p.q('mainStock')),
              ],
              stock: p.q('mainStock'),
              kerf: defaultKerf,
              formula: const Bi(
                '(travées de 4 pi − 1) × longueur',
                '(4 ft bays − 1) × length',
              ),
            ),
          if (cross4 > 0)
            units(
              'ceiling.cross4',
              const Bi('Tés secondaires de 4 pi', '4 ft cross tees'),
              cross4,
              const Bi(
                'lignes aux 2 pi × travées de 4 pi',
                'lines every 2 ft × 4 ft bays',
              ),
            ),
          if (small)
            units(
              'ceiling.cross2',
              const Bi('Tés secondaires de 2 pi', '2 ft cross tees'),
              cells(l, two) * bays,
              const Bi('un par module de 2 × 4 pi', 'one per 2 × 4 ft module'),
            ),
          EstimateLine.fromCuts(
            materialId: 'ceiling.angle',
            label: const Bi('Cornières murales', 'Wall angle'),
            pieces: [
              for (final s in [l, l, w, w]) ...splitRun(s, p.q('angleStock')),
            ],
            stock: p.q('angleStock'),
            kerf: defaultKerf,
            formula: const Bi('périmètre', 'perimeter'),
          ),
        ],
        warnings: const [
          Bi(
            'Grille commencée au mur, sans centrage des rives; suspentes et luminaires non comptés.',
            'Grid starts at the wall, borders not centred; hangers and fixtures not counted.',
          ),
        ],
      );
    },
  ),

  // ---------------------------------------------------------------- Finitions
  Calculator(
    id: 'baseboard',
    name: const Bi('Plinthes', 'Baseboards'),
    family: Family.trim,
    params: [
      lengthParam(
        'perimeter',
        'Périmètre',
        'Perimeter',
        plan: PlanMeasure.perimeter,
      ),
      lengthParam(
        'openings',
        'Largeur des ouvertures au sol',
        'Width of floor-level openings',
        fallback: ('0', Unit.foot),
        allowZero: true,
        plan: PlanMeasure.floorOpeningWidth,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        optional: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final net = p.q('perimeter') - p.q('openings');
      if (net.isNegative) {
        throw const EngineException(
          'openings_exceed_perimeter',
          Bi(
            'Les ouvertures dépassent le périmètre.',
            'Openings exceed the perimeter.',
          ),
          field: 'openings',
        );
      }
      return Computed([
        EstimateLine.compute(
          materialId: 'trim.baseboard',
          label: const Bi('Plinthes', 'Baseboards'),
          net: net,
          waste: p.pct('waste'),
          packageSize: p.maybe('stock'),
          packageLabel: _length,
          formula: const Bi(
            '(périmètre − ouvertures au sol) × (1 + pertes)',
            '(perimeter − floor openings) × (1 + waste)',
          ),
          assumptions: const [
            Bi(
              'Largeur des cadrages non déduite.',
              'Casing width not deducted.',
            ),
          ],
        ),
      ]);
    },
  ),
  Calculator(
    id: 'casing',
    name: const Bi('Cadrages de portes et fenêtres', 'Door & window casing'),
    family: Family.trim,
    params: [
      const ParamSpec.count(
        'doors',
        Bi('Portes', 'Doors'),
        fallback: 1,
        allowZero: true,
      ),
      lengthParam(
        'doorWidth',
        'Largeur de porte',
        'Door width',
        fallback: ('30', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'doorHeight',
        'Hauteur de porte',
        'Door height',
        fallback: ('80', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      const ParamSpec.count(
        'doorFaces',
        Bi('Faces par porte', 'Faces per door'),
        fallback: 2,
      ),
      const ParamSpec.count(
        'windows',
        Bi('Fenêtres', 'Windows'),
        fallback: 0,
        allowZero: true,
      ),
      lengthParam(
        'windowWidth',
        'Largeur de fenêtre',
        'Window width',
        fallback: ('36', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'windowHeight',
        'Hauteur de fenêtre',
        'Window height',
        fallback: ('48', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      ...casingCommonParams,
    ],
    compute: (p) => casingLines([
      for (var i = 0; i < p.count('doors') * p.count('doorFaces'); i++)
        (p.q('doorWidth'), p.q('doorHeight'), false),
      for (var i = 0; i < p.count('windows'); i++)
        (p.q('windowWidth'), p.q('windowHeight'), true),
    ], p),
  ),
  Calculator(
    id: 'molding',
    name: const Bi('Moulures linéaires', 'Linear moldings'),
    family: Family.trim,
    params: [
      lengthParam(
        'perimeter',
        'Longueur totale',
        'Total length',
        plan: PlanMeasure.perimeter,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        optional: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(10),
    ],
    compute: (p) => Computed([
      _linear(
        p,
        'trim.molding',
        const Bi('Moulures', 'Moldings'),
        p.q('perimeter'),
      ),
    ]),
  ),

  // ----------------------------------------------------------------- Ossature
  Calculator(
    id: 'wall_framing',
    name: const Bi('Ossature de mur', 'Wall framing'),
    family: Family.framing,
    status: ResultStatus.nonCertified,
    params: [
      lengthParam('length', 'Longueur du mur', 'Wall length'),
      lengthParam(
        'height',
        'Hauteur du mur',
        'Wall height',
        fallback: ('8', Unit.foot),
      ),
      const ParamSpec.count(
        'corners',
        Bi('Coins et intersections', 'Corners and intersections'),
        fallback: 2,
        allowZero: true,
      ),
      const ParamSpec.count(
        'doors',
        Bi('Portes', 'Doors'),
        fallback: 0,
        allowZero: true,
      ),
      lengthParam(
        'doorWidth',
        'Ouverture brute de porte : largeur',
        'Door rough opening width',
        fallback: ('32', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'doorHeight',
        'Ouverture brute de porte : hauteur',
        'Door rough opening height',
        fallback: ('82', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      const ParamSpec.count(
        'windows',
        Bi('Fenêtres', 'Windows'),
        fallback: 0,
        allowZero: true,
      ),
      lengthParam(
        'windowWidth',
        'Ouverture brute de fenêtre : largeur',
        'Window rough opening width',
        fallback: ('36', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'windowHeight',
        'Ouverture brute de fenêtre : hauteur',
        'Window rough opening height',
        fallback: ('48', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
      ),
      lengthParam(
        'windowSill',
        'Hauteur d’allège',
        'Sill height',
        fallback: ('34', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.centimetre,
        allowZero: true,
      ),
      ...framingCommonParams,
    ],
    compute: quickFraming,
  ),
  Calculator(
    id: 'furring',
    name: const Bi('Fourrures', 'Furring strips'),
    family: Family.framing,
    params: [
      lengthParam('run', 'Longueur d’une rangée', 'Row length'),
      lengthParam('span', 'Dimension à couvrir', 'Dimension to cover'),
      lengthParam(
        'spacing',
        'Entraxe',
        'Spacing (on centre)',
        fallback: ('16', Unit.inch),
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.hypothesis,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        fallback: ('8', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final rows = ceilInt((p.q('span') / p.q('spacing')).si) + 1;
      return Computed([
        EstimateLine.fromCuts(
          materialId: 'framing.furring',
          label: const Bi('Fourrures', 'Furring strips'),
          pieces: [
            for (var i = 0; i < rows; i++)
              ...splitRun(p.q('run'), p.q('stock')),
          ],
          stock: p.q('stock'),
          kerf: defaultKerf,
          extra: p.pct('waste'),
          formula: Bi(
            '(plafond(dimension ÷ entraxe) + 1) = $rows rangées × longueur',
            '(ceil(dimension ÷ spacing) + 1) = $rows rows × length',
          ),
        ),
      ]);
    },
  ),
  Calculator(
    id: 'sheathing',
    name: const Bi(
      'Panneaux (OSB, contreplaqué)',
      'Sheathing panels (OSB, plywood)',
    ),
    family: Family.framing,
    params: [
      areaParam(
        'area',
        'Surface brute',
        'Gross area',
        plan: PlanMeasure.floorArea,
      ),
      lengthParam(
        'sheetLength',
        'Longueur de panneau',
        'Panel length',
        fallback: ('8', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'sheetWidth',
        'Largeur utile de panneau',
        'Net panel width',
        fallback: ('4', Unit.foot),
        source: ParamSource.manufacturer,
      ),
      wasteParam(10),
    ],
    compute: (p) => Computed([
      EstimateLine.compute(
        materialId: 'framing.sheathing',
        label: const Bi('Panneaux', 'Panels'),
        net: p.q('area'),
        waste: p.pct('waste'),
        packageSize: p.q('sheetLength') * p.q('sheetWidth'),
        packageLabel: _sheet,
        formula: _areaWaste,
        assumptions: const [
          Bi(
            'Épaisseur et fixation non déterminées : selon plan ou fabricant.',
            'Thickness and fastening not determined: per plan or manufacturer.',
          ),
        ],
      ),
    ]),
  ),

  // ---------------------------------------------------------------- Isolation
  Calculator(
    id: 'insulation',
    name: const Bi(
      'Isolant (laine ou panneaux)',
      'Insulation (batts or boards)',
    ),
    family: Family.insulation,
    params: [
      areaParam(
        'area',
        'Surface brute',
        'Gross area',
        plan: PlanMeasure.wallGrossArea,
      ),
      openingsParam(),
      const ParamSpec.count('layers', Bi('Couches', 'Layers'), fallback: 1),
      const ParamSpec.percent(
        'framing',
        Bi('Part occupée par l’ossature', 'Framing fraction'),
        fallback: 0,
      ),
      coverageParam(
        'packCoverage',
        'Surface couverte par paquet',
        'Coverage per package',
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final f = p.pct('framing');
      if (f >= _one) {
        throw const EngineException(
          'out_of_range',
          Bi(
            'La part d’ossature doit être inférieure à 100 %.',
            'Framing fraction must be below 100%.',
          ),
          field: 'framing',
        );
      }
      return Computed([
        EstimateLine.compute(
          materialId: 'insulation.main',
          label: const Bi('Isolant', 'Insulation'),
          net: netArea(p).scale(p.count('layers')).scale(_one - f),
          waste: p.pct('waste'),
          packageSize: p.maybe('packCoverage'),
          packageLabel: _bundle,
          formula: const Bi(
            '(surface − ouvertures) × couches × (1 − ossature) × (1 + pertes)',
            '(area − openings) × layers × (1 − framing) × (1 + waste)',
          ),
          assumptions: const [
            Bi(
              'Résistance thermique et assemblage non vérifiés.',
              'Thermal resistance and assembly not checked.',
            ),
          ],
        ),
      ]);
    },
  ),
  Calculator(
    id: 'membrane',
    name: const Bi(
      'Membrane, pare-air ou pare-vapeur',
      'Membrane, air or vapour barrier',
    ),
    family: Family.insulation,
    params: [
      areaParam(
        'area',
        'Surface à couvrir',
        'Area to cover',
        plan: PlanMeasure.wallGrossArea,
      ),
      lengthParam(
        'rollWidth',
        'Largeur du rouleau',
        'Roll width',
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'rollLength',
        'Longueur du rouleau',
        'Roll length',
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'overlap',
        'Chevauchement',
        'Overlap',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        allowZero: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final useful = p.q('rollWidth') - p.q('overlap');
      if (useful.si.signum <= 0) {
        throw const EngineException(
          'invalid_overlap',
          Bi(
            'Le chevauchement dépasse la largeur du rouleau.',
            'Overlap exceeds the roll width.',
          ),
          field: 'overlap',
        );
      }
      return Computed([
        EstimateLine.compute(
          materialId: 'insulation.membrane',
          label: const Bi('Membrane', 'Membrane'),
          net: p.q('area'),
          waste: p.pct('waste'),
          packageSize: useful * p.q('rollLength'),
          packageLabel: _roll,
          formula: const Bi(
            'surface × (1 + pertes) ÷ ((largeur − chevauchement) × longueur)',
            'area × (1 + waste) ÷ ((width − overlap) × length)',
          ),
          assumptions: const [
            Bi(
              'Position dans l’assemblage à valider; rubans et scellants non comptés.',
              'Position within the assembly to be validated; tapes and sealants not counted.',
            ),
          ],
        ),
      ]);
    },
  ),

  // -------------------------------------------------------------------- Béton
  Calculator(
    id: 'concrete_slab',
    name: const Bi('Dalle de béton', 'Concrete slab'),
    family: Family.concrete,
    params: [
      areaParam(
        'area',
        'Surface de la dalle',
        'Slab area',
        plan: PlanMeasure.floorArea,
      ),
      lengthParam(
        'thickness',
        'Épaisseur',
        'Thickness',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.approvedPlan,
      ),
      ..._concreteParams,
    ],
    status: ResultStatus.nonCertified,
    compute: (p) => Computed(
      _concrete(
        p,
        p.q('area') * p.q('thickness'),
        const Bi(
          'surface × épaisseur × (1 + pertes)',
          'area × thickness × (1 + waste)',
        ),
      ),
    ),
  ),
  Calculator(
    id: 'concrete_linear',
    name: const Bi('Semelle ou mur de béton', 'Concrete footing or wall'),
    family: Family.concrete,
    status: ResultStatus.nonCertified,
    params: [
      lengthParam(
        'length',
        'Longueur développée',
        'Developed length',
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'width',
        'Largeur ou épaisseur',
        'Width or thickness',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'height',
        'Hauteur',
        'Height',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'formFaces',
        Bi('Faces coffrées', 'Formed faces'),
        fallback: 2,
        allowZero: true,
      ),
      ..._concreteParams,
    ],
    compute: (p) => Computed([
      ..._concrete(
        p,
        p.q('length') * p.q('width') * p.q('height'),
        const Bi(
          'longueur × largeur × hauteur × (1 + pertes)',
          'length × width × height × (1 + waste)',
        ),
      ),
      if (p.count('formFaces') > 0)
        EstimateLine.compute(
          materialId: 'concrete.formwork',
          label: const Bi('Surface de coffrage', 'Formwork area'),
          net: (p.q('length') * p.q('height')).scale(p.count('formFaces')),
          formula: const Bi(
            'longueur × hauteur × faces',
            'length × height × faces',
          ),
          assumptions: const [
            Bi(
              'Bouts non comptés; étaiement non dimensionné.',
              'Ends not counted; bracing not designed.',
            ),
          ],
        ),
    ]),
  ),
  Calculator(
    id: 'aggregate',
    name: const Bi('Granulats et remblai', 'Aggregates & fill'),
    family: Family.concrete,
    params: [
      areaParam('area', 'Surface', 'Area', plan: PlanMeasure.floorArea),
      lengthParam(
        'thickness',
        'Épaisseur compactée',
        'Compacted thickness',
        imperial: Unit.inch,
        metric: Unit.millimetre,
      ),
      const ParamSpec.percent(
        'compaction',
        Bi('Foisonnement ou compaction', 'Compaction allowance'),
        fallback: 0,
      ),
      const ParamSpec.quantity(
        'density',
        Bi('Masse volumique en vrac', 'Loose bulk density'),
        imperial: Unit.kilogramPerCubicMetre,
        metric: Unit.kilogramPerCubicMetre,
        dimension: Dimension.density,
        optional: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(5),
    ],
    compute: (p) {
      final volume = (p.q('area') * p.q('thickness')).scale(
        _one + p.pct('compaction'),
      );
      const f = Bi(
        'surface × épaisseur × (1 + compaction) × (1 + pertes)',
        'area × thickness × (1 + compaction) × (1 + waste)',
      );
      final density = p.maybe('density');
      return Computed(
        [
          EstimateLine.compute(
            materialId: 'aggregate.volume',
            label: const Bi('Granulats (volume)', 'Aggregates (volume)'),
            net: volume,
            waste: p.pct('waste'),
            formula: f,
          ),
        ],
        warnings: [
          if (density != null)
            Bi(
              'Équivalent en masse : ${formatRational((volume.scale(_one + p.pct('waste')) * density).inUnit(Unit.tonne), decimals: 2, separator: ',')} t.',
              'Mass equivalent: ${formatRational((volume.scale(_one + p.pct('waste')) * density).inUnit(Unit.tonne), decimals: 2)} t.',
            ),
        ],
      );
    },
  ),
  Calculator(
    id: 'rebar',
    name: const Bi('Armature (inventaire)', 'Rebar (takeoff)'),
    family: Family.concrete,
    status: ResultStatus.nonCertified,
    params: [
      const ParamSpec.count(
        'bars',
        Bi('Nombre de barres', 'Number of bars'),
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'length',
        'Longueur par barre, recouvrements compris',
        'Length per bar, laps included',
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        source: ParamSource.manufacturer,
      ),
      wasteParam(0),
    ],
    compute: (p) => Computed([
      EstimateLine.fromCuts(
        materialId: 'concrete.rebar',
        label: const Bi('Barres d’armature', 'Rebar'),
        pieces: List.filled(p.count('bars'), p.q('length')),
        stock: p.q('stock'),
        kerf: Quantity.zero(Dimension.linear),
        extra: p.pct('waste'),
        formula: const Bi('nombre × longueur', 'count × length'),
      ),
    ]),
  ),

  // ---------------------------------------------------------------- Extérieur
  Calculator(
    id: 'roofing',
    name: const Bi('Toiture', 'Roofing'),
    family: Family.exterior,
    params: [
      areaParam(
        'area',
        'Surface projetée au sol, débords compris',
        'Plan-projected area, overhangs included',
      ),
      const ParamSpec.count(
        'rise',
        Bi('Pente : élévation (sur 12)', 'Slope: rise (in 12)'),
        allowZero: true,
      ),
      coverageParam(
        'bundleCoverage',
        'Bardeaux : surface par paquet',
        'Shingles: coverage per bundle',
      ),
      coverageParam(
        'underlayCoverage',
        'Sous-toiture : surface utile par rouleau',
        'Underlayment: net coverage per roll',
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final slope = rat(p.count('rise')) / rat(12);
      final factor = sqrtRational(_one + slope * slope);
      final area = p.q('area').scale(factor);
      const f = Bi(
        'surface projetée × √(1 + (élévation ÷ 12)²) × (1 + pertes)',
        'projected area × √(1 + (rise ÷ 12)²) × (1 + waste)',
      );
      return Computed(
        [
          EstimateLine.compute(
            materialId: 'roof.shingle',
            label: const Bi('Revêtement de toiture', 'Roof covering'),
            net: area,
            waste: p.pct('waste'),
            packageSize: p.maybe('bundleCoverage'),
            packageLabel: _bundle,
            formula: f,
          ),
          if (p.maybe('underlayCoverage') != null)
            EstimateLine.compute(
              materialId: 'roof.underlay',
              label: const Bi('Sous-toiture', 'Underlayment'),
              net: area,
              waste: p.pct('waste'),
              packageSize: p.maybe('underlayCoverage'),
              packageLabel: _roll,
              formula: f,
            ),
        ],
        warnings: const [
          Bi(
            'Pente uniforme supposée; faîtières, noues, solins et ventilation non comptés.',
            'Uniform slope assumed; ridges, valleys, flashing and ventilation not counted.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'siding',
    name: const Bi('Revêtement extérieur', 'Siding'),
    family: Family.exterior,
    params: [
      areaParam('area', 'Surface brute des façades', 'Gross façade area'),
      areaParam(
        'openings',
        'Ouvertures à déduire',
        'Openings to deduct',
        fallback: ('0', Unit.squareFoot),
        allowZero: true,
      ),
      coverageParam(
        'boxCoverage',
        'Surface utile par boîte',
        'Net coverage per box',
      ),
      wasteParam(10),
    ],
    compute: (p) => Computed(
      [
        EstimateLine.compute(
          materialId: 'siding.main',
          label: const Bi('Revêtement extérieur', 'Siding'),
          net: netArea(p),
          waste: p.pct('waste'),
          packageSize: p.maybe('boxCoverage'),
          packageLabel: _box,
          formula: _netWaste,
        ),
      ],
      warnings: const [
        Bi(
          'Coins, départs, moulures en J et fixations non comptés.',
          'Corners, starters, J-trim and fasteners not counted.',
        ),
      ],
    ),
  ),
  Calculator(
    id: 'eaves',
    name: const Bi(
      'Soffites, fascias et gouttières',
      'Soffits, fascia & gutters',
    ),
    family: Family.exterior,
    params: [
      lengthParam('length', 'Longueur d’avant-toit', 'Eave length'),
      lengthParam(
        'soffitDepth',
        'Profondeur du soffite',
        'Soffit depth',
        imperial: Unit.inch,
        metric: Unit.centimetre,
        optional: true,
      ),
      const ParamSpec.flag(
        'fascia',
        Bi('Compter les fascias', 'Include fascia'),
        fallback: true,
      ),
      const ParamSpec.flag(
        'gutter',
        Bi('Compter les gouttières', 'Include gutters'),
        fallback: true,
      ),
      lengthParam(
        'stock',
        'Longueur commerciale',
        'Stock length',
        optional: true,
        source: ParamSource.manufacturer,
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final depth = p.maybe('soffitDepth');
      return Computed(
        [
          if (depth != null)
            EstimateLine.compute(
              materialId: 'eaves.soffit',
              label: const Bi('Soffites', 'Soffits'),
              net: p.q('length') * depth,
              waste: p.pct('waste'),
              formula: const Bi(
                'longueur × profondeur × (1 + pertes)',
                'length × depth × (1 + waste)',
              ),
            ),
          if (p.flag('fascia'))
            _linear(
              p,
              'eaves.fascia',
              const Bi('Fascias', 'Fascia'),
              p.q('length'),
            ),
          if (p.flag('gutter'))
            _linear(
              p,
              'eaves.gutter',
              const Bi('Gouttières', 'Gutters'),
              p.q('length'),
            ),
        ],
        warnings: const [
          Bi(
            'Descentes, coins et supports non comptés; évacuation non dimensionnée.',
            'Downspouts, corners and hangers not counted; drainage not sized.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'decking',
    name: const Bi('Platelage de terrasse', 'Deck boards'),
    family: Family.exterior,
    status: ResultStatus.nonCertified,
    params: [
      lengthParam(
        'length',
        'Longueur dans le sens des planches',
        'Length along the boards',
      ),
      lengthParam(
        'width',
        'Largeur perpendiculaire',
        'Width across the boards',
      ),
      lengthParam(
        'boardWidth',
        'Largeur réelle d’une planche',
        'Actual board width',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        fallback: ('11/2', Unit.inch),
        source: ParamSource.manufacturer,
      ),
      lengthParam(
        'gap',
        'Espace entre planches',
        'Gap between boards',
        imperial: Unit.inch,
        metric: Unit.millimetre,
        allowZero: true,
        source: ParamSource.manufacturer,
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
      final gap = p.q('gap');
      final rows = ceilInt(
        ((p.q('width') + gap) / (p.q('boardWidth') + gap)).si,
      );
      return Computed(
        [
          EstimateLine.fromCuts(
            materialId: 'deck.board',
            label: const Bi('Planches de terrasse', 'Deck boards'),
            pieces: [
              for (var i = 0; i < rows; i++)
                ...splitRun(p.q('length'), p.q('stock')),
            ],
            stock: p.q('stock'),
            kerf: defaultKerf,
            extra: p.pct('waste'),
            formula: Bi(
              'plafond((largeur + espace) ÷ (planche + espace)) = $rows rangées',
              'ceil((width + gap) ÷ (board + gap)) = $rows rows',
            ),
          ),
        ],
        warnings: const [
          Bi(
            'Structure, fondations et garde-corps exclus.',
            'Structure, foundations and guards excluded.',
          ),
        ],
      );
    },
  ),
  Calculator(
    id: 'stairs',
    name: const Bi('Escalier (inventaire)', 'Stairs (takeoff)'),
    family: Family.exterior,
    status: ResultStatus.nonCertified,
    params: [
      const ParamSpec.count(
        'risers',
        Bi('Contremarches au plan', 'Risers on plan'),
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'treads',
        Bi('Marches au plan', 'Treads on plan'),
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'width',
        'Largeur de l’escalier',
        'Stair width',
        imperial: Unit.inch,
        metric: Unit.centimetre,
        source: ParamSource.approvedPlan,
      ),
      const ParamSpec.count(
        'stringers',
        Bi('Limons au plan', 'Stringers on plan'),
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'stringerLength',
        'Longueur d’un limon',
        'Stringer length',
        source: ParamSource.approvedPlan,
      ),
    ],
    compute: (p) {
      EstimateLine l(String id, Bi label, String key, String of) =>
          EstimateLine.compute(
            materialId: id,
            label: label,
            net: p.q(of).scale(p.count(key)),
            formula: const Bi('nombre × longueur', 'count × length'),
          );
      return Computed([
        l('stairs.tread', const Bi('Marches', 'Treads'), 'treads', 'width'),
        l(
          'stairs.riser',
          const Bi('Contremarches', 'Risers'),
          'risers',
          'width',
        ),
        l(
          'stairs.stringer',
          const Bi('Limons', 'Stringers'),
          'stringers',
          'stringerLength',
        ),
      ]);
    },
  ),

  // --------------------------------------------------- Inventaires techniques
  Calculator(
    id: 'technical_run',
    name: const Bi('Tuyaux, câbles et conduits', 'Pipes, cables & ducts'),
    family: Family.technical,
    status: ResultStatus.nonCertified,
    params: [
      const ParamSpec.choice(
        'trade',
        Bi('Réseau', 'Network'),
        choices: {
          'plumbing': Bi('Plomberie', 'Plumbing'),
          'electrical': Bi('Électricité', 'Electrical'),
          'hvac': Bi('CVC', 'HVAC'),
        },
        fallback: 'plumbing',
      ),
      lengthParam(
        'length',
        'Longueur totale des tracés au plan',
        'Total run length on plan',
        source: ParamSource.approvedPlan,
      ),
      lengthParam(
        'stock',
        'Longueur par rouleau ou barre',
        'Length per coil or bar',
        optional: true,
        source: ParamSource.manufacturer,
      ),
      const ParamSpec.count(
        'devices',
        Bi('Appareils ou raccords au plan', 'Fixtures or fittings on plan'),
        fallback: 0,
        allowZero: true,
        source: ParamSource.approvedPlan,
      ),
      wasteParam(10),
    ],
    compute: (p) {
      final t = p.choice('trade');
      return Computed(
        [
          _linear(p, 'technical.$t.run', switch (t) {
            'plumbing' => const Bi('Tuyauterie', 'Piping'),
            'electrical' => const Bi('Câblage', 'Cabling'),
            _ => const Bi('Conduits', 'Ducting'),
          }, p.q('length')),
          if (p.count('devices') > 0)
            EstimateLine.compute(
              materialId: 'technical.$t.device',
              label: const Bi('Appareils et raccords', 'Fixtures and fittings'),
              net: p.q('devices'),
              formula: const Bi('compte au plan', 'count on plan'),
            ),
        ],
        warnings: const [
          Bi(
            'Inventaire seulement : diamètres, calibres, protections et débits ne sont pas dimensionnés.',
            'Takeoff only: diameters, gauges, protection and flow are not sized.',
          ),
        ],
      );
    },
  ),
  ...moreCalculators,
]);

final Map<String, Calculator> _byId = {for (final c in catalog) c.id: c};

Calculator calculatorById(String id) =>
    _byId[id] ??
    (throw EngineException(
      'unknown_calculator',
      Bi('Calculateur inconnu : $id.', 'Unknown calculator: $id.'),
    ));

EstimateLine _linear(Params p, String id, Bi label, Quantity net) =>
    EstimateLine.compute(
      materialId: id,
      label: label,
      net: net,
      waste: p.pct('waste'),
      packageSize: p.maybe('stock'),
      packageLabel: _length,
      formula: const Bi(
        'longueur × (1 + pertes) ÷ longueur commerciale',
        'length × (1 + waste) ÷ stock length',
      ),
    );

/// Paramètres de cadrage communs au calcul rapide et au plan.
final List<ParamSpec> casingCommonParams = [
  lengthParam(
    'allowance',
    'Surplus de coupe par pièce',
    'Cutting allowance per piece',
    fallback: ('2', Unit.inch),
    imperial: Unit.inch,
    metric: Unit.centimetre,
    allowZero: true,
    source: ParamSource.hypothesis,
  ),
  lengthParam(
    'stock',
    'Longueur commerciale',
    'Stock length',
    fallback: ('8', Unit.foot),
    source: ParamSource.manufacturer,
  ),
];

/// [faces] : (largeur, hauteur, quatre côtés).
Computed casingLines(List<(Quantity, Quantity, bool)> faces, Params p) {
  if (faces.isEmpty) {
    throw const EngineException(
      'nothing_to_compute',
      Bi('Aucune ouverture à cadrer.', 'No opening to trim.'),
    );
  }
  final extra = p.q('allowance');
  return Computed([
    EstimateLine.fromCuts(
      materialId: 'trim.casing',
      label: const Bi('Cadrages', 'Casing'),
      pieces: [
        for (final (w, h, four) in faces) ...[
          h + extra,
          h + extra,
          w + extra,
          if (four) w + extra,
        ],
      ],
      stock: p.q('stock'),
      kerf: defaultKerf,
      formula: const Bi(
        'porte : 2 × hauteur + largeur; fenêtre : 2 × (hauteur + largeur); + surplus par pièce',
        'door: 2 × height + width; window: 2 × (height + width); + allowance per piece',
      ),
    ),
  ]);
}

final List<ParamSpec> _concreteParams = [
  const ParamSpec.quantity(
    'bagYield',
    Bi('Rendement d’un sac (volume)', 'Yield per bag (volume)'),
    imperial: Unit.cubicFoot,
    metric: Unit.litre,
    dimension: Dimension.volume,
    optional: true,
    source: ParamSource.manufacturer,
  ),
  wasteParam(5),
];

List<EstimateLine> _concrete(Params p, Quantity volume, Bi formula) => [
  EstimateLine.compute(
    materialId: 'concrete.mix',
    label: const Bi('Béton', 'Concrete'),
    net: volume,
    waste: p.pct('waste'),
    packageSize: p.maybe('bagYield'),
    packageLabel: _bag,
    formula: formula,
    assumptions: const [
      Bi(
        'Résistance, armature et préparation du sol selon plan validé.',
        'Strength, reinforcement and soil preparation per approved plan.',
      ),
    ],
  ),
];
