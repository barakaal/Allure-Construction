import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:rational/rational.dart';

import 'geometry.dart';
import 'numeric.dart';
import 'quantity.dart';
import 'shell.dart';
import 'stairs.dart';
import 'text.dart';

enum OpeningKind { door, window, passage }

/// Un brouillon provient d'un relevé non confirmé par l'utilisateur.
enum RoomStatus { draft, confirmed }

enum Provenance { manual, ar, lidar, fixture }

/// Mur du graphe : segment d'axe entre deux nœuds, partagé par les pièces.
@immutable
class Wall {
  const Wall({
    required this.id,
    required this.a,
    required this.b,
    required this.thickness,
    required this.height,
    this.loadBearing = false,
    this.locked = false,
  });
  final String id, a, b;

  /// En mètres.
  final Rational thickness, height;
  final bool loadBearing;

  /// Longueur confirmée : toute modification est refusée.
  final bool locked;

  Wall copyWith({
    String? a,
    String? b,
    Rational? thickness,
    Rational? height,
    bool? loadBearing,
    bool? locked,
  }) => Wall(
    id: id,
    a: a ?? this.a,
    b: b ?? this.b,
    thickness: thickness ?? this.thickness,
    height: height ?? this.height,
    loadBearing: loadBearing ?? this.loadBearing,
    locked: locked ?? this.locked,
  );

  bool joins(String n, String m) => (a == n && b == m) || (a == m && b == n);
}

/// Ouverture rattachée à un mur; [offset] est mesuré sur l'axe depuis `a`.
@immutable
class Opening {
  const Opening({
    required this.id,
    required this.wallId,
    required this.kind,
    required this.offset,
    required this.width,
    required this.height,
    required this.sill,
    this.style,
    this.hingeAtEnd = false,
    this.swingLeft = true,
  });
  final String id, wallId;
  final OpeningKind kind;
  final Rational offset, width, height, sill;

  /// Modèle affiché (voir `openingStyles`); sans effet sur les quantités.
  final String? style;

  /// Pentures du côté `b`, et battant du côté gauche de a→b.
  final bool hingeAtEnd, swingLeft;

  Rational get end => offset + width;
  Rational get top => sill + height;
  Rational get area => width * height;

  Opening copyWith({
    String? wallId,
    Rational? offset,
    Rational? width,
    Rational? height,
    Rational? sill,
    OpeningKind? kind,
    String? style,
    bool? hingeAtEnd,
    bool? swingLeft,
  }) => Opening(
    id: id,
    wallId: wallId ?? this.wallId,
    kind: kind ?? this.kind,
    offset: offset ?? this.offset,
    width: width ?? this.width,
    height: height ?? this.height,
    sill: sill ?? this.sill,
    style: style ?? this.style,
    hingeAtEnd: hingeAtEnd ?? this.hingeAtEnd,
    swingLeft: swingLeft ?? this.swingLeft,
  );
}

/// Objet posé dans le plan : meuble, appareil, prise, luminaire…
///
/// [at] est le centre au sol. À l'angle 0, le dos regarde +y et la façade −y;
/// [angle] est en degrés, sens antihoraire. Dimensions en mètres.
@immutable
class Item {
  const Item({
    this.id = '',
    required this.type,
    required this.at,
    required this.angle,
    required this.width,
    required this.depth,
    required this.height,
    required this.elevation,
    this.wallId,
    this.color,
    this.steps,
    this.stringers,
  });
  final String id, type;
  final Pt at;
  final Rational angle, width, depth, height, elevation;

  /// Mur auquel l'objet est adossé : il le suit lorsqu'il bouge.
  final String? wallId;

  /// Couleur RRGGBB choisie par l'utilisateur.
  final String? color;

  /// Escalier : nombre de contremarches choisi, sinon calculé.
  final int? steps;

  /// Escalier bâti dans la charpente : nombre de limons. `null` : simple objet
  /// posé.
  final int? stringers;

  Item copyWith({
    String? id,
    Pt? at,
    Rational? angle,
    Rational? width,
    Rational? depth,
    Rational? height,
    Rational? elevation,
    String? Function()? wallId,
    String? Function()? color,
    int? Function()? steps,
    int? Function()? stringers,
  }) => Item(
    id: id ?? this.id,
    type: type,
    at: at ?? this.at,
    angle: angle ?? this.angle,
    width: width ?? this.width,
    depth: depth ?? this.depth,
    height: height ?? this.height,
    elevation: elevation ?? this.elevation,
    wallId: wallId == null ? this.wallId : wallId(),
    color: color == null ? this.color : color(),
    steps: steps == null ? this.steps : steps(),
    stringers: stringers == null ? this.stringers : stringers(),
  );
}

/// Pièce : cycle antihoraire de nœuds.
@immutable
class Room {
  const Room({
    required this.id,
    required this.name,
    required this.nodeIds,
    required this.ceilingHeight,
    this.status = RoomStatus.confirmed,
    this.provenance = Provenance.manual,
    this.floor,
    this.paint,
  });
  final String id, name;
  final List<String> nodeIds;
  final Rational ceilingHeight;
  final RoomStatus status;
  final Provenance provenance;

  /// Décoration : clé de `floorFinishes` et couleur RRGGBB des murs.
  final String? floor, paint;

  Room copyWith({
    String? name,
    List<String>? nodeIds,
    Rational? ceilingHeight,
    RoomStatus? status,
    String? floor,
    String? paint,
  }) => Room(
    id: id,
    name: name ?? this.name,
    nodeIds: nodeIds ?? this.nodeIds,
    ceilingHeight: ceilingHeight ?? this.ceilingHeight,
    status: status ?? this.status,
    provenance: provenance,
    floor: floor ?? this.floor,
    paint: paint ?? this.paint,
  );
}

/// Face intérieure d'un mur vue d'une pièce; [s0]..[s1] sur l'axe du mur.
@immutable
class RoomFace {
  const RoomFace(this.wallId, this.from, this.to, this.s0, this.s1);
  final String wallId;
  final Pt from, to;
  final Rational s0, s1;
  Rational get length => s1 - s0;
}

@immutable
class RoomInterior {
  const RoomInterior(this.points, this.faces);

  /// Contour fini intérieur, antihoraire.
  final List<Pt> points;
  final List<RoomFace> faces;
  Rational get area => signedArea(points);
  Rational get perimeter => perimeterOf(points);
}

EngineException planError(String code, String fr, String en) =>
    EngineException(code, Bi(fr, en));

/// Plan d'un niveau. Immuable : chaque opération renvoie un nouveau plan
/// validé, ou lève une [EngineException] sans rien modifier.
@immutable
class Plan {
  const Plan._(
    this.nodes,
    this.walls,
    this.openings,
    this.rooms,
    this.items,
    this._next, [
    this._shell,
  ]);

  static const empty = Plan._({}, {}, {}, {}, {}, 1);

  final Map<String, Pt> nodes;
  final Map<String, Wall> walls;
  final Map<String, Opening> openings;
  final Map<String, Room> rooms;
  final Map<String, Item> items;
  final int _next;
  final Shell? _shell;

