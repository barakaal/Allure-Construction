import 'package:meta/meta.dart';

import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

part 'items_more.dart';

enum ItemCategory {
  kitchen(Bi('Cuisine', 'Kitchen')),
  bathroom(Bi('Salle de bain', 'Bathroom')),
  electrical(Bi('Électricité et éclairage', 'Electrical & lighting')),
  plumbing(Bi('Plomberie', 'Plumbing')),
  comfort(Bi('Chauffage, climatisation et air', 'Heating, cooling & air')),
  utility(Bi('Buanderie et technique', 'Laundry & utility')),
  living(Bi('Salon', 'Living room')),
  dining(Bi('Salle à manger', 'Dining room')),
  bedroom(Bi('Chambre', 'Bedroom')),
  office(Bi('Bureau', 'Office')),
  storage(Bi('Rangement et escaliers', 'Storage & stairs')),
  decor(Bi('Décoration', 'Decor')),
  outdoor(Bi('Extérieur', 'Outdoor'));

  const ItemCategory(this.label);
  final Bi label;
}

/// Façon dont un objet se pose.
enum Mount {
  /// Au sol, dos au mur s'il est assez près.
  floor,

  /// Au sol, n'importe où (tapis, table de salle à manger…).
  free,

  /// Fixé à un mur, à une hauteur donnée.
  wall,

  /// Suspendu au plafond.
  ceiling,

  /// Sur le meuble situé dessous, sinon au sol.
  surface,
}

/// Volume simple d'un modèle, en fractions de la boîte de l'objet :
/// x de gauche à droite, y de la façade (0) au dos (1), z du bas au haut.
@immutable
class ItemPart {
  const ItemPart(
    this.x0,
    this.x1,
    this.y0,
    this.y1,
    this.z0,
    this.z1, {
    this.color,
    this.round = false,
    this.top = 1,
    this.outline,
    this.lift = (0, 0),
  });
  final double x0, x1, y0, y1, z0, z1;

  /// ARGB; `null` = couleur principale, modifiable par l'utilisateur.
  final int? color;

  /// Section elliptique au lieu de rectangulaire.
  final bool round;

  /// Échelle de la face supérieure (cônes, abat-jour, coussins).
  final double top;

  /// Section convexe antihoraire, en fractions de la boîte de l'objet.
  final List<(double, double)>? outline;

  /// Dénivelé d'un bord à l'autre selon x et y, en fractions de la hauteur.
  final (double, double) lift;
}

/// Modèle générique du catalogue. Les dimensions sont des valeurs de départ
/// modifiables : elles ne décrivent aucun produit précis.
@immutable
class ItemType {
  const ItemType(
    this.id,
    this.name,
    this.category,
    this.inches,
    this.parts, {
    this.mount = Mount.floor,
    this.elevation = 0,
    this.color = 0xFFF2F2EF,
    this.tag,
  });
  final String id;
  final Bi name;
  final ItemCategory category;

  /// Largeur, profondeur, hauteur en pouces.
  final (num, num, num) inches;

  /// Hauteur du bas au-dessus du plancher, en pouces.
  final num elevation;
  final Mount mount;
  final int color;
  final List<ItemPart> parts;

  /// Symbole de plan pour un objet trop petit pour être dessiné à l'échelle.
  final String? tag;

  Quantity get width => Quantity.of('${inches.$1}', Unit.inch);
  Quantity get depth => Quantity.of('${inches.$2}', Unit.inch);
  Quantity get height => Quantity.of('${inches.$3}', Unit.inch);
  Quantity get bottom => Quantity.of('$elevation', Unit.inch);
}

const _wood = 0xFFA9764A;
const _oak = 0xFFD2AC78;
const _dark = 0xFF33383E;
const _black = 0xFF1E2226;
const _steel = 0xFFBFC6CC;
const _white = 0xFFF7F7F5;
const _ceramic = 0xFFFDFDFD;
const _stone = 0xFFDAD6CE;
const _water = 0xFF9FD0E2;
const _glass = 0x669CCBE0;
const _linen = 0xFFF1ECE2;
const _green = 0xFF5E8F57;
const _brass = 0xFFC9A24B;
const _glow = 0xFFFFE9B0;

ItemPart _b(
  double x0,
  double x1,
  double y0,
  double y1,
  double z0,
  double z1, [
  int? c,
  double top = 1,
]) => ItemPart(x0, x1, y0, y1, z0, z1, color: c, top: top);

ItemPart _o(
  double x0,
  double x1,
  double y0,
  double y1,
  double z0,
  double z1, [
  int? c,
  double top = 1,
]) => ItemPart(x0, x1, y0, y1, z0, z1, color: c, round: true, top: top);

/// Quatre pattes de section [t] jusqu'à [z].
List<ItemPart> _legs(double z, [int? c, double tx = 0.06, double ty = 0.08]) =>
    [
      _b(0, tx, 0, ty, 0, z, c),
      _b(1 - tx, 1, 0, ty, 0, z, c),
      _b(0, tx, 1 - ty, 1, 0, z, c),
      _b(1 - tx, 1, 1 - ty, 1, 0, z, c),
    ];

/// Caisson de cuisine : plinthe, [doors] portes, poignées et comptoir.
List<ItemPart> _base(int doors, {bool counter = true}) => [
  _b(0, 1, .14, 1, 0, .1, _dark),
  _b(0, 1, .05, 1, .1, counter ? .96 : 1),
  for (var i = 0; i < doors; i++) ...[
    _b(
      i / doors + .015,
      (i + 1) / doors - .015,
      .03,
      .05,
      .12,
      counter ? .94 : .98,
    ),
    _b(
      (i + .5) / doors - .12 / doors,
      (i + .5) / doors + .12 / doors,
      .005,
      .03,
      .84,
      .86,
      _steel,
    ),
  ],
  if (counter) _b(0, 1, 0, 1, .96, 1, _stone),
];

/// Tiroirs empilés en façade.
List<ItemPart> _drawers(int rows, int cols, double z0, double z1) => [
  for (var r = 0; r < rows; r++)
    for (var c = 0; c < cols; c++) ...[
      _b(
        c / cols + .02,
        (c + 1) / cols - .02,
        0,
        .04,
        z0 + (z1 - z0) * r / rows + .01,
        z0 + (z1 - z0) * (r + 1) / rows - .01,
      ),
      _b(
        (c + .4) / cols,
        (c + .6) / cols,
        -.03,
        0,
        z0 + (z1 - z0) * (r + .5) / rows - .01,
        z0 + (z1 - z0) * (r + .5) / rows + .01,
        _brass,
      ),
    ],
];

List<ItemPart> _sofa(int seats) => [
  _b(0, 1, .05, 1, .08, .42),
  _b(0, 1, .74, 1, .42, 1),
  _b(0, .09, .03, .95, .42, .7),
  _b(.91, 1, .03, .95, .42, .7),
  for (var i = 0; i < seats; i++) ...[
    _b(
      .095 + .81 * i / seats,
      .085 + .81 * (i + 1) / seats,
      .03,
      .74,
      .42,
      .55,
      null,
      .97,
    ),
    _b(
      .1 + .81 * i / seats,
      .08 + .81 * (i + 1) / seats,
      .62,
      .76,
      .55,
      .93,
      null,
      .95,
    ),
  ],
  _b(.03, .07, .1, .16, 0, .08, _wood),
  _b(.93, .97, .1, .16, 0, .08, _wood),
];

