import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'budget.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'text.dart';

/// Province ou territoire : choisit les détaillants et les taxes proposées.
///
/// Taux : tableau de l'Agence du revenu du Canada « Facturer et percevoir la
/// TPS/TVH » (Nouvelle-Écosse : 14 % depuis le 1er avril 2025), relevé le
/// 2026-12-26. Statut : proposé, à vérifier; modifiable dans les réglages.
enum Region {
  qc(Bi('Québec', 'Quebec'), '5', '9.975', Bi('TVQ', 'QST')),
  on(Bi('Ontario', 'Ontario'), '13', '0', null),
  nb(Bi('Nouveau-Brunswick', 'New Brunswick'), '15', '0', null),
  ns(Bi('Nouvelle-Écosse', 'Nova Scotia'), '14', '0', null),
  pe(Bi('Île-du-Prince-Édouard', 'Prince Edward Island'), '15', '0', null),
  nl(
    Bi('Terre-Neuve-et-Labrador', 'Newfoundland and Labrador'),
    '15',
    '0',
    null,
  ),
  mb(Bi('Manitoba', 'Manitoba'), '5', '7', Bi('TVP', 'PST')),
  sk(Bi('Saskatchewan', 'Saskatchewan'), '5', '6', Bi('TVP', 'PST')),
  ab(Bi('Alberta', 'Alberta'), '5', '0', null),
  bc(
    Bi('Colombie-Britannique', 'British Columbia'),
    '5',
    '7',
    Bi('TVP', 'PST'),
  ),
  yt(Bi('Yukon', 'Yukon'), '5', '0', null),
  nt(Bi('Territoires du Nord-Ouest', 'Northwest Territories'), '5', '0', null),
  nu(Bi('Nunavut', 'Nunavut'), '5', '0', null);

  const Region(this.label, this.federal, this.provincial, this.provincialName);
  final Bi label;

  /// Taux en pourcentage : TPS (ou TVH entière), puis taxe provinciale.
  final String federal, provincial;
  final Bi? provincialName;

  static const taxSource =
      'https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/gst-hst-businesses/charge-collect-which-rate/calculator.html';

  bool get harmonized => rat(federal) > rat(5);
  Bi get federalName =>
      harmonized ? const Bi('TVH', 'HST') : const Bi('TPS', 'GST');
}

/// Détaillant et provinces où ses prix sont proposés; vide = partout.
enum Store {
  canac('Canac', 'canac.ca', {Region.qc}),
  kent('Kent', 'kent.ca', {Region.nb, Region.ns, Region.pe, Region.nl}),
  homeDepot('Home Depot', 'homedepot.ca', {}),
  rona('RONA', 'rona.ca', {}),
  ikea('IKEA', 'ikea.com/ca', {});

  const Store(this.label, this.site, this.regions);
  final String label, site;
  final Set<Region> regions;

  bool serves(Region r) => regions.isEmpty || regions.contains(r);
}

/// Prix affiché par un détaillant pour un produit précis, avant taxes.
///
/// Relevé au moyen d'un moteur de recherche : la page peut dater, et le prix
/// varier selon le magasin. C'est un ordre de grandeur, jamais une soumission.
@immutable
class WebPrice {
  const WebPrice(
    this.materials,
    this.store,
    this.product,
    this.price,
    this.path, {
    this.size = ('1', Unit.each),
    this.count = 1,
  });

  /// Matériaux de la liste auxquels ce produit peut servir de repère.
  final Set<String> materials;
  final Store store;
  final Bi product;

  /// Prix en dollars canadiens de [count] éléments mesurant chacun [size].
  final String price;
  final (String, Unit) size;
  final int count;
  final String path;

  String get url => 'https://$path';

  static final seen = DateTime.utc(2026, 12, 26);