  /// Plans posés sur une même feuille, chacun décalé. Les identifiants du
  /// plan d'ordre i deviennent « i:identifiant ». Pour l'affichage seulement.
  static Plan sheet(List<(Plan plan, Pt shift)> parts) {
    final nodes = <String, Pt>{}, walls = <String, Wall>{};
    final openings = <String, Opening>{}, rooms = <String, Room>{};
    final items = <String, Item>{};
    for (final (i, (plan, shift)) in parts.indexed) {
      String own(String id) => '$i:$id';
      for (final e in plan.nodes.entries) {
        nodes[own(e.key)] = e.value + shift;
      }
      for (final w in plan.walls.values) {
        walls[own(w.id)] = Wall(
          id: own(w.id),
          a: own(w.a),
          b: own(w.b),
          thickness: w.thickness,
          height: w.height,
          loadBearing: w.loadBearing,
          locked: w.locked,
        );
      }
      for (final o in plan.openings.values) {
        openings[own(o.id)] = Opening(
          id: own(o.id),
          wallId: own(o.wallId),
          kind: o.kind,
          offset: o.offset,
          width: o.width,
          height: o.height,
          sill: o.sill,
          style: o.style,
          hingeAtEnd: o.hingeAtEnd,
          swingLeft: o.swingLeft,
        );
      }
      for (final r in plan.rooms.values) {
        rooms[own(r.id)] = Room(
          id: own(r.id),
          name: r.name,
          nodeIds: [for (final n in r.nodeIds) own(n)],
          ceilingHeight: r.ceilingHeight,
          status: r.status,
          provenance: r.provenance,
          floor: r.floor,
          paint: r.paint,
        );
      }
      for (final x in plan.items.values) {
        items[own(x.id)] = x.copyWith(
          id: own(x.id),
          at: x.at + shift,
          wallId: () => x.wallId == null ? null : own(x.wallId!),
        );
      }
    }
    return Plan._(nodes, walls, openings, rooms, items, 1);
  }

  /// Enveloppe du niveau; valeurs de départ si rien n'a été choisi.
  Shell get shell => _shell ?? Shell.initial;

  /// Plafond le plus haut : le plancher suivant repose dessus.
  Rational get ceiling => rooms.isEmpty
      ? rat('24384/10000')
      : rooms.values.map((r) => r.ceilingHeight).reduce(maxR);

  /// De plancher fini à plancher fini.
  Rational get storeyHeight => ceiling + shell.floorAbove;

  static const schema = 'allure.plan';

  /// v2 : objets, finitions et modèles d'ouvertures. v3 : enveloppe du niveau
  /// et escaliers. Les versions précédentes restent lisibles.
  static const schemaVersion = 3;

  // ------------------------------------------------------------- Consultation

  Pt start(Wall w) => nodes[w.a]!;
  Pt end(Wall w) => nodes[w.b]!;
  Rational wallLength(Wall w) => (end(w) - start(w)).norm;
  List<Pt> axisPolygon(Room r) => [for (final n in r.nodeIds) nodes[n]!];

  Wall? wallBetween(String n, String m) {
    for (final w in walls.values) {
      if (w.joins(n, m)) return w;
    }
    return null;
  }

  List<Wall> wallsOf(Room r) => [
    for (var i = 0; i < r.nodeIds.length; i++)
      wallBetween(r.nodeIds[i], r.nodeIds[(i + 1) % r.nodeIds.length])!,
  ];

  List<Room> roomsOf(String wallId) => [
    for (final r in rooms.values)
      if (wallsOf(r).any((w) => w.id == wallId)) r,
  ];

  List<Opening> openingsOf(String wallId) => [
    for (final o in openings.values)
      if (o.wallId == wallId) o,
  ]..sort((x, y) => x.offset.compareTo(y.offset));

  /// Vrai si au moins deux murs non alignés se rencontrent à ce nœud.
  bool isJunction(String nodeId) {
    final around = [
      for (final w in walls.values)
        if (w.a == nodeId || w.b == nodeId) end(w) - start(w),
    ];
    return around.any((d) => d.cross(around.first) != Rational.zero);
  }

  /// Contour intérieur fini : chaque axe est décalé d'une demi-épaisseur.
  RoomInterior interior(Room r) {
    final n = r.nodeIds.length;
    final ws = wallsOf(r);
    final p = axisPolygon(r);
    final dir = [for (var i = 0; i < n; i++) p[(i + 1) % n] - p[i]];
    final off = [
      for (var i = 0; i < n; i++) dir[i].unit.left * (ws[i].thickness / rat(2)),
    ];
    // corner[i] : fin de l'arête i-1 et début de l'arête i.
    final corners = <(Pt, Pt)>[
      for (var i = 0; i < n; i++)
        () {
          final h = (i + n - 1) % n;
          if (dir[h].cross(dir[i]) == Rational.zero) {
            return (p[i] + off[h], p[i] + off[i]);
          }
          final c = lineIntersection(
            p[h] + off[h],
            dir[h],
            p[i] + off[i],
            dir[i],
          );
          return (c, c);
        }(),
    ];
    final points = <Pt>[];
    final faces = <RoomFace>[];
    for (var i = 0; i < n; i++) {
      final from = corners[i].$2, to = corners[(i + 1) % n].$1;
      if ((to - from).dot(dir[i]).signum <= 0) {
        throw planError(
          'room_too_small',
          'La pièce « ${r.name} » est trop petite pour l’épaisseur de ses murs.',
          'Room “${r.name}” is too small for its wall thickness.',
        );
      }
      points.add(from);
      if (to != corners[(i + 1) % n].$2) points.add(to);
      final w = ws[i], a = start(w), u = (end(w) - a).unit;
      final x = (from - a).dot(u), y = (to - a).dot(u);
      faces.add(RoomFace(w.id, from, to, minR(x, y), maxR(x, y)));
    }
    return RoomInterior(points, faces);
  }

  /// Longueur intérieure du côté rectiligne contenant [wallId].
  Quantity sideLength(String roomId, String wallId) {
    final r = _room(roomId);
    final faces = interior(r).faces;
    final run = _side(r, wallId);
    return Quantity(
      run.fold(Rational.zero, (s, i) => s + faces[i].length),
      Dimension.linear,
    );
  }

  /// Indices des arêtes alignées et consécutives autour de [wallId].
  List<int> _side(Room r, String wallId) {
    final n = r.nodeIds.length, p = axisPolygon(r);
    final at = wallsOf(r).indexWhere((w) => w.id == wallId);
    if (at < 0) throw _unknown('wall', wallId);
    Pt d(int i) => p[(i + 1) % n] - p[i % n];
    var lo = at, hi = at;
    while (d((lo + n - 1) % n).cross(d(at)) == Rational.zero) {
      lo = (lo + n - 1) % n;
    }
    while (d((hi + 1) % n).cross(d(at)) == Rational.zero) {
      hi = (hi + 1) % n;
    }
    final count = (hi - lo + n) % n + 1;
    return [for (var k = 0; k < count; k++) (lo + k) % n];
  }

