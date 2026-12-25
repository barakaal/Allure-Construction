import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'items.dart';
import 'numeric.dart';
import 'placement.dart';
import 'plan.dart';
import 'quantity.dart';
import 'text.dart';

/// Emplacement recherché pour un objet d'un ensemble.
enum Spot {
  /// Contre un mur, à partir d'un coin.
  corner,

  /// Contre un mur, au plus près du milieu.
  middle,

  /// Au centre de la pièce.
  centre,

  /// Près d'une porte, du côté libre.
  door,

  /// Devant le premier objet du type indiqué.
  front,

  /// À côté du premier objet du type indiqué, contre le même mur.
  beside,

  /// Sur le premier objet du type indiqué.
  on,

  /// Autour du premier objet du type indiqué, tourné vers lui.
  around,
}

@immutable
class KitItem {
  const KitItem(this.type, this.spot, {this.of, this.count = 1});
  final String type;
  final Spot spot;
  final String? of;
  final int count;
}

/// Ensemble de départ : une pièce type et ce qu'on y trouve. Disposition
/// calculée, indicative, entièrement modifiable.
@immutable
class RoomKit {
  const RoomKit(
    this.id,
    this.name,
    this.feet,
    this.items, {
    this.floor,
    this.paint,
  });
  final String id;
  final Bi name;

  /// Dimensions intérieures suggérées, en pieds.
  final (int, int) feet;
  final List<KitItem> items;
  final String? floor, paint;
}

