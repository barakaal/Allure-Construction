import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'calculator.dart';
import 'estimate.dart';
import 'framing.dart';
import 'geometry.dart';
import 'items.dart';
import 'numeric.dart';
import 'plan.dart';
import 'quantity.dart';
import 'roof.dart';
import 'text.dart';

/// Corps de métier d'un réseau.
enum Trade {
  electrical(Bi('Électricité', 'Electrical')),
  plumbing(Bi('Plomberie', 'Plumbing')),
  hvac(Bi('Chauffage et climatisation', 'Heating & cooling'));

  const Trade(this.label);
  final Bi label;
}

/// Tronçon droit, parallèle à un axe, à longueur exacte.
@immutable
class NetRun {
  const NetRun(this.kind, this.trade, this.a, this.b, this.za, this.zb);
  final MemberKind kind;
  final Trade trade;
  final Pt a, b;
  final Rational za, zb;
  bool get vertical => a == b;
  Rational get length =>
      (a.x - b.x).abs() + (a.y - b.y).abs() + (za - zb).abs();
}

@immutable
class Networks {
  const Networks(this.runs, this.notes);
  final List<NetRun> runs;

  /// Ce qui manque pour compléter un tracé.
  final List<(Trade, Bi)> notes;

  Rational length(MemberKind kind) => runs
      .where((r) => r.kind == kind)
      .fold(Rational.zero, (s, r) => s + r.length);
}

/// Objets raccordés à l'eau : (froide, chaude, évacuation).
const Map<String, (bool, bool, bool)> plumbedItems = {
  'sink_cabinet': (true, true, true),
  'vanity': (true, true, true),
  'vanity_double': (true, true, true),
  'pedestal_sink': (true, true, true),
  'bathtub': (true, true, true),
  'freestanding_tub': (true, true, true),
  'shower': (true, true, true),
  'walk_in_shower': (true, true, true),
  'bidet': (true, true, true),
  'washer': (true, true, true),
  'laundry_sink': (true, true, true),
  'water_heater': (true, false, false),
  'water_softener': (true, false, true),
  'boiler': (true, false, false),
  'dishwasher': (false, true, true),
  'toilet': (true, false, true),
  'hose_bib': (true, false, false),
  'floor_drain': (false, false, true),
};

/// Appareils tracés seuls depuis le panneau : choix de dessin, pas une règle.
const _alone = {
  'outlet_240',
  'baseboard_heater',
  'convector',
  'heat_pump_outdoor',
  'ev_charger',
};

/// Appareils alimentés, en plus de la catégorie « électricité ».
const _powered = {
  'exterior_light',
  'baseboard_heater',
  'convector',
  'heat_pump_outdoor',
  'exhaust_fan',
  'hrv',
};

bool isPowered(ItemType t) =>
    t.id != 'panel' &&
    (t.category == ItemCategory.electrical || _powered.contains(t.id));

final Rational _under = rat('-12/100');