  Room _room(String id) => rooms[id] ?? (throw _unknown('room', id));
  Wall _wall(String id) => walls[id] ?? (throw _unknown('wall', id));

  static EngineException _unknown(String what, String id) => planError(
    'unknown_$what',
    'Élément introuvable : $id.',
    'Not found: $id.',
  );

  /// Pièce contenant [p], bords exclus.
  Room? roomAt(Pt p) {
    for (final r in rooms.values) {
      if (locate(p, axisPolygon(r)) == Side.inside) return r;
    }
    return null;
  }

  List<Item> itemsIn(Room r) {
    final poly = axisPolygon(r);
    final x0 = poly.map((p) => p.x).reduce(minR);
    final x1 = poly.map((p) => p.x).reduce(maxR);
    final y0 = poly.map((p) => p.y).reduce(minR);
    final y1 = poly.map((p) => p.y).reduce(maxR);
    return [
      for (final i in items.values)
        if (i.at.x > x0 &&
            i.at.x < x1 &&
            i.at.y > y0 &&
            i.at.y < y1 &&
            locate(i.at, poly) == Side.inside)
          i,
    ];
  }

  /// Objets des pièces choisies; le plan entier compte aussi ceux posés dehors.
  List<Item> itemsOf(Iterable<Room> chosen) {
    final ids = {for (final r in chosen) r.id};
    final whole = ids.containsAll(rooms.keys);
    return [
      for (final i in items.values)
        if (ids.contains(roomAt(i.at)?.id) || whole) i,
    ];
  }

  // ------------------------------------------------------------- Modification

  Plan _edit(void Function(_Draft d) f) {
    final d = _Draft(this);
    f(d);
    var next = d.build();
    // Un escalier d'étage à étage suit la hauteur du niveau.
    if (next.storeyHeight != storeyHeight) {
      for (final i in d.items.values.toList()) {
        if (isStairs(i.type) && i.height == storeyHeight) {
          d.items[i.id] = i.copyWith(height: next.storeyHeight);
        }
      }
      next = d.build();
    }
    next._checkLocks(this);
    next.validate();
    return next;
  }

  /// Ajoute une pièce rectangulaire aux dimensions **intérieures** données.
  /// [origin] est le coin inférieur gauche, sur les axes.
  Plan addRectangle({
    required String name,
    required Quantity length,
    required Quantity width,
    required Quantity height,
    required Quantity thickness,
    Pt? origin,
    RoomStatus status = RoomStatus.confirmed,
    Provenance provenance = Provenance.manual,
  }) {
    final o = origin ?? Pt.of(0, 0);
    final l = (length + thickness).si, w = (width + thickness).si;
    return addPolygon(
      name: name,
      axis: [o, o + Pt(l, rat(0)), o + Pt(l, w), o + Pt(rat(0), w)],
      height: height,
      thickness: thickness,
      status: status,
      provenance: provenance,
    );
  }

  /// Ajoute une pièce par ses axes. Les murs superposés aux murs existants
  /// sont réutilisés, jamais dupliqués; un mur touché en son milieu est scindé.
  Plan addPolygon({
    required String name,
    required List<Pt> axis,
    required Quantity height,
    required Quantity thickness,
    RoomStatus status = RoomStatus.confirmed,
    Provenance provenance = Provenance.manual,
  }) {
    for (final q in [height, thickness]) {
      if (q.dimension != Dimension.linear || q.si.signum <= 0) {
        throw planError(
          'invalid_dimension',
          'Hauteur et épaisseur doivent être positives.',
          'Height and thickness must be positive.',
        );
      }
    }
    if (!isSimplePolygon(axis)) {
      throw planError(
        'invalid_polygon',
        'Le contour se croise ou est dégénéré.',
        'The outline crosses itself or is degenerate.',
      );
    }
    final ccw = signedArea(axis).signum > 0 ? axis : axis.reversed.toList();
    return _edit((d) {
      final ids = [for (final p in ccw) d.nodeAt(p)];
      final ring = <String>[];
      for (var i = 0; i < ids.length; i++) {
        ring.addAll(
          d.connect(ids[i], ids[(i + 1) % ids.length], thickness.si, height.si)
            ..removeLast(),
        );
      }
      final id = d.id('r');
      d.rooms[id] = Room(
        id: id,
        name: name,
        nodeIds: List.unmodifiable(ring),
        ceilingHeight: height.si,
        status: status,
        provenance: provenance,
      );
    });
  }

  /// Ajoute une pièce par son contour **intérieur** fini.
  Plan addInteriorPolygon({
    required String name,
    required List<Pt> interior,
    required Quantity height,
    required Quantity thickness,
    RoomStatus status = RoomStatus.confirmed,
    Provenance provenance = Provenance.manual,
  }) => addPolygon(
    name: name,
    axis: offsetOutward(interior, thickness.si / rat(2)),
    height: height,
    thickness: thickness,
    status: status,
    provenance: provenance,
  );

  /// Pièce contiguë, de l'autre côté de [wallId], de profondeur intérieure
  /// [depth]. Le mur reste unique et mitoyen.
  ///
  /// [length] : longueur intérieure le long du mur (mur entier par défaut),
  /// mesurée depuis son début, ou depuis sa fin si [fromEnd].
  Plan addAdjacent({
    required String wallId,
    required String name,
    required Quantity depth,
    required Quantity thickness,
    Quantity? length,
    bool fromEnd = false,
  }) {
    final w = _wall(wallId), owners = roomsOf(wallId);
    if (owners.length != 1) {
      throw planError(
        'wall_already_shared',
        'Ce mur sépare déjà deux pièces.',
        'This wall already separates two rooms.',
      );
    }
    final r = owners.single, ids = r.nodeIds;
    final i = wallsOf(r).indexWhere((x) => x.id == wallId);
    var p = nodes[ids[i]]!, q = nodes[ids[(i + 1) % ids.length]]!;
    final dir = (q - p).unit;
    if (length != null) {
      final run = dir * (length + thickness).si;
      if (fromEnd) {
        p = q - run;
      } else {
        q = p + run;
      }
    }
    final out = dir.left * -(depth.si + (w.thickness + thickness.si) / rat(2));
    return addPolygon(
      name: name,
      axis: [q, p, p + out, q + out],
      height: Quantity(r.ceilingHeight, Dimension.linear),
      thickness: thickness,
    );
  }