const List<RoomKit> roomKits = [
  RoomKit(
    'living',
    Bi('Salon', 'Living room'),
    (16, 13),
    [
      KitItem('sofa', Spot.middle),
      KitItem('coffee_table', Spot.front, of: 'sofa'),
      KitItem('tv_stand', Spot.middle),
      KitItem('floor_lamp', Spot.corner),
      KitItem('plant', Spot.corner),
      KitItem('armchair', Spot.corner),
      KitItem('art', Spot.middle),
      KitItem('ceiling_light', Spot.centre),
      KitItem('switch', Spot.door),
      KitItem('outlet', Spot.middle, count: 4),
      KitItem('outlet_data', Spot.middle),
    ],
    paint: 'EEF0EE',
    floor: 'oak',
  ),
  RoomKit(
    'kitchen',
    Bi('Cuisine', 'Kitchen'),
    (14, 12),
    [
      KitItem('fridge', Spot.corner),
      KitItem('sink_cabinet', Spot.middle),
      KitItem('dishwasher', Spot.beside, of: 'sink_cabinet'),
      KitItem('drawer_cabinet', Spot.beside, of: 'sink_cabinet'),
      KitItem('range', Spot.middle),
      KitItem('hood', Spot.on, of: 'range'),
      KitItem('base_cabinet', Spot.beside, of: 'range', count: 2),
      KitItem('microwave', Spot.on, of: 'base_cabinet'),
      KitItem('upper_cabinet', Spot.middle, count: 2),
      KitItem('round_table', Spot.centre),
      KitItem('dining_chair', Spot.around, of: 'round_table', count: 4),
      KitItem('pendant', Spot.centre),
      KitItem('switch', Spot.door),
      KitItem('outlet_gfci', Spot.middle, count: 2),
      KitItem('outlet_240', Spot.middle),
    ],
    floor: 'white_tile',
    paint: 'BFD0C3',
  ),
  RoomKit(
    'bathroom',
    Bi('Salle de bain', 'Bathroom'),
    (9, 7),
    [
      KitItem('bathtub', Spot.corner),
      KitItem('vanity', Spot.middle),
      KitItem('mirror', Spot.on, of: 'vanity'),
      KitItem('toilet', Spot.middle),
      KitItem('towel_bar', Spot.middle),
      KitItem('ceiling_light', Spot.centre),
      KitItem('exhaust_fan', Spot.corner),
      KitItem('switch', Spot.door),
      KitItem('outlet_gfci', Spot.middle),
    ],
    floor: 'slate_tile',
    paint: 'BCD3DE',
  ),
  RoomKit(
    'bedroom',
    Bi('Chambre', 'Bedroom'),
    (13, 12),
    [
      KitItem('bed_queen', Spot.middle),
      KitItem('nightstand', Spot.beside, of: 'bed_queen', count: 2),
      KitItem('table_lamp', Spot.on, of: 'nightstand'),
      KitItem('dresser', Spot.middle),
      KitItem('wardrobe', Spot.corner),
      KitItem('art', Spot.middle),
      KitItem('ceiling_light', Spot.centre),
      KitItem('smoke_detector', Spot.corner),
      KitItem('switch', Spot.door),
      KitItem('outlet', Spot.middle, count: 4),
    ],
    floor: 'carpet',
    paint: 'DDD3C4',
  ),
  RoomKit(
    'dining',
    Bi('Salle à manger', 'Dining room'),
    (13, 12),
    [
      KitItem('dining_table', Spot.centre),
      KitItem('dining_chair', Spot.around, of: 'dining_table', count: 6),
      KitItem('buffet', Spot.middle),
      KitItem('vase', Spot.on, of: 'dining_table'),
      KitItem('pendant', Spot.centre),
      KitItem('mirror', Spot.on, of: 'buffet'),
      KitItem('plant', Spot.corner),
      KitItem('switch', Spot.door),
      KitItem('outlet', Spot.middle, count: 3),
    ],
    floor: 'herringbone',
    paint: 'E9C9BC',
  ),
  RoomKit(
    'office',
    Bi('Bureau', 'Office'),
    (11, 10),
    [
      KitItem('desk', Spot.middle),
      KitItem('computer', Spot.on, of: 'desk'),
      KitItem('office_chair', Spot.front, of: 'desk'),
      KitItem('bookcase', Spot.corner, count: 2),
      KitItem('plant', Spot.corner),
      KitItem('ceiling_light', Spot.centre),
      KitItem('switch', Spot.door),
      KitItem('outlet', Spot.middle, count: 3),
      KitItem('outlet_data', Spot.middle),
    ],
    floor: 'walnut',
    paint: 'C9CDD0',
  ),
  RoomKit(
    'laundry',
    Bi('Buanderie', 'Laundry room'),
    (9, 7),
    [
      KitItem('washer', Spot.corner),
      KitItem('dryer', Spot.beside, of: 'washer'),
      KitItem('laundry_sink', Spot.beside, of: 'dryer'),
      KitItem('water_heater', Spot.corner),
      KitItem('ceiling_light', Spot.centre),
      KitItem('switch', Spot.door),
      KitItem('outlet_240', Spot.middle),
      KitItem('outlet_gfci', Spot.middle),
      KitItem('floor_drain', Spot.centre),
    ],
    floor: 'slate_tile',
    paint: 'EEF0EE',
  ),
];

RoomKit roomKit(String id) => roomKits.firstWhere((k) => k.id == id);

final Rational _step = Quantity.of(1, Unit.inch).si;

/// Crée une pièce type : murs, porte, fenêtre, finitions et contenu.
Plan addKitRoom(
  Plan plan,
  RoomKit kit, {
  required String name,
  required Pt origin,
  required Quantity thickness,
  bool furnished = true,
}) {
  var p = plan.addRectangle(
    name: name,
    length: Quantity.of(kit.feet.$1, Unit.foot),
    width: Quantity.of(kit.feet.$2, Unit.foot),
    height: Quantity.of(8, Unit.foot),
    thickness: thickness,
    origin: origin,
  );
  final r = p.rooms.values.last, walls = p.wallsOf(r);
  OpeningStyle style(String id) => openingStyles.firstWhere((s) => s.id == id);
  final len = p.wallLength(walls[0]);
  p = addOpeningAt(p, style('swing'), walls[0].id, len / rat(5), step: _step);
  p = addOpeningAt(
    p,
    style('casement'),
    walls[2].id,
    p.wallLength(walls[2]) / rat(2),
    step: _step,
  );
  p = p.updateRoom(r.id, floor: kit.floor, paint: kit.paint);
  return furnished ? furnishRoom(p, r.id, kit) : p;
}

