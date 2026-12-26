import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'building.dart';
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

/// Place d'un plan dans la maison.
@immutable
class Storeys {
  const Storeys._(this.house, this.at);

  /// Situe [id] dans [house]; [plan] remplace sa version connue. `null` si ce
  /// plan est à part ou vide.
  static Storeys? of(Building house, String id, Plan plan) {
    final k = house.indexOf(id);
    if (k < 0) return null;
    final h = identical(house.levels[k].plan, plan)
        ? house
        : house.replace(id, plan);
    final at = h.indexOf(id);
    return at < 0 ? null : Storeys._(h, at);
  }

  final Building house;

  /// Rang du plan étudié.
  final int at;

  List<(Plan, Rational)> get levels => [
    for (final l in house.levels) (l.plan, l.base),
  ];
}

/// Tracés schématiques des réseaux de [plan], à angles droits et toujours les
/// mêmes pour une même maison. Aucun calibre, diamètre, circuit, débit, pente
/// ou évent n'est déterminé.
///
/// Avec [within], une source posée sur un autre niveau dessert celui-ci par
/// une colonne verticale; chaque niveau compte la part qui le traverse. Pour
/// une partie des pièces ([rooms]), les colonnes des autres niveaux ne sont
/// pas comptées.
Networks networksOf(Plan plan, {List<Room>? rooms, Storeys? within}) {
  final some = rooms != null && rooms.length < plan.rooms.length;
  if (within == null) {
    if (some) return _Router([(plan, Rational.zero)], 0, rooms).route().single;
    return _solo[plan] ??= _Router(
      [(plan, Rational.zero)],
      0,
      null,
    ).route().single;
  }
  if (!some) return houseNetworks(within.house)[within.at];
  return _Router(within.levels, within.at, rooms).route()[within.at];
}

/// Réseaux de toute la maison, un par niveau.
List<Networks> houseNetworks(Building house) =>
    _whole[house] ??= house.levels.isEmpty
    ? const []
    : _Router(
        [for (final l in house.levels) (l.plan, l.base)],
        0,
        null,
      ).route();

/// Plans et maisons sont immuables : un même tracé sert à la vue et aux
/// trois métiers de la liste de matériaux.
final _solo = Expando<Networks>();
final _whole = Expando<List<Networks>>();

Rational _mid(Item i) => i.elevation + i.height / rat(2);
Rational _gap(Pt a, Pt b) => (a.x - b.x).abs() + (a.y - b.y).abs();

/// Appareils d'un niveau à desservir à une hauteur donnée.
typedef _Served = ({int level, List<Item> items, Rational z});

class _Router {
  _Router(this.levels, this.at, this.rooms)
    : runs = [for (final _ in levels) <NetRun>[]],
      notes = [for (final _ in levels) <(Trade, Bi)>[]];
  final List<(Plan, Rational)> levels;
  final int at;

  /// Pièces retenues au niveau [at]; les autres niveaux ne donnent alors que
  /// leurs sources.
  final List<Room>? rooms;
  final List<List<NetRun>> runs;
  final List<List<(Trade, Bi)>> notes;

  Plan plan(int l) => levels[l].$1;
  Rational base(int l) => levels[l].$2;

  late final _chosen = [
    for (var l = 0; l < levels.length; l++)
      rooms == null
          ? plan(l).items.values.toList()
          : (l == at ? plan(l).itemsOf(rooms!) : const <Item>[]),
  ];

  List<Item> all(int l, bool Function(ItemType t) test) => [
    for (final i in _chosen[l])
      if (test(itemType(i.type))) i,
  ];

  /// Source la plus proche : le niveau même, puis dessous, puis dessus.
  (int, Item)? source(int l, Set<String> types) {
    for (var d = 0; d < levels.length; d++) {
      for (final k in {l - d, l + d}) {
        if (k < 0 || k >= levels.length) continue;
        final i = plan(k).items.values
            .where((i) => types.contains(i.type))
            .firstOrNull;
        if (i != null) return (k, i);
      }
    }
    return null;
  }

  Rational top(int l, Item i) =>
      plan(l).roomAt(i.at)?.ceilingHeight ?? plan(l).ceiling;

  void vertical(int l, MemberKind k, Trade t, Pt at, Rational a, Rational b) {
    if (a != b) runs[l].add(NetRun(k, t, at, at, minR(a, b), maxR(a, b)));
  }