  /// Divise une pièce par une cloison entre deux points de son contour; [via] :
  /// coins de la cloison, à l'intérieur de la pièce.
  Plan splitRoom(
    String roomId,
    Pt from,
    Pt to, {
    List<Pt> via = const [],
    required String newName,
    required Quantity thickness,
  }) {
    final poly = axisPolygon(_room(roomId)), path = [from, ...via, to];
    if (path.toSet().length < path.length ||
        locate(from, poly) != Side.boundary ||
        locate(to, poly) != Side.boundary ||
        via.any((p) => locate(p, poly) != Side.inside) ||
        [
          for (var i = 0; i + 1 < path.length; i++)
            (path[i] + path[i + 1]) * rat('1/2'),
        ].any((m) => locate(m, poly) != Side.inside)) {
      throw planError(
        'invalid_partition',
        'La cloison doit relier deux murs à travers la pièce.',
        'The partition must join two walls across the room.',
      );
    }
    return _edit((d) {
      final at = [for (final p in path) d.nodeAt(p)];
      final r = d.rooms[roomId]!;
      for (var i = 0; i + 1 < at.length; i++) {
        if (d.connect(at[i], at[i + 1], thickness.si, r.ceilingHeight).length !=
            2) {
          throw planError(
            'invalid_partition',
            'La cloison touche un autre mur.',
            'The partition touches another wall.',
          );
        }
      }
      final ids = r.nodeIds, ia = ids.indexOf(at.first);
      final turned = [...ids.skip(ia), ...ids.take(ia)];
      final ib = turned.indexOf(at.last);
      final bends = at.sublist(1, at.length - 1);
      d.rooms[roomId] = r.copyWith(
        nodeIds: [...turned.sublist(0, ib + 1), ...bends.reversed],
      );
      final id = d.id('r');
      d.rooms[id] = Room(
        id: id,
        name: newName,
        nodeIds: List.unmodifiable([...turned.sublist(ib), at.first, ...bends]),
        ceilingHeight: r.ceilingHeight,
        status: r.status,
        provenance: r.provenance,
      );
    });
  }

  Plan removeRoom(String roomId) {
    _room(roomId);
    return _edit((d) {
      for (final i in itemsIn(rooms[roomId]!)) {
        d.items.remove(i.id);
      }
      d.rooms.remove(roomId);
      d.prune();
    });
  }

  /// Déplace un nœud (coin); les murs attachés suivent.
  Plan moveNode(String nodeId, Pt to) {
    if (!nodes.containsKey(nodeId)) throw _unknown('node', nodeId);
    return _edit((d) => d.moveNodes({nodeId: to}));
  }

  /// Déplace un mur et tous ceux qui le prolongent en ligne droite.
  Plan moveWall(String wallId, Pt delta) {
    final run = _collinearNodes(_wall(wallId));
    return _edit(
      (d) => d.moveNodes({for (final n in run) n: nodes[n]! + delta}),
    );
  }

  /// Déplace une pièce avec son contenu et les ouvertures de ses murs.
  ///
  /// Elle se détache de ses voisines, qui gardent le mur mitoyen et ses
  /// ouvertures, et partage tout mur sur lequel elle arrive.
  Plan moveRoom(String roomId, Pt delta) {
    final r = _room(roomId), old = wallsOf(r), content = itemsIn(r);
    final ring = [for (final n in r.nodeIds) nodes[n]! + delta];
    final own = {
      for (final w in old)
        if (roomsOf(w.id).length == 1) w.id,
    };
    if (delta == Pt.of(0, 0)) return this;
    return _edit((d) {
      for (final i in content) {
        d.items.remove(i.id);
      }
      d.rooms.remove(roomId);
      d.prune();

      final ids = [for (final p in ring) d.nodeAt(p)];
      // Tronçons nouveaux de chaque ancien mur, avec leur distance à son
      // premier coin dans le sens de la pièce.
      final parts = <String, List<(String wall, Rational s0, Rational s1)>>{};
      final loop = <String>[];
      for (var i = 0; i < ids.length; i++) {
        final w = old[i], before = d.walls.keys.toSet();
        final path = d.connect(
          ids[i],
          ids[(i + 1) % ids.length],
          w.thickness,
          w.height,
        );
        final from = d.nodes[path.first]!, list = parts[w.id] = [];
        for (var k = 0; k + 1 < path.length; k++) {
          var x = d.walls.values.firstWhere(
            (x) => x.joins(path[k], path[k + 1]),
          );
          if (!before.contains(x.id)) {
            d.walls.remove(x.id);
            x = Wall(
              // Un mur d'un seul tenant garde son identité et son verrou.
              id: own.contains(w.id) && k == 0 ? w.id : x.id,
              a: x.a,
              b: x.b,
              thickness: x.thickness,
              height: x.height,
              loadBearing: own.contains(w.id) && w.loadBearing,
              locked: own.contains(w.id) && w.locked && path.length == 2,
            );
            d.walls[x.id] = x;
          }
          list.add((
            x.id,
            (d.nodes[path[k]]! - from).norm,
            (d.nodes[path[k + 1]]! - from).norm,
          ));
        }
        loop.addAll(path..removeLast());
      }
      d.rooms[roomId] = r.copyWith(nodeIds: List.unmodifiable(loop));
      final sorted = {for (final k in rooms.keys) k: d.rooms[k]!};
      d.rooms
        ..clear()
        ..addAll(sorted);

      for (var i = 0; i < old.length; i++) {
        final w = old[i], length = wallLength(w), forward = w.a == r.nodeIds[i];
        // Position depuis le premier coin de l'ancien mur.
        if (own.contains(w.id)) {
          for (final o in openingsOf(w.id)) {
            final s = forward ? o.offset : length - o.end;
            final part = parts[w.id]!
                .where((p) => p.$2 <= s && p.$3 >= s + o.width)
                .firstOrNull;
            if (part == null) {
              throw planError(
                'opening_split',
                'Un mur rejoindrait une ouverture existante.',
                'A wall would run into an existing opening.',
              );
            }
            final x = d.walls[part.$1]!;
            final same =
                (d.nodes[x.b]! - d.nodes[x.a]!).dot(end(w) - start(w)).signum >
                0;
            final along =
                d.nodes[x.a] ==
                d.nodeOf(x, ring[i], ring[(i + 1) % ring.length]);
            d.openings[o.id] = o.copyWith(
              wallId: x.id,
              offset: along ? s - part.$2 : part.$3 - s - o.width,
              hingeAtEnd: same ? null : !o.hingeAtEnd,
              swingLeft: same ? null : !o.swingLeft,
            );
          }
        }
      }
      for (final i in content) {
        final k = old.indexWhere((w) => w.id == i.wallId);
        String? wall;
        if (k >= 0) {
          final u = (ring[(k + 1) % ring.length] - ring[k]).unit;
          final s = (i.at + delta - ring[k]).dot(u);
          final list = parts[i.wallId]!;
          wall = (list.where((p) => p.$3 >= s).firstOrNull ?? list.last).$1;
        }
        d.items[i.id] = i.copyWith(at: i.at + delta, wallId: () => wall);
      }
      d.prune();
    });
  }

  Set<String> _collinearNodes(Wall w) {
    final dir = end(w) - start(w);
    final found = {w.a, w.b};
    final queue = [w.a, w.b];
    while (queue.isNotEmpty) {
      final n = queue.removeLast();
      for (final x in walls.values) {
        if (x.a != n && x.b != n) continue;
        if ((end(x) - start(x)).cross(dir) != Rational.zero) continue;
        final m = x.a == n ? x.b : x.a;
        if (found.add(m)) queue.add(m);
      }
    }
    return found;
  }