/// Tracés schématiques de tous les réseaux, à angles droits et toujours les
/// mêmes pour un même plan. Aucun calibre, diamètre, circuit, débit, pente ou
/// évent n'est déterminé.
Networks networksOf(Plan plan, {List<Room>? rooms}) {
  final runs = <NetRun>[], notes = <(Trade, Bi)>[];
  final chosen = plan.itemsOf(rooms ?? plan.rooms.values);
  // Une source sert le plan entier, où qu'elle soit.
  Item? first(Set<String> types) =>
      plan.items.values.where((i) => types.contains(i.type)).firstOrNull;
  List<Item> all(bool Function(ItemType t) test) => [
    for (final i in chosen)
      if (test(itemType(i.type))) i,
  ];
  Rational mid(Item i) => i.elevation + i.height / rat(2);
  Rational top(Item i) => plan.roomAt(i.at)?.ceilingHeight ?? plan.ceiling;

  void vertical(MemberKind k, Trade t, Pt at, Rational a, Rational b) {
    if (a != b) runs.add(NetRun(k, t, at, at, minR(a, b), maxR(a, b)));
  }

  /// Équerre à la hauteur [z]; le coude reste dans la maison si possible.
  void elbow(MemberKind k, Trade t, Pt a, Pt b, Rational z) {
    final one = Pt(b.x, a.y), two = Pt(a.x, b.y);
    final c = plan.roomAt(one) != null || plan.roomAt(two) == null ? one : two;
    for (final (p, q) in [(a, c), (c, b)]) {
      if (p != q) runs.add(NetRun(k, t, p, q, z, z));
    }
  }

  Rational gap(Pt a, Pt b) => (a.x - b.x).abs() + (a.y - b.y).abs();

  /// Arbre de proche en proche depuis [root] (Prim), à la hauteur [z].
  void tree(MemberKind k, Trade t, Pt root, List<Pt> ends, Rational z) {
    final placed = [root], left = [...ends];
    while (left.isNotEmpty) {
      var bi = 0, bj = 0;
      Rational? best;
      for (var i = 0; i < left.length; i++) {
        for (var j = 0; j < placed.length; j++) {
          final d = gap(left[i], placed[j]);
          if (best == null || d < best) (best, bi, bj) = (d, i, j);
        }
      }
      elbow(k, t, placed[bj], left[bi], z);
      placed.add(left.removeAt(bi));
    }
  }

  // ---------------------------------------------------------- Électricité
  final panel = first({'panel'});
  final devices = all(isPowered);
  if (devices.isNotEmpty) {
    const k = MemberKind.cable, t = Trade.electrical;
    final byRoom = <String?, List<Item>>{};
    for (final i in devices) {
      vertical(k, t, i.at, minR(mid(i), top(i)), top(i));
      if (!_alone.contains(i.type)) {
        (byRoom[plan.roomAt(i.at)?.id] ??= []).add(i);
      }
    }
    if (panel == null) {
      notes.add((
        t,
        const Bi(
          'Placez le panneau électrique pour tracer les câbles jusqu’à lui.',
          'Place the electrical panel to route cables to it.',
        ),
      ));
    }
    final z = plan.ceiling;
    if (panel != null) vertical(k, t, panel.at, mid(panel), z);
    for (final g in byRoom.values) {
      // Entrée de la pièce : l'appareil le plus proche du panneau.
      final pts = [for (final i in g) i.at];
      final from = panel?.at ?? pts.first;
      pts.sort((a, b) => gap(a, from).compareTo(gap(b, from)));
      if (panel != null) elbow(k, t, from, pts.first, z);
      tree(k, t, pts.first, pts.sublist(1), z);
    }
    if (panel != null) {
      for (final i in devices) {
        if (_alone.contains(i.type)) {
          elbow(k, t, panel.at, i.at, z);
        }
      }
    }
  }

  // ------------------------------------------------------------ Plomberie
  {
    const t = Trade.plumbing;
    final main = first({'water_main'}), heater = first({'water_heater'});
    final stack = first({'soil_stack'});
    // Un léger décalage sépare les tuyaux dans la vue.
    Pt shift(Pt p, String d) => Pt(p.x + rat(d), p.y);
    void water(
      MemberKind k,
      List<Item> to,
      Item? source,
      String d,
      Rational z,
      Bi missing,
    ) {
      if (to.isEmpty) return;
      for (final i in to) {
        vertical(k, t, shift(i.at, d), z, minR(mid(i), rat('6/10')));
      }
      if (source == null) notes.add((t, missing));
      final from = source ?? to.first;
      if (source != null) {
        vertical(k, t, shift(from.at, d), z, minR(mid(from), rat('6/10')));
      }
      tree(k, t, shift(from.at, d), [
        for (final i in to)
          if (i.id != from.id) shift(i.at, d),
      ], z);
    }

    List<Item> fed(bool Function((bool, bool, bool)) f) =>
        all((x) => plumbedItems[x.id] != null && f(plumbedItems[x.id]!));
    water(
      MemberKind.pipeCold,
      fed((x) => x.$1),
      main,
      '1/10',
      _under,
      const Bi(
        'Placez l’entrée d’eau pour y relier l’eau froide.',
        'Place the water main to connect cold water.',
      ),
    );
    water(
      MemberKind.pipeHot,
      fed((x) => x.$2),
      heater,
      '-1/10',
      _under - rat('5/100'),
      const Bi(
        'Placez le chauffe-eau pour y relier l’eau chaude.',
        'Place the water heater to connect hot water.',
      ),
    );
    water(
      MemberKind.drain,
      fed((x) => x.$3),
      stack,
      '0',
      _under - rat('14/100'),
      const Bi(
        'Placez la colonne d’évacuation pour y relier les renvois.',
        'Place the drain stack to connect drains.',
      ),
    );
  }

  // --------------------------------------------- Chauffage, climatisation
  {
    const t = Trade.hvac;
    final furnace = first({'furnace', 'air_handler'});
    for (final (k, down, up) in [
      (MemberKind.duct, 'floor_register', 'ceiling_register'),
      (MemberKind.ductReturn, '', 'return_grille'),
    ]) {
      final low = all((x) => x.id == down), high = all((x) => x.id == up);
      if (low.isEmpty && high.isEmpty) continue;
      if (furnace == null) {
        notes.add((
          t,
          const Bi(
            'Placez la fournaise ou l’appareil de traitement d’air pour tracer les conduits.',
            'Place the furnace or air handler to route ducts.',
          ),
        ));
      }
      final side = k == MemberKind.duct ? rat('15/100') : rat('-15/100');
      for (final (g, z) in [
        (low, rat('-22/100')),
        (
          high,
          plan.ceiling + (k == MemberKind.duct ? rat('12/100') : rat('30/100')),
        ),
      ]) {
        if (g.isEmpty) continue;
        for (final i in g) {
          vertical(k, t, i.at, mid(i), z);
        }
        final from = furnace == null
            ? g.first.at
            : Pt(furnace.at.x + side, furnace.at.y);
        if (furnace != null) vertical(k, t, from, mid(furnace), z);
        tree(k, t, from, [
          for (final i in g)
            if (furnace != null || i != g.first) i.at,
        ], z);
      }
    }
    // Têtes murales reliées à l'unité extérieure.
    final heads = all((x) => x.id == 'heat_pump');
    final outside = first({'heat_pump_outdoor'});
    if (heads.isNotEmpty) {
      if (outside == null) {
        notes.add((
          t,
          const Bi(
            'Placez l’unité extérieure pour tracer les lignes de réfrigérant.',
            'Place the outdoor unit to route refrigerant lines.',
          ),
        ));
      } else {
        for (final h in heads) {
          vertical(MemberKind.refrigerant, t, outside.at, mid(outside), mid(h));
          elbow(MemberKind.refrigerant, t, outside.at, h.at, mid(h));
        }
      }
    }
    // Radiateurs à eau.
    final radiators = all((x) => x.id == 'radiator');
    final boiler = first({'boiler'});
    if (radiators.isNotEmpty) {
      final z = _under - rat('3/100');
      for (final i in radiators) {
        vertical(MemberKind.hydronic, t, i.at, z, mid(i));
      }
      if (boiler == null) {
        notes.add((
          t,
          const Bi(
            'Placez la chaudière pour y relier les radiateurs.',
            'Place the boiler to connect radiators.',
          ),
        ));
      } else {
        vertical(MemberKind.hydronic, t, boiler.at, z, mid(boiler));
      }
      tree(MemberKind.hydronic, t, (boiler ?? radiators.first).at, [
        for (final i in radiators)
          if (boiler != null || i != radiators.first) i.at,
      ], z);
    }
    // Sorties d'air vers le mur extérieur le plus proche.
    for (final i in all(
      (x) => const {'exhaust_fan', 'hood', 'dryer', 'hrv'}.contains(x.id),
    )) {
      final z = switch (i.type) {
        'exhaust_fan' => top(i) + rat('1/10'),
        'dryer' => rat('1/10'),
        'hood' => minR(i.elevation + i.height, top(i)),
        _ => mid(i),
      };
      final exit = _outside(plan, i.at);
      if (exit == null) continue;
      vertical(MemberKind.exhaust, t, i.at, mid(i), z);
      if (exit != i.at) {
        runs.add(NetRun(MemberKind.exhaust, t, i.at, exit, z, z));
      }
    }
  }
  return Networks(runs, notes);
}