/// Place le contenu de [kit] sans chevauchement ni devant les portes. Un objet
/// qui ne trouve pas de place est simplement omis.
Plan furnishRoom(Plan plan, String roomId, RoomKit kit) {
  final room = plan.rooms[roomId]!;
  final faces = [
    for (final f in wallFaces(plan, outside: false))
      if (f.roomId == roomId) f,
  ];
  final inner = [
    for (final p in plan.interior(room).points)
      (p.x.toDouble(), p.y.toDouble()),
  ];
  final centre = _centre(plan, room);

  // Zones réservées : dégagement des portes et surface des fenêtres.
  final doors = <Item>[], windows = <Item>[];
  final doorSpots = <(WallFace, Rational)>[];
  for (final f in faces) {
    final w = plan.walls[f.wallId]!, u = (f.to - f.from).unit;
    final dir = (plan.end(w) - plan.start(w)).unit;
    for (final o in plan.openingsOf(f.wallId)) {
      final c = plan.start(w) + dir * (o.offset + o.width / rat(2));
      final s = (c - f.from).dot(u);
      final window = o.kind == OpeningKind.window;
      final zone = against(
        plan,
        Item(
          type: '',
          at: c,
          angle: Rational.zero,
          width: o.width,
          depth: window
              ? rat('1/10')
              : maxR(rat('8/10'), minR(o.width, rat(1))),
          height: o.height,
          elevation: o.sill,
        ),
        f,
        s,
      );
      (window ? windows : doors).add(zone);
      if (!window) {
        doorSpots
          ..add((f, s + o.width / rat(2) + rat('2/10')))
          ..add((f, s - o.width / rat(2) - rat('2/10')));
      }
    }
  }

  var out = plan;
  final placed = [...plan.itemsIn(room)];
  bool small(Item i) => itemType(i.type).tag != null;

  bool fits(Item i) {
    for (final (x, y) in ItemFrame(i).corners) {
      if (!_within(x, y, inner)) return false;
    }
    if (i.elevation + i.height > room.ceilingHeight) return false;
    if (doors.any((z) => itemsCollide(i, z))) return false;
    if (itemType(i.type).mount != Mount.ceiling &&
        windows.any((z) => itemsCollide(i, z))) {
      return false;
    }
    return !placed.any((o) => small(i) == small(o) && itemsCollide(i, o));
  }

  bool add(Item i) {
    if (!fits(i)) return false;
    out = out.addItem(i);
    placed.add(out.items.values.last);
    return true;
  }

  final order = [...faces]..sort((a, b) => b.length.compareTo(a.length));
  var turn = 0;

  bool alongWall(Item i, Spot spot) {
    for (var k = 0; k < order.length; k++) {
      final f = order[(turn + k) % order.length];
      final span = f.length - i.width;
      if (span.signum < 0) continue;
      final half = i.width / rat(2), step = _step * rat(3);
      final n = (span / step).toDouble().floor();
      final mid = snapTo(span / rat(2), _step);
      for (var j = 0; j <= n * 2 + 1; j++) {
        // Depuis le milieu en s'écartant, ou alternativement depuis les coins.
        final d = step * rat((j + 1) ~/ 2);
        final s = spot == Spot.middle
            ? mid + (j.isEven ? d : -d)
            : (j.isEven ? step * rat(j ~/ 2) : span - step * rat(j ~/ 2));
        if (s.signum < 0 || s > span) continue;
        if (add(against(out, i, f, s + half))) {
          turn = (turn + k + 1) % order.length;
          return true;
        }
      }
    }
    return false;
  }

  Item? host(String? type) => placed.where((i) => i.type == type).firstOrNull;

  /// Point du plan à partir du repère d'un hôte, en mètres.
  Pt beside(Item h, double dx, double dy) {
    final f = ItemFrame(h);
    return Pt(
      fromDouble(f.x + dx * f.c - dy * f.s),
      fromDouble(f.y + dx * f.s + dy * f.c),
    );
  }

  for (final k in kit.items) {
    for (var n = 0; n < k.count; n++) {
      final base = newItem(itemType(k.type));
      final h = host(k.of);
      switch (k.spot) {
        case Spot.middle || Spot.corner:
          if (itemType(k.type).mount == Mount.ceiling) {
            final p = plan.interior(room).points.first;
            final q = p + (centre - p) * rat('2/5');
            add(placeItem(out, base, q, step: _step));
          } else {
            alongWall(base, k.spot);
          }
        case Spot.centre:
          add(placeItem(out, base, centre, step: _step).copyWith(at: centre));
        case Spot.door:
          for (final (f, s) in doorSpots) {
            if (s < base.width || s > f.length - base.width) continue;
            if (add(against(out, base, f, s))) break;
          }
        case Spot.front:
          if (h == null) break;
          final gap = itemType(h.type).id == 'desk' ? 0.05 : 0.4;
          final y = -(h.depth + base.depth).toDouble() / 2 - gap;
          add(
            base.copyWith(
              at: beside(h, 0, y),
              angle: k.type == 'office_chair'
                  ? rotateItem(h, rat(180)).angle
                  : h.angle,
            ),
          );
        case Spot.beside:
          if (h == null) break;
          for (final host in placed.where((i) => i.type == k.of).toList()) {
            var done = false;
            for (final side in n.isEven ? [1, -1] : [-1, 1]) {
              final x = side * (host.width + base.width).toDouble() / 2;
              final y = (host.depth - base.depth).toDouble() / 2;
              if (add(
                base.copyWith(
                  at: beside(host, x, y),
                  angle: host.angle,
                  wallId: () => host.wallId,
                ),
              )) {
                done = true;
                break;
              }
            }
            if (done) break;
          }
        case Spot.on:
          if (h == null) break;
          final t = itemType(k.type);
          final onWall = t.mount == Mount.wall;
          add(
            base.copyWith(
              at: beside(
                h,
                0,
                onWall ? (h.depth - base.depth).toDouble() / 2 : 0,
              ),
              angle: h.angle,
              elevation: onWall ? null : h.elevation + h.height,
              wallId: () => onWall ? h.wallId : null,
            ),
          );
        case Spot.around:
          if (h == null) break;
          final w = h.width.toDouble(), d = h.depth.toDouble();
          final c = base.depth.toDouble();
          // Deux longs côtés d'abord, puis les bouts.
          final long = k.count > 4 ? 2 : 1;
          final seats = <(double, double, int)>[
            for (var j = 0; j < long; j++) ...[
              (w * ((j + .5) / long - .5), -d / 2 - c * .25, 180),
              (w * ((j + .5) / long - .5), d / 2 + c * .25, 0),
            ],
            (-w / 2 - c * .25, 0, 90),
            (w / 2 + c * .25, 0, 270),
          ];
          if (n >= seats.length) break;
          final (x, y, a) = seats[n];
          final i = base.copyWith(
            at: beside(h, x, y),
            angle: rotateItem(h, rat(a)).angle,
          );
          // Une chaise glisse sous la table : seul l'espace autour compte.
          placed.remove(h);
          add(i);
          placed.insert(0, h);
      }
    }
  }
  return out;
}

Pt _centre(Plan plan, Room room) {
  final pts = plan.interior(room).points;
  final x = pts.map((p) => p.x), y = pts.map((p) => p.y);
  final c = Pt(
    (x.reduce(minR) + x.reduce(maxR)) / rat(2),
    (y.reduce(minR) + y.reduce(maxR)) / rat(2),
  );
  return locate(c, pts) == Side.inside ? c : interiorPoint(pts);
}

/// Point dans le polygone, bord compris à 5 mm près.
bool _within(double x, double y, List<(double, double)> poly) {
  var inside = false;
  for (var i = 0; i < poly.length; i++) {
    final (ax, ay) = poly[i];
    final (bx, by) = poly[(i + 1) % poly.length];
    final dx = bx - ax, dy = by - ay;
    final t = (((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)).clamp(
      0.0,
      1.0,
    );
    final ex = x - ax - dx * t, ey = y - ay - dy * t;
    if (ex * ex + ey * ey < 2.5e-5) return true;
    if ((ay > y) != (by > y) && x < ax + (y - ay) * dx / dy) inside = !inside;
  }
  return inside;
}