  /// Fixe la longueur intérieure d'un côté en déplaçant le côté suivant.
  Plan setSideLength(String roomId, String wallId, Quantity length) {
    if (length.dimension != Dimension.linear || length.si.signum <= 0) {
      throw planError(
        'invalid_dimension',
        'La longueur doit être positive.',
        'Length must be positive.',
      );
    }
    final r = _room(roomId), side = _side(r, wallId);
    final p = axisPolygon(r), n = p.length;
    final dir = (p[(side.first + 1) % n] - p[side.first]).unit;
    final delta = length.si - sideLength(roomId, wallId).si;
    final next = wallsOf(r)[(side.last + 1) % n];
    return moveWall(next.id, dir * delta);
  }

  Plan updateWall(
    String wallId, {
    Quantity? thickness,
    bool? loadBearing,
    bool? locked,
  }) {
    final w = _wall(wallId);
    if (thickness != null && thickness.si.signum <= 0) {
      throw planError(
        'invalid_dimension',
        'L’épaisseur doit être positive.',
        'Thickness must be positive.',
      );
    }
    return _edit((d) {
      d.walls[wallId] = w.copyWith(
        thickness: thickness?.si,
        loadBearing: loadBearing,
        locked: locked,
      );
      if (thickness == null) return;
      // Les objets adossés restent contre la nouvelle face.
      final n = (end(w) - start(w)).unit.left;
      final shift = (thickness.si - w.thickness) / rat(2);
      for (final i in items.values) {
        if (i.wallId != wallId) continue;
        final side = (i.at - start(w)).dot(n).signum;
        d.items[i.id] = i.copyWith(at: i.at + n * (shift * rat(side)));
      }
    });
  }

  Plan updateRoom(
    String roomId, {
    String? name,
    Quantity? ceilingHeight,
    RoomStatus? status,
    String? floor,
    String? paint,
  }) {
    final r = _room(roomId);
    return _edit((d) {
      d.rooms[roomId] = r.copyWith(
        name: name,
        ceilingHeight: ceilingHeight?.si,
        status: status,
        floor: floor,
        paint: paint,
      );
      if (ceilingHeight != null) d.fitWallHeights();
    });
  }

  /// Change d'un coup les apparences : [rooms] donne peinture et plancher,
  /// [colors] la couleur de chaque objet.
  Plan restyle(
    Map<String, ({String? paint, String? floor})> rooms,
    Map<String, String> colors,
  ) => _edit((d) {
    for (final MapEntry(:key, :value) in rooms.entries) {
      d.rooms[key] = _room(key)
          .copyWith(paint: value.paint, floor: value.floor);
    }
    for (final MapEntry(:key, :value) in colors.entries) {
      d.items[key] = items[key]!.copyWith(color: () => value);
    }
  });

  Plan updateShell(Shell shell) {
    final roof = shell.roof;
    if (shell.floorAbove.signum < 0 ||
        (roof != null && (roof.rise.signum < 0 || roof.overhang.signum < 0))) {
      throw planError(
        'invalid_dimension',
        'La dimension ne peut pas être négative.',
        'The dimension cannot be negative.',
      );
    }
    if (shell.foundation?.fault case final f?) {
      throw EngineException(
        'invalid_dimension',
        const Bi(
          'Cette dimension de fondation est impossible.',
          'This foundation dimension is not possible.',
        ),
        field: f,
      );
    }
    return _edit((d) => d.shell = shell);
  }

  Plan addOpening({
    required String wallId,
    required OpeningKind kind,
    required Quantity offset,
    required Quantity width,
    required Quantity height,
    required Quantity sill,
    String? style,
  }) {
    _wall(wallId);
    return _edit((d) {
      final id = d.id('o');
      d.openings[id] = Opening(
        id: id,
        wallId: wallId,
        kind: kind,
        offset: offset.si,
        width: width.si,
        height: height.si,
        sill: sill.si,
        style: style,
      );
    });
  }

  Plan updateOpening(Opening o) {
    if (!openings.containsKey(o.id)) throw _unknown('opening', o.id);
    _wall(o.wallId);
    return _edit((d) => d.openings[o.id] = o);
  }

  Plan removeOpening(String id) {
    if (!openings.containsKey(id)) throw _unknown('opening', id);
    return _edit((d) => d.openings.remove(id));
  }

  /// Reprend les pièces, ouvertures et objets d'un autre plan, décalés de
  /// [shift]. Les identifiants de ce plan-ci ne changent pas.
  Plan absorb(Plan other, Pt shift) => _edit((d) {
    final ids = <String, String>{};
    String own(String kind, String id) => ids['$kind:$id'] ??= d.id(kind);
    for (final e in other.nodes.entries) {
      d.nodes[own('n', e.key)] = e.value + shift;
    }
    for (final w in other.walls.values) {
      final id = own('w', w.id);
      d.walls[id] = Wall(
        id: id,
        a: own('n', w.a),
        b: own('n', w.b),
        thickness: w.thickness,
        height: w.height,
        loadBearing: w.loadBearing,
        locked: w.locked,
      );
    }
    for (final o in other.openings.values) {
      final id = own('o', o.id);
      d.openings[id] = Opening(
        id: id,
        wallId: own('w', o.wallId),
        kind: o.kind,
        offset: o.offset,
        width: o.width,
        height: o.height,
        sill: o.sill,
        style: o.style,
        hingeAtEnd: o.hingeAtEnd,
        swingLeft: o.swingLeft,
      );
    }
    for (final r in other.rooms.values) {
      final id = own('r', r.id);
      d.rooms[id] = Room(
        id: id,
        name: r.name,
        nodeIds: [for (final n in r.nodeIds) own('n', n)],
        ceilingHeight: r.ceilingHeight,
        status: r.status,
        provenance: r.provenance,
        floor: r.floor,
        paint: r.paint,
      );
    }
    for (final x in other.items.values) {
      final id = own('i', x.id);
      d.items[id] = x.copyWith(
        id: id,
        at: x.at + shift,
        wallId: () => x.wallId == null ? null : own('w', x.wallId!),
      );
    }
  });

  /// Ajoute un objet; son identifiant est attribué par le plan.
  Plan addItem(Item i) => _edit((d) {
    final id = d.id('i');
    d.items[id] = i.copyWith(id: id);
  });

  Plan updateItem(Item i) {
    if (!items.containsKey(i.id)) throw _unknown('item', i.id);
    return _edit((d) => d.items[i.id] = i);
  }

  Plan removeItem(String id) {
    if (!items.containsKey(id)) throw _unknown('item', id);
    return _edit((d) => d.items.remove(id));
  }

  // --------------------------------------------------------------- Validation