/// Sortie la plus proche par un trajet parallèle à un axe.
Pt? _outside(Plan plan, Pt p) {
  Pt? best;
  Rational? near;
  for (final l in outlines(plan)) {
    for (var i = 0; i < l.length; i++) {
      final a = l[i], b = l[(i + 1) % l.length];
      for (final alongX in [true, false]) {
        final (pa, pb, pv) = alongX ? (a.y, b.y, p.y) : (a.x, b.x, p.x);
        if (pa == pb || pv < minR(pa, pb) || pv > maxR(pa, pb)) continue;
        final k = (pv - pa) / (pb - pa);
        final q = a + (b - a) * k;
        final hit = alongX ? Pt(q.x, p.y) : Pt(p.x, q.y);
        final d = (hit.x - p.x).abs() + (hit.y - p.y).abs();
        if (near == null || d < near) (near, best) = (d, hit);
      }
    }
  }
  return best;
}

// ------------------------------------------------------------------- Métré

Calculator _calc(String id, Bi name) => Calculator(
  id: id,
  name: name,
  family: Family.technical,
  status: ResultStatus.nonCertified,
  params: [
    lengthParam(
      'stock',
      'Longueur par rouleau ou barre',
      'Length per coil or bar',
      optional: true,
      source: ParamSource.manufacturer,
    ),
    wasteParam(10),
  ],
  compute: (_) => throw nothingRouted,
);