  /// Colonne entre deux hauteurs mesurées depuis le rez-de-chaussée, répartie
  /// entre les niveaux traversés.
  void column(MemberKind k, Trade t, Pt at, Rational a, Rational b) {
    final lo = minR(a, b), hi = maxR(a, b);
    for (var l = 0; l < levels.length; l++) {
      final from = l == 0 ? lo : maxR(lo, base(l));
      final to = l == levels.length - 1 ? hi : minR(hi, base(l + 1));
      if (from < to) vertical(l, k, t, at, from - base(l), to - base(l));
    }
  }

  /// Équerre à la hauteur [z]; le coude reste dans la maison si possible.
  void elbow(int l, MemberKind k, Trade t, Pt a, Pt b, Rational z) {
    final one = Pt(b.x, a.y), two = Pt(a.x, b.y), p = plan(l);
    final c = p.roomAt(one) != null || p.roomAt(two) == null ? one : two;
    for (final (u, v) in [(a, c), (c, b)]) {
      if (u != v) runs[l].add(NetRun(k, t, u, v, z, z));
    }
  }

  /// Arbre de proche en proche depuis [root] (Prim), à la hauteur [z].
  void tree(int l, MemberKind k, Trade t, Pt root, List<Pt> ends, Rational z) {
    final placed = [root], left = [...ends];
    while (left.isNotEmpty) {
      var bi = 0, bj = 0;
      Rational? best;
      for (var i = 0; i < left.length; i++) {
        for (var j = 0; j < placed.length; j++) {
          final d = _gap(left[i], placed[j]);
          if (best == null || d < best) (best, bi, bj) = (d, i, j);
        }
      }
      elbow(l, k, t, placed[bj], left[bi], z);
      placed.add(left.removeAt(bi));
    }
  }

  /// Où monter depuis [from] pour rester dans tous les niveaux [through] :
  /// à l'aplomb de la source, sinon sous l'appareil desservi le plus proche.
  Pt shaft(Pt from, Iterable<int> through, List<Pt> ends) {
    bool fits(Pt p) => through.every((l) => plan(l).roomAt(p) != null);
    if (fits(from)) return from;
    final near = [...ends]
      ..sort((a, b) => _gap(a, from).compareTo(_gap(b, from)));
    return near.where(fits).firstOrNull ?? from;
  }

  static Iterable<int> _between(int a, int b) => [
    for (var l = math.min(a, b); l <= math.max(a, b); l++)
      if (l != a) l,
  ];

  /// Relie chaque groupe à sa source : une colonne commune par source, puis un
  /// arbre par niveau.
  void supply(
    MemberKind k,
    Trade t,
    Set<String> types,
    List<_Served> groups, {
    required Rational Function(Item) leave,
    required Rational Function(int) cross,
    required Bi missing,
    String shift = '0',
  }) {
    Pt moved(Pt p) => Pt(p.x + rat(shift), p.y);
    final by = <(int, String), (Item, List<_Served>)>{};
    for (final g in groups) {
      if (g.items.isEmpty) continue;
      final s = source(g.level, types);
      if (s == null) {
        if (!notes[g.level].contains((t, missing))) {
          notes[g.level].add((t, missing));
        }
        tree(g.level, k, t, moved(g.items.first.at), [
          for (final i in g.items.skip(1)) moved(i.at),
        ], g.z);
      } else {
        (by[(s.$1, s.$2.id)] ??= (s.$2, [])).$2.add(g);
      }
    }
    for (final MapEntry(key: (home, _), value: (from, to)) in by.entries) {
      final start = moved(from.at), z0 = base(home) + leave(from);
      final away = [
        for (final g in to)
          if (g.level != home) g,
      ];
      final up = away.isEmpty
          ? start
          : shaft(
              start,
              {for (final g in away) ..._between(home, g.level)},
              [
                for (final g in away)
                  for (final i in g.items) moved(i.at),
              ],
            );
      final near = [
        z0,
        for (final g in to)
          if (g.level == home) base(home) + g.z,
      ];
      final far = [for (final g in away) base(g.level) + g.z];
      if (up == start) {
        final all = [...near, ...far];
        column(k, t, start, all.reduce(minR), all.reduce(maxR));
      } else {
        // La colonne est décalée : traverser d'abord le niveau de la source.
        final z = base(home) + cross(home);
        near.add(z);
        column(k, t, start, near.reduce(minR), near.reduce(maxR));
        elbow(home, k, t, start, up, cross(home));
        final all = [z, ...far];
        column(k, t, up, all.reduce(minR), all.reduce(maxR));
      }
      for (final g in to) {
        tree(g.level, k, t, g.level == home ? start : up, [
          for (final i in g.items)
            if (i.id != from.id) moved(i.at),
        ], g.z);
      }
    }
  }