  void _checkLocks(Plan before) {
    for (final w in before.walls.values) {
      if (!w.locked) continue;
      final now = walls[w.id];
      if (now == null || !now.locked) continue;
      if ((end(now) - start(now)).norm2 !=
          (before.end(w) - before.start(w)).norm2) {
        throw planError(
          'locked_dimension',
          'Une cote confirmée et verrouillée serait modifiée. Déverrouillez-la d’abord.',
          'A confirmed, locked dimension would change. Unlock it first.',
        );
      }
    }
  }

  /// Contrôle l'intégrité complète du plan.
  void validate() {
    final list = walls.values.toList();
    final boxes = [
      for (final w in list)
        () {
          final a = start(w), b = end(w);
          return (
            minR(a.x, b.x),
            maxR(a.x, b.x),
            minR(a.y, b.y),
            maxR(a.y, b.y),
          );
        }(),
    ];
    for (var i = 0; i < list.length; i++) {
      final w = list[i], a = start(w), b = end(w);
      if (a == b) {
        throw planError(
          'zero_wall',
          'Mur de longueur nulle.',
          'Zero-length wall.',
        );
      }
      for (var j = i + 1; j < list.length; j++) {
        final (p, q) = (boxes[i], boxes[j]);
        if (p.$1 > q.$2 || q.$1 > p.$2 || p.$3 > q.$4 || q.$3 > p.$4) continue;
        final v = list[j], c = start(v), d = end(v);
        final shared = {w.a, w.b}.intersection({v.a, v.b});
        final bool conflict;
        if (shared.isEmpty) {
          conflict = segmentsTouch(a, b, c, d);
        } else if (shared.length == 2) {
          conflict = true;
        } else {
          final s = nodes[shared.single]!;
          final e = (w.a == shared.single ? b : a) - s;
          final f = (v.a == shared.single ? d : c) - s;
          conflict = e.cross(f) == Rational.zero && e.dot(f).signum > 0;
        }
        if (conflict) {
          throw planError(
            'walls_cross',
            'Des murs se croisent ou se superposent.',
            'Walls cross or overlap.',
          );
        }
      }
    }
    final all = rooms.values.toList();
    final polys = [for (final r in all) axisPolygon(r)];
    for (var i = 0; i < all.length; i++) {
      if (!isSimplePolygon(polys[i]) || signedArea(polys[i]).signum <= 0) {
        throw planError(
          'invalid_polygon',
          'Le contour de « ${all[i].name} » est invalide.',
          'The outline of “${all[i].name}” is invalid.',
        );
      }
      final q = interiorPoint(polys[i]);
      for (var j = 0; j < all.length; j++) {
        if (j != i && locate(q, polys[j]) == Side.inside) {
          throw planError(
            'rooms_overlap',
            'Les pièces « ${all[i].name} » et « ${all[j].name} » se chevauchent.',
            'Rooms “${all[i].name}” and “${all[j].name}” overlap.',
          );
        }
      }
      if (all[i].ceilingHeight.signum <= 0) {
        throw planError(
          'invalid_dimension',
          'La hauteur doit être positive.',
          'Height must be positive.',
        );
      }
    }
    for (final i in items.values) {
      if (i.width.signum <= 0 ||
          i.depth.signum <= 0 ||
          i.height.signum <= 0 ||
          i.elevation.signum < 0) {
        throw planError(
          'invalid_item',
          'Dimensions d’objet invalides.',
          'Invalid object dimensions.',
        );
      }
      if (i.steps != null && (i.steps! < 2 || i.steps! > 40)) {
        throw planError(
          'invalid_item',
          'Un escalier compte de 2 à 40 contremarches.',
          'Stairs have 2 to 40 risers.',
        );
      }
      if (i.wallId != null && !walls.containsKey(i.wallId)) {
        throw _unknown('wall', i.wallId!);
      }
    }
    final byWall = <String, List<Opening>>{};
    for (final o in openings.values) {
      (byWall[o.wallId] ??= []).add(o);
      final w = walls[o.wallId];
      if (w == null) throw _unknown('wall', o.wallId);
      if (o.width.signum <= 0 || o.height.signum <= 0 || o.sill.signum < 0) {
        throw planError(
          'invalid_opening',
          'Dimensions d’ouverture invalides.',
          'Invalid opening dimensions.',
        );
      }
      if (o.offset.signum < 0 || o.end > wallLength(w)) throw _openingOutside;
    }
    for (final list in byWall.values) {
      list.sort((x, y) => x.offset.compareTo(y.offset));
      for (var i = 1; i < list.length; i++) {
        if (list[i].offset < list[i - 1].end) {
          throw planError(
            'openings_overlap',
            'Des ouvertures se chevauchent.',
            'Openings overlap.',
          );
        }
      }
    }
    for (final r in all) {
      for (final f in interior(r).faces) {
        for (final o in byWall[f.wallId] ?? const <Opening>[]) {
          if (o.offset < f.s0 || o.end > f.s1) throw _openingOutside;
          if (o.top > r.ceilingHeight) {
            throw planError(
              'opening_too_high',
              'Une ouverture dépasse le plafond de « ${r.name} ».',
              'An opening exceeds the ceiling of “${r.name}”.',
            );
          }
        }
      }
    }
  }

  static EngineException get _openingOutside => planError(
    'opening_outside_wall',
    'Une ouverture sort de la face du mur.',
    'An opening extends beyond the wall face.',
  );

  // --------------------------------------------------------------------- JSON

  Map<String, Object?> toJson() => {
    'schema': schema,
    'version': schemaVersion,
    'next': _next,
    'nodes': {for (final e in nodes.entries) e.key: e.value.toJson()},
    'walls': [
      for (final w in walls.values)
        {
          'id': w.id,
          'a': w.a,
          'b': w.b,
          'thickness': encodeRational(w.thickness),
          'height': encodeRational(w.height),
          'loadBearing': w.loadBearing,
          'locked': w.locked,
        },
    ],
    'openings': [
      for (final o in openings.values)
        {
          'id': o.id,
          'wallId': o.wallId,
          'kind': o.kind.name,
          'offset': encodeRational(o.offset),
          'width': encodeRational(o.width),
          'height': encodeRational(o.height),
          'sill': encodeRational(o.sill),
          if (o.style != null) 'style': o.style,
          if (o.hingeAtEnd) 'hingeAtEnd': true,
          if (!o.swingLeft) 'swingLeft': false,
        },
    ],
    'rooms': [
      for (final r in rooms.values)
        {
          'id': r.id,
          'name': r.name,
          'nodeIds': r.nodeIds,
          'ceilingHeight': encodeRational(r.ceilingHeight),
          'status': r.status.name,
          'provenance': r.provenance.name,
          if (r.floor != null) 'floor': r.floor,
          if (r.paint != null) 'paint': r.paint,
        },
    ],
    'items': [
      for (final i in items.values)
        {
          'id': i.id,
          'type': i.type,
          'at': i.at.toJson(),
          'angle': encodeRational(i.angle),
          'width': encodeRational(i.width),
          'depth': encodeRational(i.depth),
          'height': encodeRational(i.height),
          'elevation': encodeRational(i.elevation),
          if (i.wallId != null) 'wallId': i.wallId,
          if (i.color != null) 'color': i.color,
          if (i.steps != null) 'steps': i.steps,
          if (i.stringers != null) 'stringers': i.stringers,
        },
    ],
    if (_shell != null) 'shell': _shell.toJson(),
  };