  /// Prix unitaire pour [item], ou `null` si le format ne convient pas.
  PriceQuote? quote(PurchaseItem item) {
    if (!materials.contains(item.key.split('|').first)) return null;
    final one = Quantity.of(size.$1, size.$2);
    final each = rat(price) / Rational.fromInt(count);
    final Rational unit;
    Unit? per;
    if (item.packageSize == one ||
        (item.packageSize == null &&
            one == Quantity.count(1) &&
            item.gross.dimension == Dimension.scalar)) {
      unit = each;
    } else if (one.dimension != Dimension.scalar &&
        item.gross.dimension == one.dimension) {
      // Autre emballage, ou aucun : au prorata de la quantité.
      per = size.$2;
      unit = each / rat(size.$1);
    } else {
      return null;
    }
    return PriceQuote(
      unitPrice: unit,
      supplier: store.label,
      date: seen,
      per: per,
    );
  }
}

/// Prix relevés utiles à [item] dans [region] : détaillants régionaux d'abord.
List<(WebPrice, PriceQuote)> webPricesFor(PurchaseItem item, Region region) {
  final found = [
    for (final w in webPrices)
      if (w.store.serves(region))
        if (w.quote(item) case final q?) (w, q),
  ];
  return [
    for (final f in found)
      if (f.$1.store.regions.isNotEmpty) f,
    for (final f in found)
      if (f.$1.store.regions.isEmpty) f,
  ];
}

const _foot8 = ('8', Unit.foot);
const _foot12 = ('12', Unit.foot);
const _foot16 = ('16', Unit.foot);
const _sheet = ('32', Unit.squareFoot);