const nothingRouted = EngineException(
  'nothing_to_compute',
  Bi(
    'Aucun appareil à raccorder dans les pièces choisies.',
    'Nothing to connect in the selected rooms.',
  ),
);

/// Longueurs des tracés schématiques, par métier.
final Map<Trade, Calculator> networkCalculators = {
  Trade.electrical: _calc(
    'net_electrical',
    const Bi('Câblage tracé au plan', 'Cabling routed on plan'),
  ),
  Trade.plumbing: _calc(
    'net_plumbing',
    const Bi('Tuyauterie tracée au plan', 'Piping routed on plan'),
  ),
  Trade.hvac: _calc(
    'net_hvac',
    const Bi(
      'Conduits et lignes CVC tracés au plan',
      'Ducts and HVAC lines routed on plan',
    ),
  ),
};

const Map<MemberKind, Bi> _lines = {
  MemberKind.cable: Bi('Câble électrique', 'Electrical cable'),
  MemberKind.pipeCold: Bi('Tuyau d’eau froide', 'Cold water pipe'),
  MemberKind.pipeHot: Bi('Tuyau d’eau chaude', 'Hot water pipe'),
  MemberKind.drain: Bi('Tuyau d’évacuation', 'Drain pipe'),
  MemberKind.duct: Bi('Conduit d’alimentation', 'Supply duct'),
  MemberKind.ductReturn: Bi('Conduit de retour', 'Return duct'),
  MemberKind.exhaust: Bi('Conduit d’évacuation d’air', 'Exhaust duct'),
  MemberKind.refrigerant: Bi('Ligne de réfrigérant', 'Refrigerant line'),
  MemberKind.hydronic: Bi('Tuyau de chauffage', 'Heating pipe'),
};

Computed networkTakeoff(Trade t, Plan plan, List<Room> rooms, Params p) {
  final n = networksOf(plan, rooms: rooms);
  final kinds = {
    for (final r in n.runs)
      if (r.trade == t) r.kind,
  };
  if (kinds.isEmpty) throw nothingRouted;
  return Computed(
    [
      for (final k in _lines.keys)
        if (kinds.contains(k))
          EstimateLine.compute(
            materialId: 'net.${k.name}',
            label: _lines[k]!,
            net: Quantity(n.length(k), Dimension.linear),
            waste: p.pct('waste'),
            packageSize: p.maybe('stock'),
            packageLabel: const Bi('longueur', 'length'),
            formula: const Bi(
              'somme des tronçons tracés au plan × (1 + pertes)',
              'sum of runs routed on plan × (1 + waste)',
            ),
          ),
    ],
    warnings: [
      const Bi(
        'Tracé schématique à angles droits : calibres, diamètres, circuits, protections, pentes, évents et débits ne sont pas déterminés. Le parcours réel sera différent.',
        'Schematic right-angle routing: gauges, diameters, circuits, protection, slopes, vents and airflow are not determined. The actual route will differ.',
      ),
      for (final (trade, note) in n.notes)
        if (trade == t) note,
    ],
  );
}

/// Demi-côté dessiné d'un tronçon, en mètres. Affichage seulement.
double drawnRadius(MemberKind k) => switch (k) {
  MemberKind.cable => .009,
  MemberKind.drain => .032,
  MemberKind.duct || MemberKind.ductReturn => .075,
  MemberKind.exhaust => .05,
  MemberKind.refrigerant => .02,
  _ => .013,
};

/// Boîte droite autour d'un tronçon : (x0, x1, y0, y1, z0, z1).
(double, double, double, double, double, double) runBox(NetRun r) {
  final e = drawnRadius(r.kind);
  final ax = r.a.x.toDouble(), bx = r.b.x.toDouble();
  final ay = r.a.y.toDouble(), by = r.b.y.toDouble();
  return (
    math.min(ax, bx) - e,
    math.max(ax, bx) + e,
    math.min(ay, by) - e,
    math.max(ay, by) + e,
    r.za.toDouble() - e,
    r.zb.toDouble() + e,
  );
}