  List<Networks> route() {
    _cables();
    _pipes();
    _air();
    return [
      for (var l = 0; l < levels.length; l++) Networks(runs[l], notes[l]),
    ];
  }

  // ---------------------------------------------------------- Électricité

  /// Un câble par pièce, et un par gros appareil, depuis le panneau.
  void _cables() {
    const k = MemberKind.cable, t = Trade.electrical;
    for (var l = 0; l < levels.length; l++) {
      final devices = all(l, isPowered);
      if (devices.isEmpty) continue;
      final z = plan(l).ceiling;
      final groups = <String, List<Item>>{};
      for (final i in devices) {
        vertical(l, k, t, i.at, minR(_mid(i), top(l, i)), top(l, i));
        final g = _alone.contains(i.type)
            ? 'x${i.id}'
            : 'r${plan(l).roomAt(i.at)?.id}';
        (groups[g] ??= []).add(i);
      }
      final from = source(l, {'panel'});
      if (from == null) {
        notes[l].add((
          t,
          const Bi(
            'Placez le panneau électrique pour tracer les câbles jusqu’à lui.',
            'Place the electrical panel to route cables to it.',
          ),
        ));
      }
      var foot = from?.$2.at;
      if (from != null && from.$1 != l) {
        foot = shaft(from.$2.at, _between(from.$1, l), [
          for (final i in devices) i.at,
        ]);
      }
      for (final g in groups.values) {
        // Entrée de la pièce : l'appareil le plus proche du panneau.
        final pts = [for (final i in g) i.at];
        final near = foot ?? pts.first;
        pts.sort((a, b) => _gap(a, near).compareTo(_gap(b, near)));
        if (from != null) {
          final (home, panel) = from;
          final low = base(home) + _mid(panel), high = base(l) + z;
          if (foot == panel.at) {
            column(k, t, panel.at, low, high);
          } else {
            final over = plan(home).ceiling;
            vertical(home, k, t, panel.at, _mid(panel), over);
            elbow(home, k, t, panel.at, foot!, over);
            column(k, t, foot, base(home) + over, high);
          }
          elbow(l, k, t, foot!, pts.first, z);
        }
        tree(l, k, t, pts.first, pts.sublist(1), z);
      }
    }
  }

  // ------------------------------------------------------------ Plomberie

  void _pipes() {
    const t = Trade.plumbing;
    // Un léger décalage sépare les tuyaux dans la vue.
    void water(
      MemberKind k,
      bool Function((bool, bool, bool)) f,
      String from,
      String shift,
      Rational z,
      Bi missing,
    ) {
      final groups = <_Served>[
        for (var l = 0; l < levels.length; l++)
          (
            level: l,
            items: all(l, (x) {
              final p = plumbedItems[x.id];
              return p != null && f(p);
            }),
            z: z,
          ),
      ];
      final h = rat('6/10');
      for (final g in groups) {
        for (final i in g.items) {
          final at = Pt(i.at.x + rat(shift), i.at.y);
          vertical(g.level, k, t, at, z, minR(_mid(i), h));
        }
      }
      supply(
        k,
        t,
        {from},
        groups,
        leave: (i) => minR(_mid(i), h),
        cross: (_) => z,
        missing: missing,
        shift: shift,
      );
    }

    water(
      MemberKind.pipeCold,
      (x) => x.$1,
      'water_main',
      '1/10',
      _under,
      const Bi(
        'Placez l’entrée d’eau pour y relier l’eau froide.',
        'Place the water main to connect cold water.',
      ),
    );
    water(
      MemberKind.pipeHot,
      (x) => x.$2,
      'water_heater',
      '-1/10',
      _under - rat('5/100'),
      const Bi(
        'Placez le chauffe-eau pour y relier l’eau chaude.',
        'Place the water heater to connect hot water.',
      ),
    );
    water(
      MemberKind.drain,
      (x) => x.$3,
      'soil_stack',
      '0',
      _under - rat('14/100'),
      const Bi(
        'Placez la colonne d’évacuation pour y relier les renvois.',
        'Place the drain stack to connect drains.',
      ),
    );
  }