/// Relevé du 26 décembre 2026. Aucun prix n'est extrapolé : un matériau
/// absent d'ici reste sans prix jusqu'à ce que l'utilisateur en saisisse un.
const List<WebPrice> webPrices = [
  // Gypse et ossature
  WebPrice(
    {'drywall.sheet'},
    Store.canac,
    Bi('Gypse léger 1/2 po, 4 × 8 pi', 'Light drywall 1/2 in, 4 × 8 ft'),
    '18.99',
    'www.canac.ca/canac/en/2/p/regular-light-drywall-1-2-in-x-4-ft-x-8-ft/1248',
    size: _sheet,
  ),
  WebPrice(
    {'drywall.sheet'},
    Store.kent,
    Bi(
      'Gypse ultraléger 1/2 po, 4 × 8 pi',
      'Ultralight drywall 1/2 in, 4 × 8 ft',
    ),
    '18.17',
    'kent.ca/en/drywall-1-2-x-4-x-8-ultra-light-panel-1016148',
    size: _sheet,
  ),
  WebPrice(
    {'drywall.sheet'},
    Store.homeDepot,
    Bi(
      'Gypse CGC UltraLight 1/2 po, 4 × 8 pi',
      'CGC UltraLight drywall 1/2 in, 4 × 8 ft',
    ),
    '17.42',
    'www.homedepot.ca/product/cgc-sheetrock-1-2-in-x-4-ft-x-8-ft-ultralight-drywall-panel/1000686028',
    size: _sheet,
  ),
  WebPrice(
    {'framing.2x4.studs', 'framing.furring'},
    Store.kent,
    Bi('Montant 2 × 4 × 8 pi, EPS', 'SPF stud 2 × 4 × 8 ft'),
    '4.48',
    'kent.ca/en/2-x-4-x-8-spf-stud-kiln-dried-1016318',
    size: _foot8,
  ),
  WebPrice(
    {'framing.2x4.studs', 'framing.furring'},
    Store.rona,
    Bi('Montant 2 × 4 × 8 pi, EPS', 'SPF stud 2 × 4 × 8 ft'),
    '4.39',
    'www.rona.ca/en/product/2-in-x-4-in-x-8-ft-spf-stud-grade-lumber-ep248s-0971047',
    size: _foot8,
  ),
  WebPrice(
    {'framing.2x4.plates'},
    Store.canac,
    Bi('Épinette séchée 2 × 4 × 12 pi', 'Kiln-dried spruce 2 × 4 × 12 ft'),
    '5.59',
    'www.canac.ca/en/kiln-dried-spruce-lumber-2-in-x-4-in-x-12-ft-2412s',
    size: _foot12,
  ),
  WebPrice(
    {'framing.2x4.plates'},
    Store.homeDepot,
    Bi('EPS de choix 2 × 4 × 12 pi', 'Premium SPF 2 × 4 × 12 ft'),
    '7.78',
    'www.homedepot.ca/product/1000100159',
    size: _foot12,
  ),
  WebPrice(
    {'framing.sheathing', 'framing.roofdeck'},
    Store.kent,
    Bi('OSB 7/16 po, 4 × 8 pi', 'OSB 7/16 in, 4 × 8 ft'),
    '17.63',
    'kent.ca/en/7-16-x-4-x-8-osb-1027497',
    size: _sheet,
  ),
  WebPrice(
    {'framing.sheathing', 'framing.roofdeck'},
    Store.rona,
    Bi('OSB 7/16 po, 4 × 8 pi', 'OSB 7/16 in, 4 × 8 ft'),
    '12.10',
    'www.rona.ca/en/building-supplies-and-materials/lumber-and-composites/osb-sheathing--64081',
    size: _sheet,
  ),
  WebPrice(
    {'framing.joist.2x10'},
    Store.canac,
    Bi('Épinette séchée 2 × 10 × 16 pi', 'Kiln-dried spruce 2 × 10 × 16 ft'),
    '28.33',
    'www.canac.ca/canac/en/p/kiln-dried-spruce-lumber-2-in-x-10-in-x-16-ft/21016S',
    size: _foot16,
  ),
  WebPrice(
    {'framing.joist.2x10'},
    Store.kent,
    Bi('EPS séché 2 × 10 × 12 pi', 'Kiln-dried SPF 2 × 10 × 12 ft'),
    '26.98',
    'kent.ca/en/2-x-10-x-12-2-better-spf-lumber-kiln-dried-1016280',
    size: _foot12,
  ),
  WebPrice(
    {'framing.joist.2x8', 'framing.rafter.2x8', 'framing.ceiling.2x8'},
    Store.kent,
    Bi('EPS séché 2 × 8 × 16 pi', 'Kiln-dried SPF 2 × 8 × 16 ft'),
    '27.97',
    'kent.ca/en/2-x-8-x-16-2-better-spf-lumber-kiln-dried-1016292',
    size: _foot16,
  ),
  WebPrice(
    {'framing.rafter.2x6', 'framing.ceiling.2x6', 'framing.ridge.2x6'},
    Store.canac,
    Bi('Épinette séchée 2 × 6 × 16 pi', 'Kiln-dried spruce 2 × 6 × 16 ft'),
    '12.39',
    'www.canac.ca/canac/en/2/p/epinette-de-construction-2-po-x-6-po-x-16-pi-sec/2616S',
    size: _foot16,
  ),
  WebPrice(
    {'framing.rafter.2x6', 'framing.ceiling.2x6', 'framing.ridge.2x6'},
    Store.kent,
    Bi('EPS séché 2 × 6 × 16 pi', 'Kiln-dried SPF 2 × 6 × 16 ft'),
    '15.97',
    'kent.ca/2-x-6-x-16-2-better-spf-lumber-kiln-dried-1016343',
    size: _foot16,
  ),
  WebPrice(
    {'framing.subfloor'},
    Store.canac,
    Bi(
      'Sous-plancher OSB 19/32 po, 4 × 8 pi',
      'OSB subfloor 19/32 in, 4 × 8 ft',
    ),
    '25.49',
    'www.canac.ca/canac/en/p/osb-subfloor-panel-19-32-in-x-4-ft-x-8-ft/58TN',
    size: _sheet,
  ),
  WebPrice(
    {'framing.subfloor'},
    Store.kent,
    Bi(
      'OSB rainuré Dryguard 23/32 po, 4 × 8 pi',
      'Dryguard T&G OSB 23/32 in, 4 × 8 ft',
    ),
    '41.98',
    'kent.ca/en/23-32-x-4-x-8-dryguard-osb-tongue-and-groove-1430034',
    size: _sheet,
  ),
  WebPrice(
    {'nail.82'},
    Store.rona,
    Bi(
      'Clous de charpente lisses 3 1/4 po, boîte de 3000',
      'Smooth framing nails 3-1/4 in, box of 3000',
    ),
    '74.99',
    'rona.ca/en/product/paslode-framing-nails-strip-smooth-3-1-4-in-3000-box-404058-2293037',
    count: 3000,
  ),
  WebPrice(
    {'insulation.main'},
    Store.homeDepot,
    Bi(
      'Laine de roche R14 Comfortbatt, 59,7 pi²',
      'R14 Comfortbatt stone wool, 59.7 sq ft',
    ),
    '111.09',
    'www.homedepot.ca/product/rockwool-comfortbatt-r14-fibreglass-insulation-batt-16-inch-for-2x4-studs/1000122327',
    size: ('59.7', Unit.squareFoot),
  ),
  // Finitions
  WebPrice(
    {'paint.finish'},
    Store.canac,
    Bi('Peinture latex Prima mat, 3,78 L', 'Prima matte latex paint, 3.78 L'),
    '47.95',
    'www.canac.ca/canac/fr/2/p/peinture-au-latex-d-interieur-prima-mat-blanc-ultime-3-78-l/5011600',
    size: ('3.78', Unit.litre),
  ),
  WebPrice(
    {'paint.finish'},
    Store.rona,
    Bi(
      'Peinture latex SICO Pro mat, 3,78 L',
      'SICO Pro flat latex paint, 3.78 L',
    ),
    '33.99',
    'www.rona.ca/en/product/sico-pro-flat-white-latex-interior-paint-for-ceilings-and-walls-378-l-50316391',
    size: ('3.78', Unit.litre),
  ),
  WebPrice(
    {'floor.laminate'},
    Store.canac,
    Bi('Plancher flottant 12 mm, chêne blanc', '12 mm laminate, white oak'),
    '1.99',
    'www.canac.ca/canac/en/2/p/white-oak-laminate-flooring-12-mm/22002102',
    size: ('1', Unit.squareFoot),
  ),
  WebPrice(
    {'floor.laminate'},
    Store.homeDepot,
    Bi('Plancher flottant 12 mm Power Dekor', 'Power Dekor 12 mm laminate'),
    '1.98',
    'www.homedepot.ca/s/en/home/categories/floors/12-mm-laminate-flooring',
    size: ('1', Unit.squareFoot),
  ),
  WebPrice(
    {'trim.baseboard'},
    Store.kent,
    Bi(
      'Plinthe coloniale en MDF 3 7/8 po × 8 pi',
      'Colonial MDF baseboard 3 7/8 in × 8 ft',
    ),
    '4.99',
    'kent.ca/fr/3-7-8-x-3-8-x-8-plinthe-coloniale-en-mdf-appretee-1004693',
    size: _foot8,
  ),
  WebPrice(
    {'trim.baseboard'},
    Store.homeDepot,
    Bi(
      'Plinthe coloniale en MDF 3 7/8 po × 8 pi',
      'Colonial MDF baseboard 3 7/8 in × 8 ft',
    ),
    '6.98',
    'www.homedepot.ca/produit/alexandria-moulding-3-8-po-x-3-7-8-po-x-8-pi-plinthe-colonial-en-mdf-appretee/1000107949',
    size: _foot8,
  ),
  WebPrice(
    {'trim.casing'},
    Store.kent,
    Bi('Cadrage en MDF 2 1/2 po × 8 pi', 'MDF casing 2 1/2 in × 8 ft'),
    '13.63',
    'kent.ca/en/2-1-2-x-1-2-x-8-mdf-decosmart-casing-moulding-1004565',
    size: _foot8,
  ),
  WebPrice(
    {'trim.casing'},
    Store.homeDepot,
    Bi(
      'Cadrage en MDF 2 1/2 po × 8 pi, paquet de 10',
      'MDF casing 2 1/2 in × 8 ft, 10-pack',
    ),
    '58.27',
    'www.homedepot.ca/en/home/categories/building-materials/moulding-and-millwork/moulding/door-and-window-moulding/f/primed/fwd-37q',
    size: _foot8,
    count: 10,
  ),
  WebPrice(
    {'opening.swing.30x80'},
    Store.kent,
    Bi(
      'Porte prémontée 6 panneaux 30 × 80 po',
      '6-panel prehung door 30 × 80 in',
    ),
    '211.99',
    'kent.ca/en/30-x-80-6-panel-prehung-interior-door-1014921',
  ),
  // Électricité
  WebPrice(
    {'net.cable'},
    Store.canac,
    Bi('Câble NMD90 14/2, 75 m', 'NMD90 14/2 cable, 75 m'),
    '139.00',
    'www.canac.ca/canac/en/2/p/interior-electrical-wire-nmd-90-14-2-white-75-m/1421',
    size: ('75', Unit.metre),
  ),
  WebPrice(
    {'net.cable'},
    Store.kent,
    Bi('Câble NMD90 14/2, 75 m', 'NMD90 14/2 cable, 75 m'),
    '159.00',
    'kent.ca/en/14-2-nmd90-75m-electrical-wire-white-1026024',
    size: ('75', Unit.metre),
  ),
  WebPrice(
    {'net.cable'},
    Store.homeDepot,
    Bi('Câble NMD90 14/2, 75 m', 'NMD90 14/2 cable, 75 m'),
    '149.00',
    'www.homedepot.ca/product/southwire-14-2-nmd90-75m-romex-simpull-electrical-wire-blue/1000655726',
    size: ('75', Unit.metre),
  ),
  WebPrice(
    {'item.outlet'},
    Store.homeDepot,
    Bi('Prise double 15 A Leviton', 'Leviton 15 A duplex receptacle'),
    '1.78',
    'www.homedepot.ca/product/leviton-duplex-tamper-resistant-receptacle-white/1000659839',
  ),
  WebPrice(
    {'item.outlet_gfci'},
    Store.homeDepot,
    Bi('Prise DDFT 15 A Leviton Decora', 'Leviton Decora 15 A GFCI receptacle'),
    '27.97',
    'www.homedepot.ca/en/home/categories/building-materials/electrical/dimmers-switches-and-outlets/electrical-outlets-and-receptacles/f/gfci/b0i-18ll',
  ),
  WebPrice(
    {'item.switch'},
    Store.kent,
    Bi(
      'Interrupteur Decora Edge 15 A, paquet de 10',
      'Decora Edge 15 A switch, 10-pack',
    ),
    '31.99',
    'kent.ca/en/decora-edge-white-single-pole-switch-15-amp-10-pack-1486247',
    count: 10,
  ),
  WebPrice(
    {'item.switch'},
    Store.homeDepot,
    Bi('Interrupteur Leviton Decora', 'Leviton Decora switch'),
    '2.57',
    'www.homedepot.ca/en/home/categories/building-materials/electrical/dimmers-switches-and-outlets/light-switches/f/leviton/single-pole/obg-uv5-6dr',
  ),
  WebPrice(
    {'item.panel'},
    Store.homeDepot,
    Bi(
      'Panneau Square D 200 A, 40 espaces, disjoncteur principal seul',
      'Square D 200 A panel, 40 spaces, main breaker only',
    ),
    '404.00',
    'www.homedepot.ca/product/schneider-electric-square-d-200-amp-main-breaker-plug-on-neutral-loadcentre-with-40-spaces-80-circuits-maximum/1001487880',
  ),
  WebPrice(
    {'item.ceiling_light'},
    Store.homeDepot,
    Bi('Plafonnier DEL 7 po', '7 in LED flush mount'),
    '20.98',
    'www.homedepot.ca/en/home/categories/lighting-and-ceiling-fans/ceiling-lights/flush-mount-lighting/f/led/793-osk',
  ),
  WebPrice(
    {'item.smoke_detector'},
    Store.kent,
    Bi('Avertisseur de fumée et de CO 120 V', '120 V smoke and CO alarm'),
    '109.00',
    'kent.ca/en/15-cm-120vac-hardwire-talking-smoke-co-alarm-1023914',
  ),
  WebPrice(
    {'item.smoke_detector'},
    Store.homeDepot,
    Bi(
      'Avertisseur de fumée et de CO Kidde 120 V',
      'Kidde 120 V smoke and CO alarm',
    ),
    '99.97',
    'www.homedepot.ca/product/kidde-hardwired-combination-smoke-and-co-alarm-with-voice-alert-and-2-aa-backup-batteries/1001856463',
  ),
  // Plomberie
  WebPrice(
    {'net.pipeCold', 'net.pipeHot'},
    Store.canac,
    Bi('Tuyau PEX 1/2 po, 100 pi', 'PEX pipe 1/2 in, 100 ft'),
    '32.99',
    'www.canac.ca/canac/en/2/p/pex-pipe-coil-1-2-in-x-100-ft/632011',
    size: ('100', Unit.foot),
  ),
  WebPrice(
    {'net.pipeCold', 'net.pipeHot'},
    Store.kent,
    Bi('Tuyau PEX Superpex 1/2 po, 100 pi', 'Superpex PEX pipe 1/2 in, 100 ft'),
    '37.95',
    'kent.ca/en/superpex-1-2-x-100-white-pex-pipe-1013993',
    size: ('100', Unit.foot),
  ),
  WebPrice(
    {'net.pipeCold', 'net.pipeHot'},
    Store.homeDepot,
    Bi('Tuyau PEX-B Apollo 1/2 po, 100 pi', 'Apollo PEX-B pipe 1/2 in, 100 ft'),
    '37.95',
    'www.homedepot.ca/en/home/categories/building-materials/plumbing/pipe-and-fittings/pex-pipes-and-fittings/pex-pipe.html',
    size: ('100', Unit.foot),
  ),
  WebPrice(
    {'net.drain'},
    Store.canac,
    Bi('Tuyau ABS 3 po × 12 pi', 'ABS pipe 3 in × 12 ft'),
    '34.00',
    'www.canac.ca/canac/en/2/p/abs-pipe-3-in-x-12-ft/ABS312',
    size: _foot12,
  ),
  WebPrice(
    {'net.drain'},
    Store.homeDepot,
    Bi('Tuyau ABS IPEX 3 po × 12 pi', 'IPEX ABS pipe 3 in × 12 ft'),
    '42.98',
    'www.homedepot.ca/en/home/categories/building-materials/plumbing/pipe-and-fittings/abs-pipe-and-fittings/abs-pipe.html',
    size: _foot12,
  ),
  WebPrice(
    {'item.toilet'},
    Store.canac,
    Bi('Toilette 2 pièces Klaus 4,8 L', 'Klaus 2-piece toilet 4.8 L'),
    '149.99',
    'www.canac.ca/canac/en/2/p/klaus-2-piece-single-flush-toilet-white-4-8-l/33003015',
  ),
  WebPrice(
    {'item.toilet'},
    Store.homeDepot,
    Bi(
      'Toilette 2 pièces American Standard Mainstream 4,8 L',
      'American Standard Mainstream 2-piece toilet 4.8 L',
    ),
    '198.00',
    'www.homedepot.ca/product/american-standard-mainstream-2-piece-4-8-lpf-single-flush-standard-height-elongated-toilet-in-white/1001877076',
  ),
  WebPrice(
    {'item.vanity'},
    Store.homeDepot,
    Bi(
      'Meuble-lavabo Glacier Bay Addison 24 po',
      'Glacier Bay Addison 24 in vanity',
    ),
    '249.00',
    'www.homedepot.ca/en/home/categories/bath/bathroom-vanities/f/white/24-inch/1zr-gy8-1wq3',
  ),
  WebPrice(
    {'item.bathtub'},
    Store.canac,
    Bi(
      'Baignoire en alcôve Bristol 60 × 30 po',
      'Bristol alcove bathtub 60 × 30 in',
    ),
    '309.00',
    'www.canac.ca/en/bristol-alcove-bathtub-60-in-x-30-in-right-white-3011298',
  ),
  WebPrice(
    {'item.bathtub'},
    Store.homeDepot,
    Bi(
      'Baignoire en alcôve Delta Classic 500, 60 × 30 po',
      'Delta Classic 500 alcove bathtub 60 × 30 in',
    ),
    '498.00',
    'www.homedepot.ca/product/delta-classic-500-60-in-x-30-in-left-drain-rectangular-alcove-bathtub-in-high-gloss-white/1001757428',
  ),
  WebPrice(
    {'item.water_heater'},
    Store.canac,
    Bi('Chauffe-eau électrique 60 gallons', '60-gallon electric water heater'),
    '769.00',
    'www.canac.ca/canac/en/2/p/regular-water-heater-60-gallons/1593',
  ),
  WebPrice(
    {'item.water_heater'},
    Store.kent,
    Bi(
      'Chauffe-eau électrique AO Smith 60 gallons',
      'AO Smith 60-gallon electric water heater',
    ),
    '975.00',
    'kent.ca/en/287l-dual-element-9-6-year-electric-water-heater-1024058',
  ),
  // Chauffage et ventilation
  WebPrice(
    {'item.baseboard_heater'},
    Store.canac,
    Bi('Plinthe électrique Eclipse 1500 W', 'Eclipse 1500 W baseboard heater'),
    '75.98',
    'www.canac.ca/canac/en/2/p/plinthe-de-chauffage-electrique-sans-thermostat-eclipse-40-po-1-500-w/4031076',
  ),
  WebPrice(
    {'item.baseboard_heater'},
    Store.kent,
    Bi(
      'Plinthe électrique Global Commander 1500 W',
      'Global Commander 1500 W baseboard heater',
    ),
    '111.29',
    'kent.ca/en/traditional-style-1500w-baseboard-heater-1029787',
  ),
  WebPrice(
    {'item.baseboard_heater'},
    Store.homeDepot,
    Bi('Plinthe électrique Dimplex 1500 W', 'Dimplex 1500 W baseboard heater'),
    '89.98',
    'www.homedepot.ca/product/dimplex-40-inch-1500w-240-208v-linear-convector-electric-baseboard-heater-in-white/1000709850',
  ),
  WebPrice(
    {'item.exhaust_fan'},
    Store.canac,
    Bi(
      'Ventilateur de salle de bain Nektra 80 pi³/min',
      'Nektra 80 CFM bathroom fan',
    ),
    '59.95',
    'www.canac.ca/canac/en/2/c/bath/fans/bathroom-fans/SB45110',
  ),
  WebPrice(
    {'item.exhaust_fan'},
    Store.kent,
    Bi(
      'Ventilateur de salle de bain Broan 80 pi³/min',
      'Broan 80 CFM bathroom fan',
    ),
    '119.99',
    'kent.ca/en/80-cfm-bathroom-exhaust-fan-with-cleancover-grille-1388743',
  ),
  WebPrice(
    {'item.exhaust_fan'},
    Store.homeDepot,
    Bi(
      'Ventilateur de salle de bain Delta Breez 80 pi³/min',
      'Delta Breez 80 CFM bathroom fan',
    ),
    '79.68',
    'www.homedepot.ca/product/delta-breez-integrity-series-80-cfm-wall-or-ceiling-bathroom-exhaust-fan-energy-star/1001983402',
  ),
  // Électroménagers et meubles
  WebPrice(
    {'item.fridge'},
    Store.homeDepot,
    Bi('Réfrigérateur GE 30 po, 18 pi³', 'GE 30 in refrigerator, 18 cu ft'),
    '848.00',
    'www.homedepot.ca/product/ge-30-inch-18-cu-ft-top-freezer-refrigerator-with-glass-shelves-reversible-door-in-white-energy-star/1001501213',
  ),
  WebPrice(
    {'item.range'},
    Store.homeDepot,
    Bi('Cuisinière électrique Marathon 30 po', 'Marathon 30 in electric range'),
    '1069.00',
    'www.homedepot.ca/product/marathon-30-white-smooth-top-electric-range/1001924828',
  ),
  WebPrice(
    {'item.dishwasher'},
    Store.homeDepot,
    Bi(
      'Lave-vaisselle encastré Midea 24 po',
      'Midea 24 in built-in dishwasher',
    ),
    '429.00',
    'www.homedepot.ca/product/midea-24-inch-front-control-hybrid-tub-dishwasher-in-stainless-steel-52-dba-energy-star/1001949666',
  ),
  WebPrice(
    {'item.sofa'},
    Store.ikea,
    Bi('Canapé 3 places Kivik', 'Kivik 3-seat sofa'),
    '699.00',
    'www.ikea.com/ca/fr/cat/canapes-trois-places-10670/',
  ),
  WebPrice(
    {'item.coffee_table'},
    Store.ikea,
    Bi('Table basse Lack 118 × 78 cm', 'Lack coffee table 118 × 78 cm'),
    '79.99',
    'www.ikea.com/ca/en/p/lack-coffee-table-white-80449901/',
  ),
  WebPrice(
    {'item.bookcase'},
    Store.ikea,
    Bi('Bibliothèque Billy 80 × 202 cm', 'Billy bookcase 80 × 202 cm'),
    '90.00',
    'www.ikea.com/ca/en/cat/billy-bookcases-58288/',
  ),
  // Enveloppe
  WebPrice(
    {'siding.main.siding'},
    Store.canac,
    Bi(
      'Déclin de vinyle Royal Designer, 8,33 pi²',
      'Royal Designer vinyl siding, 8.33 sq ft',
    ),
    '8.95',
    'canac.ca/en/white-designer-vinyl-siding-double-4-8-in-x-12-ft-6-in-d4c',
    size: ('8.33', Unit.squareFoot),
  ),
  WebPrice(
    {'siding.main.siding'},
    Store.homeDepot,
    Bi(
      'Déclin de vinyle ABTCO Cedar Creek, 8,33 pi²',
      'ABTCO Cedar Creek vinyl siding, 8.33 sq ft',
    ),
    '10.94',
    'www.homedepot.ca/product/abtco-cedar-creek-d4d-double-dutchlap-4-inch-x-150-inch-horizontal-white-exterior-vinyl-siding-panel-piece/1000426394',
    size: ('8.33', Unit.squareFoot),
  ),
  WebPrice(
    {'roof.shingle.shingle'},
    Store.canac,
    Bi(
      'Bardeaux d’asphalte Cambridge, 33,3 pi²',
      'Cambridge asphalt shingles, 33.3 sq ft',
    ),
    '46.40',
    'www.canac.ca/canac/en/2/p/bardeaux-d-asphalte-cambridge-noir-double/CAND',
    size: ('33.3', Unit.squareFoot),
  ),
];