List<ItemPart> _bed(int pillows) => [
  _b(0, 1, .97, 1, 0, 1, _wood),
  _b(0, 1, 0, .97, .1, .3, _wood),
  _b(.02, .98, .01, .97, .3, .52, _white),
  _b(.0, 1, .0, .68, .32, .56),
  _b(.0, 1, .6, .7, .56, .59, _linen),
  for (var i = 0; i < pillows; i++)
    _b((i + .1) / pillows, (i + .9) / pillows, .76, .94, .52, .64, _white, .85),
];

List<ItemPart> _plate(List<ItemPart> face) => [
  _b(0, 1, .4, 1, 0, 1, _white),
  ...face,
];

/// Catalogue de la maison : construction, appareils, meubles et décoration.
final List<ItemType> itemCatalog = List.unmodifiable([
  // ---------------------------------------------------------------- Cuisine
  ItemType(
    'base_cabinet',
    const Bi('Armoire basse et comptoir', 'Base cabinet with counter'),
    ItemCategory.kitchen,
    (24, 25, 36),
    _base(2),
  ),
  ItemType(
    'drawer_cabinet',
    const Bi('Armoire à tiroirs et comptoir', 'Drawer cabinet with counter'),
    ItemCategory.kitchen,
    (18, 25, 36),
    [
      _b(0, 1, .14, 1, 0, .1, _dark),
      _b(0, 1, .05, 1, .1, .96),
      ..._drawers(3, 1, .12, .95),
      _b(0, 1, 0, 1, .96, 1, _stone),
    ],
  ),
  ItemType(
    'sink_cabinet',
    const Bi('Évier de cuisine sur armoire', 'Kitchen sink cabinet'),
    ItemCategory.kitchen,
    (36, 25, 36),
    [
      ..._base(2),
      _b(.12, .88, .16, .78, 1, 1.004, _steel),
      _b(.15, .49, .2, .74, 1.004, 1.007, 0xFF8E979E),
      _b(.51, .85, .2, .74, 1.004, 1.007, 0xFF8E979E),
      _o(.47, .53, .82, .9, 1, 1.28, _steel),
      _b(.48, .52, .45, .88, 1.26, 1.3, _steel),
    ],
  ),
  ItemType(
    'counter',
    const Bi('Comptoir seul', 'Countertop only'),
    ItemCategory.kitchen,
    (48, 25, 1.5),
    [_b(0, 1, 0, 1, 0, 1)],
    elevation: 34.5,
    color: _stone,
  ),
  ItemType(
    'island',
    const Bi('Îlot de cuisine', 'Kitchen island'),
    ItemCategory.kitchen,
    (72, 38, 36),
    [
      _b(.03, .97, .1, .66, 0, .1, _dark),
      _b(.02, .98, .06, .7, .1, .95),
      for (var i = 0; i < 3; i++) ...[
        _b(.04 + .31 * i, .33 + .31 * i, .04, .06, .13, .92),
        _b(.13 + .31 * i, .24 + .31 * i, .02, .04, .82, .84, _brass),
      ],
      _b(0, 1, 0, 1, .95, 1, _stone),
    ],
    mount: Mount.free,
    color: 0xFF3F5B6E,
  ),
  ItemType(
    'upper_cabinet',
    const Bi('Armoire haute', 'Wall cabinet'),
    ItemCategory.kitchen,
    (30, 13, 30),
    [
      _b(0, 1, .06, 1, 0, 1),
      _b(.015, .49, 0, .06, .02, .98),
      _b(.51, .985, 0, .06, .02, .98),
      _b(.44, .46, -.06, 0, .06, .2, _steel),
      _b(.54, .56, -.06, 0, .06, .2, _steel),
    ],
    mount: Mount.wall,
    elevation: 54,
  ),
  ItemType(
    'pantry',
    const Bi('Garde-manger', 'Pantry cabinet'),
    ItemCategory.kitchen,
    (30, 25, 84),
    [
      _b(0, 1, .12, 1, 0, .04, _dark),
      _b(0, 1, .05, 1, .04, 1),
      for (final x in [.015, .51])
        for (final z in [.05, .58]) ...[
          _b(x, x + .475, .02, .05, z, z == .05 ? .57 : .985),
          _b(
            x == .51 ? .53 : .45,
            x == .51 ? .55 : .47,
            0,
            .02,
            z == .05 ? .42 : .62,
            z == .05 ? .52 : .72,
            _steel,
          ),
        ],
    ],
  ),
  ItemType(
    'fridge',
    const Bi('Réfrigérateur', 'Refrigerator'),
    ItemCategory.kitchen,
    (33, 31, 70),
    [
      _b(0, 1, .1, 1, .02, 1, _dark),
      _b(.01, .495, .02, .1, .4, .99),
      _b(.505, .99, .02, .1, .4, .99),
      _b(.01, .99, .02, .1, .04, .39),
      _b(.45, .47, -.02, .02, .5, .9, _dark),
      _b(.53, .55, -.02, .02, .5, .9, _dark),
      _b(.2, .8, -.02, .02, .34, .355, _dark),
    ],
    color: _steel,
  ),
  ItemType(
    'range',
    const Bi('Cuisinière', 'Range'),
    ItemCategory.kitchen,
    (30, 27, 36),
    [
      _b(0, 1, .06, 1, 0, .97),
      _b(.04, .96, .03, .06, .2, .76, _black),
      _b(.12, .88, 0, .03, .78, .8, _steel),
      _b(0, 1, .03, .06, .82, .97, _dark),
      for (var i = 0; i < 5; i++)
        _b(.12 + .17 * i, .18 + .17 * i, .01, .03, .87, .92, _steel),
      _b(0, 1, .03, 1, .97, 1, _black),
      for (final x in [.1, .56])
        for (final y in [.14, .56])
          _o(x, x + .34, y, y + .36, 1, 1.005, 0xFF5A6067),
    ],
    color: _steel,
  ),
  ItemType(
    'hood',
    const Bi('Hotte de cuisine', 'Range hood'),
    ItemCategory.kitchen,
    (30, 20, 30),
    [_b(0, 1, 0, 1, 0, .2), _b(.3, .7, .5, 1, .2, 1)],
    mount: Mount.wall,
    elevation: 62,
    color: _steel,
  ),
  ItemType(
    'dishwasher',
    const Bi('Lave-vaisselle', 'Dishwasher'),
    ItemCategory.kitchen,
    (24, 25, 36),
    [
      _b(0, 1, .14, 1, 0, .1, _dark),
      _b(0, 1, .06, 1, .1, .96),
      _b(.02, .98, .03, .06, .12, .94),
      _b(.15, .85, 0, .03, .84, .86, _dark),
      _b(0, 1, 0, 1, .96, 1, _stone),
    ],
    color: _steel,
  ),
  ItemType(
    'microwave',
    const Bi('Micro-ondes', 'Microwave'),
    ItemCategory.kitchen,
    (20, 15, 12),
    [
      _b(0, 1, .05, 1, 0, 1),
      _b(.04, .72, 0, .05, .1, .9, _black),
      _b(.78, .96, 0, .05, .1, .9, _dark),
    ],
    mount: Mount.surface,
    color: _steel,
  ),

  // ---------------------------------------------------------- Salle de bain
  ItemType(
    'toilet',
    const Bi('Toilette', 'Toilet'),
    ItemCategory.bathroom,
    (18, 28, 30),
    [
      _o(.22, .78, .2, .85, 0, .4, null, 1.15),
      _o(.06, .94, 0, .78, .4, .52),
      _o(.2, .8, .1, .6, .52, .525, _water),
      _o(.06, .94, .0, .76, .525, .555, _white),
      _b(.02, .98, .72, 1, .5, .96),
      _b(0, 1, .7, 1, .96, 1),
      _b(.08, .2, .69, .7, .86, .9, _steel),
    ],
    color: _ceramic,
  ),
  ItemType(
    'vanity',
    const Bi('Meuble-lavabo', 'Vanity with sink'),
    ItemCategory.bathroom,
    (30, 21, 34),
    [
      ..._base(2),
      _o(.22, .78, .18, .74, 1, 1.03, _ceramic),
      _o(.27, .73, .24, .68, 1.03, 1.035, _water),
      _o(.47, .53, .8, .88, 1, 1.2, _steel),
      _b(.48, .52, .56, .86, 1.18, 1.21, _steel),
    ],
    color: 0xFF6F8796,
  ),
  ItemType(
    'vanity_double',
    const Bi('Meuble-lavabo double', 'Double vanity'),
    ItemCategory.bathroom,
    (60, 21, 34),
    [
      ..._base(4),
      for (final x in [.0, .5]) ...[
        _o(x + .11, x + .39, .18, .74, 1, 1.03, _ceramic),
        _o(x + .135, x + .365, .24, .68, 1.03, 1.035, _water),
        _o(x + .235, x + .265, .8, .88, 1, 1.2, _steel),
        _b(x + .24, x + .26, .56, .86, 1.18, 1.21, _steel),
      ],
    ],
    color: 0xFF6F8796,
  ),
  ItemType(
    'pedestal_sink',
    const Bi('Lavabo sur colonne', 'Pedestal sink'),
    ItemCategory.bathroom,
    (24, 19, 34),
    [
      _o(.36, .64, .45, .9, 0, .8),
      _b(0, 1, 0, 1, .8, 1),
      _o(.14, .86, .1, .72, 1, 1.005, _water),
      _o(.46, .54, .82, .92, 1, 1.18, _steel),
      _b(.47, .53, .55, .9, 1.16, 1.19, _steel),
    ],
    color: _ceramic,
  ),
  ItemType(
    'bathtub',
    const Bi('Baignoire', 'Bathtub'),
    ItemCategory.bathroom,
    (60, 30, 20),
    [
      _b(0, 1, 0, 1, 0, .94),
      _b(0, 1, 0, .1, .94, 1),
      _b(0, 1, .9, 1, .94, 1),
      _b(0, .06, .1, .9, .94, 1),
      _b(.94, 1, .1, .9, .94, 1),
      _b(.06, .94, .1, .9, .94, .945, _water),
      _b(.94, .98, .45, .55, 1, 1.5, _steel),
      _b(.86, .96, .46, .54, 1.45, 1.5, _steel),
    ],
    color: _ceramic,
  ),
  ItemType(
    'freestanding_tub',
    const Bi('Baignoire îlot', 'Freestanding tub'),
    ItemCategory.bathroom,
    (66, 32, 23),
    [
      _o(.06, .94, .1, .9, 0, .95, null, 1.13),
      _o(.0, 1, 0, 1, .95, 1),
      _o(.06, .94, .1, .9, 1, 1.004, _water),
    ],
    mount: Mount.free,
    color: _ceramic,
  ),
  ItemType(
    'shower',
    const Bi('Douche vitrée', 'Glass shower'),
    ItemCategory.bathroom,
    (36, 36, 80),
    [
      _b(0, 1, 0, 1, 0, .05, _ceramic),
      _o(.45, .55, .45, .55, .05, .052, _steel),
      _b(0, 1, 0, .015, .05, .95, _glass),
      _b(0, .015, .015, 1, .05, .95, _glass),
      _b(.985, 1, .015, 1, .05, .95, _glass),
      _b(.48, .52, .96, 1, .5, .98, _steel),
      _o(.36, .64, .6, .88, .95, .97, _steel),
      _b(.48, .52, .74, .98, .97, .98, _steel),
    ],
  ),
  ItemType(
    'mirror',
    const Bi('Miroir', 'Mirror'),
    ItemCategory.bathroom,
    (24, 1.5, 32),
    [_b(0, 1, .3, 1, 0, 1), _b(.05, .95, 0, .3, .04, .96, 0xFFCFE3EC)],
    mount: Mount.wall,
    elevation: 40,
    color: _brass,
  ),
  ItemType(
    'medicine_cabinet',
    const Bi('Pharmacie', 'Medicine cabinet'),
    ItemCategory.bathroom,
    (20, 5, 26),
    [_b(0, 1, .15, 1, 0, 1), _b(.02, .98, 0, .15, .02, .98, 0xFFCFE3EC)],
    mount: Mount.wall,
    elevation: 44,
  ),
  ItemType(
    'towel_bar',
    const Bi('Porte-serviettes', 'Towel bar'),
    ItemCategory.bathroom,
    (24, 4, 20),
    [
      _b(0, 1, .2, .4, .94, 1, _steel),
      _b(0, .03, .4, 1, .94, 1, _steel),
      _b(.97, 1, .4, 1, .94, 1, _steel),
      _b(.2, .8, .05, .6, 0, .98),
    ],
    mount: Mount.wall,
    elevation: 28,
    color: 0xFFB9CBD0,
  ),

  // ------------------------------------------------------------ Électricité
  ItemType(
    'outlet',
    const Bi('Prise de courant', 'Outlet'),
    ItemCategory.electrical,
    (2.75, 1, 4.5),
    _plate([
      for (final z in [.14, .54]) ...[
        _b(.2, .8, .1, .4, z, z + .32),
        _b(.34, .4, 0, .1, z + .12, z + .24, _black),
        _b(.6, .66, 0, .1, z + .12, z + .24, _black),
      ],
    ]),
    mount: Mount.wall,
    elevation: 12,
    tag: 'P',
  ),
  ItemType(
    'outlet_gfci',
    const Bi('Prise différentielle (DDFT)', 'GFCI outlet'),
    ItemCategory.electrical,
    (2.75, 1, 4.5),
    _plate([
      _b(.2, .8, .1, .4, .12, .88),
      _b(.4, .6, 0, .1, .44, .49, 0xFFC0392B),
      _b(.4, .6, 0, .1, .51, .56, _black),
      for (final z in [.2, .68]) ...[
        _b(.34, .4, 0, .1, z, z + .12, _black),
        _b(.6, .66, 0, .1, z, z + .12, _black),
      ],
    ]),
    mount: Mount.wall,
    elevation: 42,
    tag: 'PD',
  ),
  ItemType(
    'outlet_240',
    const Bi('Prise 240 V', '240 V outlet'),
    ItemCategory.electrical,
    (4.5, 1.5, 4.5),
    _plate([_o(.2, .8, .1, .4, .2, .8, _dark)]),
    mount: Mount.wall,
    elevation: 6,
    tag: '240',
  ),
  ItemType(
    'outlet_data',
    const Bi('Prise réseau et télé', 'Data and TV jack'),
    ItemCategory.electrical,
    (2.75, 1, 4.5),
    _plate([
      _b(.35, .65, .2, .4, .25, .42, _black),
      _b(.35, .65, .2, .4, .58, .75, _black),
    ]),
    mount: Mount.wall,
    elevation: 12,
    tag: 'R',
  ),
  ItemType(
    'switch',
    const Bi('Interrupteur', 'Light switch'),
    ItemCategory.electrical,
    (2.75, 1, 4.5),
    _plate([_b(.28, .72, 0, .4, .22, .78)]),
    mount: Mount.wall,
    elevation: 46,
    tag: 'S',
  ),
  ItemType(
    'switch_dimmer',
    const Bi('Gradateur', 'Dimmer switch'),
    ItemCategory.electrical,
    (2.75, 1, 4.5),
    _plate([
      _b(.24, .56, 0, .4, .22, .78),
      _b(.64, .74, 0, .4, .4, .55, _steel),
    ]),
    mount: Mount.wall,
    elevation: 46,
    tag: 'G',
  ),
  ItemType(
    'panel',
    const Bi('Panneau électrique', 'Electrical panel'),
    ItemCategory.electrical,
    (15, 4, 32),
    [
      _b(0, 1, .1, 1, 0, 1),
      _b(.08, .92, 0, .1, .05, .95, 0xFF8B959D),
      _b(.78, .84, -.08, 0, .46, .54, _black),
    ],
    mount: Mount.wall,
    elevation: 36,
    color: 0xFF9AA4AC,
    tag: 'E',
  ),
  ItemType(
    'recessed_light',
    const Bi('Luminaire encastré', 'Recessed light'),
    ItemCategory.electrical,
    (6, 6, 1),
    [_o(0, 1, 0, 1, .4, 1, _white), _o(.14, .86, .14, .86, 0, .4)],
    mount: Mount.ceiling,
    color: _glow,
    tag: 'L',
  ),
  ItemType(
    'ceiling_light',
    const Bi('Plafonnier', 'Ceiling light'),
    ItemCategory.electrical,
    (14, 14, 5),
    [_o(.1, .9, .1, .9, .8, 1, _steel), _o(.08, .92, .08, .92, 0, .8)],
    mount: Mount.ceiling,
    color: _glow,
    tag: 'L',
  ),
  ItemType(
    'pendant',
    const Bi('Suspension', 'Pendant light'),
    ItemCategory.electrical,
    (14, 14, 36),
    [
      _o(.42, .58, .42, .58, .97, 1, _dark),
      _b(.49, .51, .49, .51, .3, .97, _dark),
      _o(0, 1, 0, 1, .03, .3, null, .3),
      _o(.32, .68, .32, .68, 0, .1, _glow),
    ],
    mount: Mount.ceiling,
    color: _dark,
    tag: 'L',
  ),
  ItemType(
    'ceiling_fan',
    const Bi('Ventilateur de plafond', 'Ceiling fan'),
    ItemCategory.electrical,
    (52, 52, 14),
    [
      _o(.45, .55, .45, .55, .9, 1, _dark),
      _b(.49, .51, .49, .51, .5, .9, _dark),
      _b(0, 1, .44, .56, .42, .46),
      _b(.44, .56, 0, 1, .46, .5),
      _o(.41, .59, .41, .59, .3, .56, _dark),
      _o(.42, .58, .42, .58, .06, .3, _glow),
    ],
    mount: Mount.ceiling,
    color: _wood,
  ),
  ItemType(
    'sconce',
    const Bi('Applique murale', 'Wall sconce'),
    ItemCategory.electrical,
    (6, 6, 12),
    [
      _b(.35, .65, .85, 1, .3, .7, _brass),
      _b(.45, .55, .5, .85, .4, .5, _brass),
      _o(.1, .9, 0, .7, .45, 1, null, .75),
    ],
    mount: Mount.wall,
    elevation: 62,
    color: _glow,
    tag: 'A',
  ),
  ItemType(
    'smoke_detector',
    const Bi('Avertisseur de fumée', 'Smoke alarm'),
    ItemCategory.electrical,
    (6, 6, 2),
    [_o(0, 1, 0, 1, .4, 1), _o(.2, .8, .2, .8, 0, .4)],
    mount: Mount.ceiling,
    color: _white,
    tag: 'F',
  ),
  ItemType(
    'thermostat',
    const Bi('Thermostat', 'Thermostat'),
    ItemCategory.electrical,
    (4, 1, 4),
    [_b(0, 1, .3, 1, 0, 1), _b(.12, .88, 0, .3, .2, .88, _dark)],
    mount: Mount.wall,
    elevation: 58,
    color: _white,
    tag: 'T',
  ),

  // ------------------------------------------------- Chauffage, ventilation
  ItemType(
    'baseboard_heater',
    const Bi('Plinthe chauffante', 'Baseboard heater'),
    ItemCategory.comfort,
    (48, 3, 6),
    [_b(0, 1, .2, 1, .1, 1), _b(.02, .98, 0, .2, .3, .8, 0xFFDDE1E4)],
    mount: Mount.wall,
    elevation: 1,
  ),
  ItemType(
    'radiator',
    const Bi('Radiateur', 'Radiator'),
    ItemCategory.comfort,
    (32, 5, 24),
    [for (var i = 0; i < 10; i++) _b(i / 10 + .01, i / 10 + .085, 0, 1, 0, 1)],
    mount: Mount.wall,
    elevation: 5,
  ),
  ItemType(
    'heat_pump',
    const Bi('Thermopompe murale', 'Mini-split head'),
    ItemCategory.comfort,
    (33, 9, 12),
    [_b(0, 1, .06, 1, .1, 1), _b(.04, .96, 0, .5, 0, .1, 0xFFCCD3D8)],
    mount: Mount.wall,
    elevation: 78,
  ),
  ItemType(
    'floor_register',
    const Bi('Grille de plancher', 'Floor register'),
    ItemCategory.comfort,
    (12, 4, .5),
    [
      _b(0, 1, 0, 1, 0, .6),
      for (var i = 0; i < 6; i++)
        _b(.08 + .15 * i, .15 + .15 * i, .2, .8, .6, 1, _black),
    ],
    color: 0xFF8B7B66,
  ),
  ItemType(
    'exhaust_fan',
    const Bi('Ventilateur d’extraction', 'Exhaust fan'),
    ItemCategory.comfort,
    (11, 11, 2),
    [
      _b(0, 1, 0, 1, .3, 1),
      for (var i = 0; i < 4; i++)
        _b(.1, .9, .12 + .2 * i, .2 + .2 * i, 0, .3, 0xFFB8C0C6),
    ],
    mount: Mount.ceiling,
    color: _white,
    tag: 'V',
  ),
  ItemType(
    'fireplace',
    const Bi('Foyer', 'Fireplace'),
    ItemCategory.comfort,
    (54, 16, 48),
    [
      _b(0, .2, .1, 1, 0, .9),
      _b(.8, 1, .1, 1, 0, .9),
      _b(.2, .8, .1, 1, .62, .9),
      _b(.2, .8, .7, 1, 0, .62, _black),
      _b(.3, .7, .3, .55, .02, .12, _wood),
      _b(.36, .64, .36, .5, .12, .34, 0xFFFF9A3C, .4),
      _b(-.03, 1.03, 0, 1, .9, 1, _oak),
    ],
    color: 0xFFD8D3CA,
  ),

  // ------------------------------------------------------------- Buanderie
  ItemType(
    'washer',
    const Bi('Laveuse', 'Washer'),
    ItemCategory.utility,
    (27, 30, 38),
    [
      _b(0, 1, .04, 1, 0, 1),
      _b(.2, .8, .015, .04, .22, .7, _dark),
      _b(.28, .72, 0, .015, .3, .62, _water),
      _b(.06, .94, .02, .04, .84, .96, _dark),
    ],
  ),
  ItemType(
    'dryer',
    const Bi('Sécheuse', 'Dryer'),
    ItemCategory.utility,
    (27, 30, 38),
    [
      _b(0, 1, .04, 1, 0, 1),
      _b(.2, .8, .015, .04, .22, .7, _steel),
      _b(.28, .72, 0, .015, .3, .62, _dark),
      _b(.06, .94, .02, .04, .84, .96, _dark),
    ],
  ),
  ItemType(
    'laundry_sink',
    const Bi('Cuve de lavage', 'Utility sink'),
    ItemCategory.utility,
    (23, 22, 34),
    [
      ..._legs(.55, _steel),
      _b(0, 1, 0, 1, .55, 1),
      _b(.08, .92, .08, .82, 1, 1.004, _water),
      _b(.46, .54, .6, .95, 1.1, 1.16, _steel),
      _b(.46, .54, .87, .95, 1, 1.1, _steel),
    ],
  ),
  ItemType(
    'water_heater',
    const Bi('Chauffe-eau', 'Water heater'),
    ItemCategory.utility,
    (22, 22, 58),
    [
      _o(0, 1, 0, 1, .02, .96),
      _o(.1, .9, .1, .9, .96, 1, _steel),
      _o(.24, .32, .46, .54, 1, 1.12, 0xFFB87333),
      _o(.68, .76, .46, .54, 1, 1.12, 0xFFB87333),
    ],
    color: 0xFFE3E6E8,
  ),
  ItemType(
    'furnace',
    const Bi('Fournaise', 'Furnace'),
    ItemCategory.utility,
    (21, 29, 52),
    [
      _b(0, 1, 0, 1, 0, .8),
      _b(.08, .92, -.01, 0, .1, .4, _dark),
      _b(.1, .9, .15, .85, .8, 1, _steel),
    ],
    color: 0xFF9AA8B2,
  ),
  ItemType(
    'floor_drain',
    const Bi('Avaloir de sol', 'Floor drain'),
    ItemCategory.utility,
    (6, 6, .4),
    [_o(0, 1, 0, 1, 0, 1), _o(.25, .75, .25, .75, 1, 1.2, _black)],
    mount: Mount.free,
    color: _steel,
    tag: 'D',
  ),

  // ----------------------------------------------------------------- Salon
  ItemType(
    'sofa',
    const Bi('Canapé 3 places', '3-seat sofa'),
    ItemCategory.living,
    (84, 36, 33),
    _sofa(3),
    color: 0xFF6E8592,
  ),
  ItemType(
    'loveseat',
    const Bi('Causeuse', 'Loveseat'),
    ItemCategory.living,
    (60, 36, 33),
    _sofa(2),
    color: 0xFF6E8592,
  ),
  ItemType(
    'sectional',
    const Bi('Canapé d’angle', 'Sectional sofa'),
    ItemCategory.living,
    (104, 72, 33),
    [
      _b(0, 1, .52, 1, .08, .42),
      _b(.66, 1, 0, .52, .08, .42),
      _b(0, 1, .87, 1, .42, 1),
      _b(.94, 1, .0, .87, .42, 1),
      _b(0, .06, .5, .87, .42, .7),
      for (var i = 0; i < 3; i++)
        _b(.065 + .29 * i, .35 + .29 * i, .51, .86, .42, .55, null, .97),
      _b(.665, .935, .02, .5, .42, .55, null, .97),
    ],
    color: 0xFF8A8276,
  ),
  ItemType(
    'armchair',
    const Bi('Fauteuil', 'Armchair'),
    ItemCategory.living,
    (32, 34, 34),
    [
      _b(.04, .96, .05, 1, .16, .4),
      _b(0, .16, .05, .95, .2, .66),
      _b(.84, 1, .05, .95, .2, .66),
      _b(.1, .9, .76, 1, .4, 1, null, .94),
      _b(.17, .83, .03, .76, .4, .54, null, .96),
      ..._legs(.16, _wood),
    ],
    mount: Mount.free,
    color: 0xFFC58B4E,
  ),
  ItemType(
    'coffee_table',
    const Bi('Table basse', 'Coffee table'),
    ItemCategory.living,
    (48, 24, 17),
    [
      ..._legs(.88, _dark, .04, .07),
      _b(.03, .97, .06, .94, .3, .34, _dark),
      _b(0, 1, 0, 1, .88, 1),
    ],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'side_table',
    const Bi('Table d’appoint', 'Side table'),
    ItemCategory.living,
    (18, 18, 22),
    [
      _o(.25, .75, .25, .75, 0, .05, _dark),
      _o(.45, .55, .45, .55, .05, .94, _dark),
      _o(0, 1, 0, 1, .94, 1),
    ],
    mount: Mount.free,
    color: _oak,
  ),
  ItemType(
    'tv_stand',
    const Bi('Meuble télé', 'TV stand'),
    ItemCategory.living,
    (60, 16, 22),
    [
      ..._legs(.2, _dark, .03, .12),
      _b(0, 1, .06, 1, .2, 1),
      for (var i = 0; i < 3; i++)
        _b(.01 + .33 * i, .33 + .33 * i, .0, .06, .24, .94),
    ],
    color: _oak,
  ),
  ItemType(
    'tv',
    const Bi('Télévision murale', 'Wall-mounted TV'),
    ItemCategory.living,
    (56, 3, 32),
    [_b(0, 1, .2, 1, 0, 1), _b(.01, .99, 0, .2, .02, .98, 0xFF2F3E4C)],
    mount: Mount.wall,
    elevation: 36,
    color: _black,
  ),
  ItemType(
    'floor_lamp',
    const Bi('Lampadaire', 'Floor lamp'),
    ItemCategory.living,
    (16, 16, 60),
    [
      _o(.2, .8, .2, .8, 0, .02, _dark),
      _b(.48, .52, .48, .52, .02, .78, _dark),
      _o(0, 1, 0, 1, .76, 1, null, .7),
    ],
    color: _glow,
  ),

  // -------------------------------------------------------- Salle à manger
  ItemType(
    'dining_table',
    const Bi('Table à manger', 'Dining table'),
    ItemCategory.dining,
    (72, 38, 30),
    [..._legs(.94, null, .05, .1), _b(-.01, 1.01, -.02, 1.02, .94, 1)],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'round_table',
    const Bi('Table ronde', 'Round table'),
    ItemCategory.dining,
    (48, 48, 30),
    [
      _o(.25, .75, .25, .75, 0, .05, _dark),
      _o(.43, .57, .43, .57, .05, .94, _dark),
      _o(0, 1, 0, 1, .94, 1),
    ],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'dining_chair',
    const Bi('Chaise', 'Dining chair'),
    ItemCategory.dining,
    (18, 20, 34),
    [
      ..._legs(.48, _wood, .09, .08),
      _b(.02, .98, .02, .98, .46, .5, _wood),
      _b(.02, .98, .02, .92, .5, .57, null, .95),
      _b(.03, .1, .92, 1, .48, .98, _wood),
      _b(.9, .97, .92, 1, .48, .98, _wood),
      _b(.06, .94, .9, .98, .64, 1, null, .96),
    ],
    mount: Mount.free,
    color: 0xFF4F6470,
  ),
  ItemType(
    'bar_stool',
    const Bi('Tabouret de comptoir', 'Bar stool'),
    ItemCategory.dining,
    (16, 16, 26),
    [
      ..._legs(.92, _dark, .08, .08),
      _b(.04, .96, .04, .96, .28, .31, _dark),
      _o(0, 1, 0, 1, .92, 1),
    ],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'buffet',
    const Bi('Buffet', 'Sideboard'),
    ItemCategory.dining,
    (60, 18, 34),
    [
      ..._legs(.14, _dark, .03, .1),
      _b(0, 1, .05, 1, .14, 1),
      ..._drawers(1, 3, .72, .97),
      for (var i = 0; i < 3; i++)
        _b(i / 3 + .01, (i + 1) / 3 - .01, 0, .05, .17, .7),
    ],
    color: _wood,
  ),

  // --------------------------------------------------------------- Chambre
  ItemType(
    'bed_queen',
    const Bi('Lit grand format', 'Queen bed'),
    ItemCategory.bedroom,
    (62, 84, 44),
    _bed(2),
    color: 0xFF5F7F8C,
  ),
  ItemType(
    'bed_king',
    const Bi('Très grand lit', 'King bed'),
    ItemCategory.bedroom,
    (78, 84, 44),
    _bed(2),
    color: 0xFF7A6F86,
  ),
  ItemType(
    'bed_double',
    const Bi('Lit double', 'Double bed'),
    ItemCategory.bedroom,
    (56, 78, 42),
    _bed(2),
    color: 0xFFB2835A,
  ),
  ItemType(
    'bed_single',
    const Bi('Lit simple', 'Twin bed'),
    ItemCategory.bedroom,
    (41, 78, 40),
    _bed(1),
    color: 0xFF6E9A8D,
  ),
  ItemType(
    'crib',
    const Bi('Lit de bébé', 'Crib'),
    ItemCategory.bedroom,
    (54, 30, 40),
    [
      ..._legs(1, null, .05, .08),
      _b(.03, .97, .05, .95, .3, .42, _white),
      for (final y in [.02, .94]) _b(.05, .95, y, y + .04, .93, 1),
      for (var i = 1; i < 9; i++)
        for (final y in [.03, .95])
          _b(i / 9 - .008, i / 9 + .008, y, y + .02, .25, .93),
      _b(0, .04, .08, .92, .25, 1),
      _b(.96, 1, .08, .92, .25, 1),
    ],
    color: _oak,
  ),
  ItemType(
    'nightstand',
    const Bi('Table de chevet', 'Nightstand'),
    ItemCategory.bedroom,
    (20, 16, 24),
    [
      ..._legs(.2, _dark, .1, .1),
      _b(0, 1, .05, 1, .2, 1),
      ..._drawers(2, 1, .24, .97),
    ],
    color: _oak,
  ),
  ItemType(
    'dresser',
    const Bi('Commode', 'Dresser'),
    ItemCategory.bedroom,
    (56, 19, 34),
    [
      ..._legs(.1, _dark, .04, .1),
      _b(0, 1, .05, 1, .1, 1),
      ..._drawers(3, 2, .13, .97),
    ],
    color: _oak,
  ),
  ItemType(
    'wardrobe',
    const Bi('Garde-robe', 'Wardrobe'),
    ItemCategory.bedroom,
    (48, 24, 80),
    [
      _b(0, 1, .05, 1, 0, 1),
      _b(.01, .495, .02, .05, .04, .98),
      _b(.505, .99, .02, .05, .04, .98),
      _b(.46, .475, 0, .02, .42, .58, _brass),
      _b(.525, .54, 0, .02, .42, .58, _brass),
    ],
  ),

  // ---------------------------------------------------------------- Bureau
  ItemType(
    'desk',
    const Bi('Bureau', 'Desk'),
    ItemCategory.office,
    (55, 26, 29),
    [
      _b(0, .04, .05, .95, 0, .95, _dark),
      _b(.7, .98, .06, 1, .1, .95),
      for (final z in [.14, .54]) _b(.71, .97, .03, .06, z, z + .37),
      _b(0, 1, 0, 1, .95, 1),
    ],
    color: _oak,
  ),
  ItemType(
    'office_chair',
    const Bi('Chaise de bureau', 'Office chair'),
    ItemCategory.office,
    (25, 25, 40),
    [
      _b(.05, .95, .45, .55, .02, .07, _dark),
      _b(.45, .55, .05, .95, .02, .07, _dark),
      _o(.45, .55, .45, .55, .07, .42, _steel),
      _b(.12, .88, .1, .85, .42, .52),
      _b(.15, .85, .84, .94, .56, 1),
    ],
    mount: Mount.free,
    color: _black,
  ),
  ItemType(
    'computer',
    const Bi('Écran d’ordinateur', 'Computer monitor'),
    ItemCategory.office,
    (24, 8, 18),
    [
      _b(.3, .7, .2, 1, 0, .04, _steel),
      _b(.46, .54, .6, .75, .04, .4, _steel),
      _b(0, 1, .45, .6, .22, 1),
      _b(.02, .98, .42, .45, .26, .97, 0xFF3D5872),
    ],
    mount: Mount.surface,
    color: _black,
  ),
  ItemType(
    'bookcase',
    const Bi('Bibliothèque', 'Bookcase'),
    ItemCategory.office,
    (32, 12, 72),
    [
      _b(0, .04, 0, 1, 0, 1),
      _b(.96, 1, 0, 1, 0, 1),
      _b(.04, .96, .94, 1, 0, 1),
      for (var i = 0; i < 6; i++)
        _b(.04, .96, 0, .94, i / 5 * .97, i / 5 * .97 + .03),
      for (var i = 0; i < 5; i++)
        for (var j = 0; j < 4; j++)
          _b(
            .08 + .16 * j,
            .22 + .16 * j,
            .25,
            .85,
            i / 5 * .97 + .03,
            i / 5 * .97 + .11 + .02 * ((i + j) % 3),
            const [0xFFB5533C, 0xFF3F6F86, 0xFFD6A84B, 0xFF5E7F62][(i * 3 + j) %
                4],
          ),
    ],
    color: _oak,
  ),

  // ------------------------------------------------------------ Rangement
  ItemType(
    'closet',
    const Bi('Placard à portes coulissantes', 'Sliding-door closet'),
    ItemCategory.storage,
    (60, 25, 84),
    [
      _b(0, 1, .1, 1, 0, 1),
      _b(.01, .52, .05, .1, .02, .97),
      _b(.48, .99, 0, .05, .02, .97, 0xFFCFE3EC),
    ],
  ),
  ItemType(
    'shelf_wall',
    const Bi('Tablette murale', 'Wall shelf'),
    ItemCategory.storage,
    (36, 9, 10),
    [
      _b(0, 1, 0, 1, 0, .14),
      _b(.1, .16, .2, .7, .14, .9, 0xFFB5533C),
      _b(.17, .22, .2, .7, .14, .8, 0xFF3F6F86),
      _o(.68, .84, .25, .85, .14, .5, _white),
      _o(.64, .88, .15, .95, .5, 1, _green, .6),
    ],
    mount: Mount.wall,
    elevation: 56,
    color: _oak,
  ),
  ItemType(
    'bench',
    const Bi('Banc d’entrée', 'Entry bench'),
    ItemCategory.storage,
    (42, 16, 18),
    [
      ..._legs(.86, _dark, .05, .12),
      _b(.02, .98, .08, .92, .25, .3, _dark),
      _b(0, 1, 0, 1, .86, 1),
    ],
    color: _oak,
  ),
  ItemType(
    'coat_rack',
    const Bi('Crochets à manteaux', 'Coat hooks'),
    ItemCategory.storage,
    (30, 4, 5),
    [
      _b(0, 1, .7, 1, 0, 1),
      for (var i = 0; i < 5; i++)
        _b(.08 + .2 * i, .11 + .2 * i, 0, .7, .2, .5, _dark),
    ],
    mount: Mount.wall,
    elevation: 62,
    color: _oak,
  ),
  ItemType(
    'stairs',
    const Bi('Escalier droit', 'Straight stairs'),
    ItemCategory.storage,
    (36, 130, 108),
    [_b(0, 1, 0, 1, 0, 1)],
    mount: Mount.free,
    color: _oak,
  ),
  ItemType(
    'stairs_l',
    const Bi('Escalier à quart tournant', 'L-shaped stairs'),
    ItemCategory.storage,
    (84, 84, 108),
    [_b(0, 1, 0, 1, 0, 1)],
    color: _oak,
  ),
  ItemType(
    'stairs_u',
    const Bi('Escalier en U', 'U-shaped stairs'),
    ItemCategory.storage,
    (78, 96, 108),
    [_b(0, 1, 0, 1, 0, 1)],
    color: _oak,
  ),
  ItemType(
    'stairs_spiral',
    const Bi('Escalier en colimaçon', 'Spiral stairs'),
    ItemCategory.storage,
    (66, 66, 108),
    [_o(0, 1, 0, 1, 0, 1)],
    mount: Mount.free,
    color: _dark,
  ),
  ItemType(
    'column',
    const Bi('Colonne (volume)', 'Column (volume)'),
    ItemCategory.storage,
    (6, 6, 96),
    [_b(0, 1, 0, 1, 0, 1)],
    mount: Mount.free,
    color: _steel,
  ),

  // ----------------------------------------------------------- Décoration
  ItemType(
    'rug',
    const Bi('Tapis', 'Area rug'),
    ItemCategory.decor,
    (96, 60, .5),
    [_b(0, 1, 0, 1, 0, .8), _b(.05, .95, .08, .92, .8, 1, _linen)],
    mount: Mount.free,
    color: 0xFF9C5B4A,
  ),
  ItemType(
    'rug_round',
    const Bi('Tapis rond', 'Round rug'),
    ItemCategory.decor,
    (72, 72, .5),
    [_o(0, 1, 0, 1, 0, .8), _o(.1, .9, .1, .9, .8, 1, _linen)],
    mount: Mount.free,
    color: 0xFF567C87,
  ),
  ItemType(
    'plant',
    const Bi('Plante', 'Plant'),
    ItemCategory.decor,
    (22, 22, 48),
    [
      _o(.22, .78, .22, .78, 0, .3, null, 1.2),
      _o(.45, .55, .45, .55, .3, .55, _wood),
      _o(.12, .88, .12, .88, .45, .72, _green, .9),
      _o(.2, .8, .2, .8, .72, .9, 0xFF6FA367, .7),
      _o(.32, .68, .32, .68, .9, 1, 0xFF82B577, .4),
    ],
    color: 0xFFE4DED3,
  ),
  ItemType(
    'art',
    const Bi('Tableau', 'Wall art'),
    ItemCategory.decor,
    (30, 1.5, 22),
    [
      _b(0, 1, .3, 1, 0, 1),
      _b(.05, .95, .1, .3, .06, .94, _linen),
      _b(.14, .5, 0, .1, .2, .6, 0xFFC5764A),
      _b(.42, .84, 0, .08, .34, .8, 0xFF4B7384),
    ],
    mount: Mount.wall,
    elevation: 50,
    color: _black,
  ),
  ItemType(
    'curtains',
    const Bi('Rideaux', 'Curtains'),
    ItemCategory.decor,
    (64, 4, 84),
    [
      _b(-.03, 1.03, .35, .65, .98, 1, _dark),
      for (var i = 0; i < 4; i++) ...[
        _b(.055 * i, .055 * i + .05, i.isEven ? .1 : .3, .9, 0, .98),
        _b(.95 - .055 * i, 1 - .055 * i, i.isEven ? .1 : .3, .9, 0, .98),
      ],
    ],
    mount: Mount.wall,
    elevation: 2,
    color: 0xFFE7DCC8,
  ),
  ItemType(
    'table_lamp',
    const Bi('Lampe de table', 'Table lamp'),
    ItemCategory.decor,
    (11, 11, 20),
    [
      _o(.28, .72, .28, .72, 0, .45, _brass, .4),
      _o(0, 1, 0, 1, .45, 1, null, .7),
    ],
    mount: Mount.surface,
    color: _glow,
  ),
  ItemType(
    'vase',
    const Bi('Vase et fleurs', 'Vase and flowers'),
    ItemCategory.decor,
    (9, 9, 18),
    [
      _o(.25, .75, .25, .75, 0, .45, null, .7),
      _o(.1, .9, .1, .9, .5, .8, _green, .9),
      _o(.2, .8, .2, .8, .8, 1, 0xFFE08A9B, .6),
    ],
    mount: Mount.surface,
    color: 0xFF7FA3B5,
  ),
  ItemType(
    'clock',
    const Bi('Horloge', 'Wall clock'),
    ItemCategory.decor,
    (14, 2, 14),
    [
      _b(0, 1, .4, 1, 0, 1),
      _b(.08, .92, .2, .4, .08, .92, _white),
      _b(.48, .52, 0, .2, .5, .82, _black),
      _b(.5, .74, 0, .2, .48, .52, _black),
    ],
    mount: Mount.wall,
    elevation: 66,
    color: _dark,
  ),

  // ------------------------------------------------------------- Extérieur
  ItemType(
    'patio_table',
    const Bi('Table de jardin', 'Patio table'),
    ItemCategory.outdoor,
    (60, 36, 29),
    [
      ..._legs(.94, _dark, .05, .08),
      for (var i = 0; i < 6; i++) _b(0, 1, i / 6 + .01, i / 6 + .155, .94, 1),
    ],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'patio_chair',
    const Bi('Chaise de jardin', 'Patio chair'),
    ItemCategory.outdoor,
    (24, 25, 34),
    [
      ..._legs(.48, _dark, .07, .07),
      _b(0, 1, 0, 1, .44, .52),
      _b(0, 1, .92, 1, .52, 1),
      _b(0, .08, .1, .92, .66, .72, _dark),
      _b(.92, 1, .1, .92, .66, .72, _dark),
    ],
    mount: Mount.free,
    color: _wood,
  ),
  ItemType(
    'bbq',
    const Bi('Barbecue', 'Barbecue'),
    ItemCategory.outdoor,
    (54, 24, 46),
    [
      _b(.24, .76, .1, .9, 0, .7, _dark),
      _b(0, .24, .15, .85, .66, .7, _steel),
      _b(.76, 1, .15, .85, .66, .7, _steel),
      _b(.22, .78, .05, .95, .7, 1, null, .82),
      _b(.3, .7, .0, .05, .8, .83, _steel),
    ],
    mount: Mount.free,
    color: _black,
  ),
  ItemType(
    'tree',
    const Bi('Arbre', 'Tree'),
    ItemCategory.outdoor,
    (84, 84, 144),
    [
      _o(.45, .55, .45, .55, 0, .45, _wood),
      _o(.05, .95, .05, .95, .3, .6, _green, .85),
      _o(.14, .86, .14, .86, .6, .84, 0xFF6FA367, .7),
      _o(.3, .7, .3, .7, .84, 1, 0xFF82B577, .3),
    ],
    mount: Mount.free,
    color: _green,
  ),
  ItemType(
    'exterior_light',
    const Bi('Lumière extérieure', 'Outdoor light'),
    ItemCategory.outdoor,
    (6, 7, 12),
    [
      _b(.2, .8, .85, 1, .2, .8),
      _b(.4, .6, .5, .85, .8, .9),
      _b(.1, .9, 0, .7, .1, .8, _glow),
      _b(0, 1, -.05, .75, .8, 1, null, .5),
    ],
    mount: Mount.wall,
    elevation: 66,
    color: _black,
    tag: 'A',
  ),
  ..._more,
]);