  static int? _stringers(Object? v) {
    if (v == null) return null;
    if (v is int && v >= 2 && v <= 6) return v;
    throw const FormatException('Nombre de limons invalide');
  }

  static String? _color(Object? v) {
    if (v == null) return null;
    if (v is String && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(v)) return v;
    throw const FormatException('Couleur invalide');
  }

  /// Lit et revalide un plan. Lève [FormatException] si le document n'est pas
  /// un plan lisible par cette version.
  static Plan fromJson(Map<String, Object?> j) {
    if (j['schema'] != schema) {
      throw const FormatException('Pas un plan Allure');
    }
    final v = j['version'];
    if (v is! int || v < 1 || v > schemaVersion) {
      throw FormatException('Version de plan non prise en charge : $v');
    }
    final Plan p;
    try {
      Rational n(Map<String, Object?> m, String k) =>
          decodeRational(m[k]! as String);
      Iterable<Map<String, Object?>> items(String k) =>
          (j[k]! as List).map((e) => (e as Map).cast<String, Object?>());
      p = Plan._(
        {
          for (final e in (j['nodes']! as Map).entries)
            e.key as String: Pt.fromJson((e.value as Map).cast()),
        },
        {
          for (final m in items('walls'))
            m['id']! as String: Wall(
              id: m['id']! as String,
              a: m['a']! as String,
              b: m['b']! as String,
              thickness: n(m, 'thickness'),
              height: n(m, 'height'),
              loadBearing: m['loadBearing']! as bool,
              locked: m['locked']! as bool,
            ),
        },
        {
          for (final m in items('openings'))
            m['id']! as String: Opening(
              id: m['id']! as String,
              wallId: m['wallId']! as String,
              kind: OpeningKind.values.byName(m['kind']! as String),
              offset: n(m, 'offset'),
              width: n(m, 'width'),
              height: n(m, 'height'),
              sill: n(m, 'sill'),
              style: m['style'] as String?,
              hingeAtEnd: m['hingeAtEnd'] as bool? ?? false,
              swingLeft: m['swingLeft'] as bool? ?? true,
            ),
        },
        {
          for (final m in items('rooms'))
            m['id']! as String: Room(
              id: m['id']! as String,
              name: m['name']! as String,
              nodeIds: List.unmodifiable(
                (m['nodeIds']! as List).cast<String>(),
              ),
              ceilingHeight: n(m, 'ceilingHeight'),
              status: RoomStatus.values.byName(m['status']! as String),
              provenance: Provenance.values.byName(m['provenance']! as String),
              floor: m['floor'] as String?,
              paint: _color(m['paint']),
            ),
        },
        {
          if (j['items'] != null)
            for (final m in items('items'))
              m['id']! as String: Item(
                id: m['id']! as String,
                type: m['type']! as String,
                at: Pt.fromJson((m['at']! as Map).cast()),
                angle: n(m, 'angle'),
                width: n(m, 'width'),
                depth: n(m, 'depth'),
                height: n(m, 'height'),
                elevation: n(m, 'elevation'),
                wallId: m['wallId'] as String?,
                color: _color(m['color']),
                steps: m['steps'] as int?,
                stringers: _stringers(m['stringers']),
              ),
        },
        j['next']! as int,
        j['shell'] == null
            ? null
            : Shell.fromJson((j['shell']! as Map).cast(), _color),
      );
      for (final w in p.walls.values) {
        if (!p.nodes.containsKey(w.a) || !p.nodes.containsKey(w.b)) {
          throw const FormatException('Mur sans nœud');
        }
        if (w.thickness.signum <= 0 || w.height.signum <= 0) {
          throw const FormatException('Mur invalide');
        }
      }
      for (final r in p.rooms.values) {
        for (var i = 0; i < r.nodeIds.length; i++) {
          if (p.wallBetween(
                r.nodeIds[i],
                r.nodeIds[(i + 1) % r.nodeIds.length],
              ) ==
              null) {
            throw const FormatException('Pièce non fermée');
          }
        }
      }
    } on FormatException {
      rethrow;
    } on Error catch (e) {
      throw FormatException('Plan illisible : $e');
    }
    p.validate();
    return p;
  }
}

/// Décale un contour antihoraire (ou horaire) vers l'extérieur de [d].
List<Pt> offsetOutward(List<Pt> poly, Rational d) {
  if (!isSimplePolygon(poly)) {
    throw planError(
      'invalid_polygon',
      'Le contour se croise ou est dégénéré.',
      'The outline crosses itself or is degenerate.',
    );
  }
  final p = signedArea(poly).signum > 0 ? poly : poly.reversed.toList();
  final n = p.length;
  Pt dir(int i) => p[(i + 1) % n] - p[i % n];
  return [
    for (var i = 0; i < n; i++)
      () {
        final h = (i + n - 1) % n;
        final e = dir(h), f = dir(i);
        final oh = e.unit.left * -d, oi = f.unit.left * -d;
        return e.cross(f) == Rational.zero
            ? p[i] + oi
            : lineIntersection(p[h] + oh, e, p[i] + oi, f);
      }(),
  ];
}

/// Copie modifiable utilisée pendant une opération.
class _Draft {
  _Draft(Plan p)
    : nodes = {...p.nodes},
      walls = {...p.walls},
      openings = {...p.openings},
      rooms = {...p.rooms},
      items = {...p.items},
      shell = p._shell,
      _next = p._next;

  final Map<String, Pt> nodes;
  final Map<String, Wall> walls;
  final Map<String, Opening> openings;
  final Map<String, Room> rooms;
  final Map<String, Item> items;
  Shell? shell;
  int _next;

  String id(String prefix) => '$prefix${_next++}';

  Plan build() {
    fitWallHeights();
    return Plan._(
      Map.unmodifiable(nodes),
      Map.unmodifiable(walls),
      Map.unmodifiable(openings),
      Map.unmodifiable(rooms),
      Map.unmodifiable(items),
      _next,
      shell,
    );
  }

  /// Extrémité de [w] la plus proche de [from] sur le segment [from]–[to].
  Pt nodeOf(Wall w, Pt from, Pt to) =>
      (nodes[w.b]! - nodes[w.a]!).dot(to - from).signum > 0
      ? nodes[w.a]!
      : nodes[w.b]!;

  String nodeAt(Pt p) {
    for (final e in nodes.entries) {
      if (e.value == p) return e.key;
    }
    final n = id('n');
    nodes[n] = p;
    for (final w in walls.values.toList()) {
      if (onSegment(p, nodes[w.a]!, nodes[w.b]!)) _split(w, n);
    }
    return n;
  }