  // --------------------------------------------- Chauffage, climatisation

  void _air() {
    const t = Trade.hvac;
    for (final (k, down, up, shift) in [
      (MemberKind.duct, 'floor_register', 'ceiling_register', '15/100'),
      (MemberKind.ductReturn, '', 'return_grille', '-15/100'),
    ]) {
      final over = k == MemberKind.duct ? rat('12/100') : rat('30/100');
      final groups = <_Served>[
        for (var l = 0; l < levels.length; l++) ...[
          (level: l, items: all(l, (x) => x.id == down), z: rat('-22/100')),
          (
            level: l,
            items: all(l, (x) => x.id == up),
            z: plan(l).ceiling + over,
          ),
        ],
      ];
      for (final g in groups) {
        for (final i in g.items) {
          final at = Pt(i.at.x + rat(shift), i.at.y);
          vertical(g.level, k, t, at, _mid(i), g.z);
        }
      }
      supply(
        k,
        t,
        {'furnace', 'air_handler'},
        groups,
        leave: _mid,
        cross: (l) => plan(l).ceiling + over,
        missing: const Bi(
          'Placez la fournaise ou l’appareil de traitement d’air pour tracer les conduits.',
          'Place the furnace or air handler to route ducts.',
        ),
        shift: shift,
      );
    }
    // Têtes murales reliées à l'unité extérieure, une ligne chacune.
    for (var l = 0; l < levels.length; l++) {
      final heads = all(l, (x) => x.id == 'heat_pump');
      if (heads.isEmpty) continue;
      final from = source(l, {'heat_pump_outdoor'});
      if (from == null) {
        notes[l].add((
          t,
          const Bi(
            'Placez l’unité extérieure pour tracer les lignes de réfrigérant.',
            'Place the outdoor unit to route refrigerant lines.',
          ),
        ));
        continue;
      }
      final (home, unit) = from;
      for (final h in heads) {
        const k = MemberKind.refrigerant;
        column(k, t, unit.at, base(home) + _mid(unit), base(l) + _mid(h));
        elbow(l, k, t, unit.at, h.at, _mid(h));
      }
    }
    // Radiateurs à eau.
    final z = _under - rat('3/100');
    final radiators = <_Served>[
      for (var l = 0; l < levels.length; l++)
        (level: l, items: all(l, (x) => x.id == 'radiator'), z: z),
    ];
    for (final g in radiators) {
      for (final i in g.items) {
        vertical(g.level, MemberKind.hydronic, t, i.at, z, _mid(i));
      }
    }
    supply(
      MemberKind.hydronic,
      t,
      {'boiler'},
      radiators,
      leave: _mid,
      cross: (_) => z,
      missing: const Bi(
        'Placez la chaudière pour y relier les radiateurs.',
        'Place the boiler to connect radiators.',
      ),
    );
    // Sorties d'air vers le mur extérieur le plus proche.
    for (var l = 0; l < levels.length; l++) {
      for (final i in all(
        l,
        (x) => const {'exhaust_fan', 'hood', 'dryer', 'hrv'}.contains(x.id),
      )) {
        final z = switch (i.type) {
          'exhaust_fan' => top(l, i) + rat('1/10'),
          'dryer' => rat('1/10'),
          'hood' => minR(i.elevation + i.height, top(l, i)),
          _ => _mid(i),
        };
        final exit = _outside(plan(l), i.at);
        if (exit == null) continue;
        vertical(l, MemberKind.exhaust, t, i.at, _mid(i), z);
        if (exit != i.at) {
          runs[l].add(NetRun(MemberKind.exhaust, t, i.at, exit, z, z));
        }
      }
    }
  }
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

Computed networkTakeoff(
  Trade t,
  Plan plan,
  List<Room> rooms,
  Params p, {
  Storeys? within,
}) {
  final n = networksOf(plan, rooms: rooms, within: within);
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