final Map<String, ItemType> _byId = {for (final t in itemCatalog) t.id: t};

/// Modèle de repli pour un type inconnu : un simple volume.
const _unknown = ItemType(
  'unknown',
  Bi('Objet', 'Object'),
  ItemCategory.decor,
  (12, 12, 12),
  [ItemPart(0, 1, 0, 1, 0, 1)],
  mount: Mount.free,
);

ItemType itemType(String id) => _byId[id] ?? _unknown;

// ------------------------------------------------------------------ Finitions

enum FloorPattern { planks, tiles, herringbone, plain }

@immutable
class FloorFinish {
  const FloorFinish(this.name, this.color, this.pattern);
  final Bi name;
  final int color;
  final FloorPattern pattern;
}

const defaultFloor = 'oak';

/// Apparences de plancher, sans incidence sur les quantités.
const Map<String, FloorFinish> floorFinishes = {
  'oak': FloorFinish(
    Bi('Chêne naturel', 'Natural oak'),
    0xFFD3AE7F,
    FloorPattern.planks,
  ),
  'walnut': FloorFinish(Bi('Noyer', 'Walnut'), 0xFF8A5F41, FloorPattern.planks),
  'grey_wood': FloorFinish(
    Bi('Bois gris', 'Grey wood'),
    0xFFB3ABA0,
    FloorPattern.planks,
  ),
  'herringbone': FloorFinish(
    Bi('Chêne à chevrons', 'Herringbone oak'),
    0xFFC99F6B,
    FloorPattern.herringbone,
  ),
  'white_tile': FloorFinish(
    Bi('Carrelage blanc', 'White tile'),
    0xFFECEDEB,
    FloorPattern.tiles,
  ),
  'slate_tile': FloorFinish(
    Bi('Carrelage ardoise', 'Slate tile'),
    0xFF67727A,
    FloorPattern.tiles,
  ),
  'terracotta': FloorFinish(
    Bi('Terre cuite', 'Terracotta'),
    0xFFC67B57,
    FloorPattern.tiles,
  ),
  'carpet': FloorFinish(
    Bi('Moquette', 'Carpet'),
    0xFFCFC6BA,
    FloorPattern.plain,
  ),
  'concrete': FloorFinish(
    Bi('Béton poli', 'Polished concrete'),
    0xFFB9BDBF,
    FloorPattern.plain,
  ),
};