  void _split(Wall w, String n) {
    final cut = (nodes[n]! - nodes[w.a]!).norm;
    final other = Wall(
      id: id('w'),
      a: n,
      b: w.b,
      thickness: w.thickness,
      height: w.height,
      loadBearing: w.loadBearing,
    );
    // Les deux moitiés ont une nouvelle longueur : le verrou est levé.
    walls[w.id] = w.copyWith(b: n, locked: false);
    walls[other.id] = other;
    for (final o in openings.values.toList()) {
      if (o.wallId != w.id || o.end <= cut) continue;
      if (o.offset < cut) {
        throw planError(
          'opening_split',
          'Un mur rejoindrait une ouverture existante.',
          'A wall would run into an existing opening.',
        );
      }
      openings[o.id] = o.copyWith(wallId: other.id, offset: o.offset - cut);
    }
    final u = (nodes[w.b]! - nodes[w.a]!).unit;
    for (final i in items.values.toList()) {
      if (i.wallId == w.id && (i.at - nodes[w.a]!).dot(u) > cut) {
        items[i.id] = i.copyWith(wallId: () => other.id);
      }
    }
    for (final r in rooms.values.toList()) {
      final ids = r.nodeIds;
      for (var i = 0; i < ids.length; i++) {
        final j = (i + 1) % ids.length;
        if (w.joins(ids[i], ids[j])) {
          rooms[r.id] = r.copyWith(
            nodeIds: List.unmodifiable([
              ...ids.take(i + 1),
              n,
              ...ids.skip(i + 1),
            ]),
          );
          break;
        }
      }
    }
  }

  /// Relie deux nœuds en réutilisant murs et nœuds déjà sur le segment.
  List<String> connect(
    String from,
    String to,
    Rational thickness,
    Rational height,
  ) {
    final a = nodes[from]!, b = nodes[to]!;
    final path = [
      for (final e in nodes.entries)
        if (onSegment(e.value, a, b)) e.key,
    ]..sort((m, n) => (nodes[m]! - a).norm2.compareTo((nodes[n]! - a).norm2));
    for (var i = 0; i + 1 < path.length; i++) {
      if (walls.values.any((w) => w.joins(path[i], path[i + 1]))) continue;
      final w = Wall(
        id: id('w'),
        a: path[i],
        b: path[i + 1],
        thickness: thickness,
        height: height,
      );
      walls[w.id] = w;
    }
    return path;
  }

  void moveNodes(Map<String, Pt> to) {
    final before = {...nodes};
    nodes.addAll(to);
    // Une ouverture garde sa position réelle quand le mur s'allonge du côté a.
    for (final o in openings.values.toList()) {
      final w = walls[o.wallId]!;
      final a0 = before[w.a]!, a1 = nodes[w.a]!;
      if (a0 == a1) continue;
      final d0 = before[w.b]! - a0, d1 = nodes[w.b]! - a1;
      if (d0 == d1 || d0.cross(d1) != Rational.zero || d0.dot(d1).signum <= 0) {
        continue;
      }
      openings[o.id] = o.copyWith(offset: o.offset + (a0 - a1).dot(d0.unit));
    }
    for (final i in items.values.toList()) {
      final w = walls[i.wallId];
      if (w == null) continue;
      final a0 = before[w.a]!, a1 = nodes[w.a]!;
      final d0 = before[w.b]! - a0, d1 = nodes[w.b]! - a1;
      if ((a0 == a1 && d0 == d1) || d1 == Pt.of(0, 0)) continue;
      final u0 = d0.unit, u1 = d1.unit, rel = i.at - a0;
      if (d0.cross(d1) == Rational.zero && d0.dot(d1).signum > 0) {
        // Mur parallèle : l'objet garde sa place le long du mur.
        items[i.id] = i.copyWith(at: i.at + u0.left * (a1 - a0).dot(u0.left));
      } else {
        final turn =
            math.atan2(u0.cross(u1).toDouble(), u0.dot(u1).toDouble()) *
            180 /
            math.pi;
        final p = a1 + u1 * rel.dot(u0) + u1.left * rel.dot(u0.left);
        items[i.id] = i.copyWith(
          at: Pt(roundTo(p.x, 5), roundTo(p.y, 5)),
          angle: i.angle + fromDouble(turn, decimals: 3),
        );
      }
    }
  }

  /// La hauteur d'un mur suit le plus haut plafond adjacent.
  void fitWallHeights() {
    final heights = <String, Rational>{};
    for (final r in rooms.values) {
      final ids = r.nodeIds;
      for (final w in walls.values) {
        for (var i = 0; i < ids.length; i++) {
          if (w.joins(ids[i], ids[(i + 1) % ids.length])) {
            final h = heights[w.id];
            heights[w.id] = h == null
                ? r.ceilingHeight
                : maxR(h, r.ceilingHeight);
          }
        }
      }
    }
    for (final e in heights.entries) {
      final w = walls[e.key]!;
      if (w.height != e.value) walls[e.key] = w.copyWith(height: e.value);
    }
  }

  /// Retire murs et nœuds orphelins, puis fusionne les murs alignés
  /// redevenus continus.
  void prune() {
    final used = <String>{};
    for (final r in rooms.values) {
      final ids = r.nodeIds;
      for (final w in walls.values) {
        for (var i = 0; i < ids.length; i++) {
          if (w.joins(ids[i], ids[(i + 1) % ids.length])) used.add(w.id);
        }
      }
    }
    walls.removeWhere((k, _) => !used.contains(k));
    openings.removeWhere((_, o) => !used.contains(o.wallId));
    for (final i in items.values.toList()) {
      if (i.wallId != null && !used.contains(i.wallId)) {
        items[i.id] = i.copyWith(wallId: () => null);
      }
    }
    nodes.removeWhere((n, _) => !walls.values.any((w) => w.a == n || w.b == n));
    for (final n in nodes.keys.toList()) {
      final around = [
        for (final w in walls.values)
          if (w.a == n || w.b == n) w,
      ];
      if (around.length != 2) continue;
      var [u, v] = around;
      if (v.b == n || u.a == n) (u, v) = (v, u);
      if (u.b != n || v.a != n) continue;
      if (u.thickness != v.thickness ||
          u.height != v.height ||
          u.loadBearing != v.loadBearing ||
          u.locked ||
          v.locked ||
          orient(nodes[u.a]!, nodes[n]!, nodes[v.b]!) != Rational.zero) {
        continue;
      }
      final shift = (nodes[n]! - nodes[u.a]!).norm;
      walls[u.id] = u.copyWith(b: v.b);
      walls.remove(v.id);
      nodes.remove(n);
      for (final o in openings.values.toList()) {
        if (o.wallId == v.id) {
          openings[o.id] = o.copyWith(wallId: u.id, offset: o.offset + shift);
        }
      }
      for (final i in items.values.toList()) {
        if (i.wallId == v.id) items[i.id] = i.copyWith(wallId: () => u.id);
      }
      for (final r in rooms.values.toList()) {
        if (r.nodeIds.contains(n)) {
          rooms[r.id] = r.copyWith(
            nodeIds: List.unmodifiable(r.nodeIds.where((x) => x != n)),
          );
        }
      }
    }
  }
}