const defaultPaint = 'EEF0EE';

/// Couleurs de mur proposées; aucune référence à un fabricant.
const Map<String, Bi> paintColors = {
  'EEF0EE': Bi('Blanc doux', 'Soft white'),
  'F3EAD9': Bi('Crème', 'Cream'),
  'DDD3C4': Bi('Lin', 'Linen'),
  'C9CDD0': Bi('Gris perle', 'Pearl grey'),
  '8E979D': Bi('Gris ardoise', 'Slate grey'),
  'BFD0C3': Bi('Sauge', 'Sage'),
  '6F8A74': Bi('Vert forêt', 'Forest green'),
  'BCD3DE': Bi('Bleu ciel', 'Sky blue'),
  '4F6F86': Bi('Bleu denim', 'Denim blue'),
  '26394D': Bi('Bleu nuit', 'Midnight blue'),
  'E9C9BC': Bi('Rose poudré', 'Blush'),
  'C67B57': Bi('Terracotta', 'Terracotta'),
  'E8C76A': Bi('Ocre', 'Ochre'),
  'B9AFC6': Bi('Lavande', 'Lavender'),
};

// ------------------------------------------------------------- Ouvertures

/// Modèles d'ouverture : affichage seulement, avec dimensions de départ
/// modifiables en pouces (largeur, hauteur, allège).
@immutable
class OpeningStyle {
  const OpeningStyle(this.id, this.kind, this.name, this.inches);
  final String id;
  final OpeningKind kind;
  final Bi name;
  final (num, num, num) inches;
}

const List<OpeningStyle> openingStyles = [
  OpeningStyle('swing', OpeningKind.door, Bi('Porte battante', 'Swing door'), (
    32,
    80,
    0,
  )),
  OpeningStyle('entry', OpeningKind.door, Bi('Porte d’entrée', 'Entry door'), (
    36,
    82,
    0,
  )),
  OpeningStyle('double', OpeningKind.door, Bi('Porte double', 'Double door'), (
    60,
    80,
    0,
  )),
  OpeningStyle(
    'pocket',
    OpeningKind.door,
    Bi('Porte escamotable', 'Pocket door'),
    (32, 80, 0),
  ),
  OpeningStyle('bifold', OpeningKind.door, Bi('Porte pliante', 'Bifold door'), (
    48,
    80,
    0,
  )),
  OpeningStyle(
    'patio',
    OpeningKind.door,
    Bi('Porte-patio coulissante', 'Sliding patio door'),
    (72, 80, 0),
  ),
  OpeningStyle(
    'garage',
    OpeningKind.door,
    Bi('Porte de garage', 'Garage door'),
    (108, 84, 0),
  ),
  OpeningStyle(
    'casement',
    OpeningKind.window,
    Bi('Fenêtre à battant', 'Casement window'),
    (36, 48, 36),
  ),
  OpeningStyle(
    'sliding',
    OpeningKind.window,
    Bi('Fenêtre coulissante', 'Sliding window'),
    (48, 36, 42),
  ),
  OpeningStyle(
    'hung',
    OpeningKind.window,
    Bi('Fenêtre à guillotine', 'Hung window'),
    (32, 54, 30),
  ),
  OpeningStyle(
    'picture',
    OpeningKind.window,
    Bi('Fenêtre fixe panoramique', 'Picture window'),
    (72, 54, 28),
  ),
  OpeningStyle(
    'basement',
    OpeningKind.window,
    Bi('Fenêtre de sous-sol', 'Basement window'),
    (32, 18, 68),
  ),
  OpeningStyle(
    'passage',
    OpeningKind.passage,
    Bi('Ouverture libre', 'Cased opening'),
    (36, 80, 0),
  ),
  OpeningStyle(
    'passage_wide',
    OpeningKind.passage,
    Bi('Grande ouverture', 'Wide opening'),
    (72, 84, 0),
  ),
];

/// Modèle d'une ouverture; à défaut, le premier de sa catégorie.
OpeningStyle styleOf(Opening o) => openingStyles.firstWhere(
  (s) => s.id == o.style && s.kind == o.kind,
  orElse: () => openingStyles.firstWhere((s) => s.kind == o.kind),
);
