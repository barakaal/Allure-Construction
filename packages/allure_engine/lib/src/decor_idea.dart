import 'dart:convert';

import 'package:meta/meta.dart';

import 'items.dart';
import 'placement.dart' show itemsCollide;
import 'plan.dart';
import 'quantity.dart';
import 'takeoff.dart';
import 'text.dart';

/// Idées de décoration : un visuel indicatif, jamais une mesure.
///
/// Le type [RoomLook] ne sait décrire que des apparences : aucune idée, d'où
/// qu'elle vienne, ne peut déplacer un mur, une ouverture ou un objet.

/// Rôle d'un objet dans une palette.
enum DecorRole { fabric, rug, curtain, wood, cabinet, accent }

const Map<String, DecorRole> _roles = {
  'sofa': DecorRole.fabric,
  'loveseat': DecorRole.fabric,
  'sectional': DecorRole.fabric,
  'armchair': DecorRole.accent,
  'bed_queen': DecorRole.fabric,
  'bed_king': DecorRole.fabric,
  'bed_double': DecorRole.fabric,
  'bed_single': DecorRole.fabric,
  'rug': DecorRole.rug,
  'rug_round': DecorRole.rug,
  'curtains': DecorRole.curtain,
  'coffee_table': DecorRole.wood,
  'side_table': DecorRole.wood,
  'tv_stand': DecorRole.wood,
  'dining_table': DecorRole.wood,
  'round_table': DecorRole.wood,
  'buffet': DecorRole.wood,
  'nightstand': DecorRole.wood,
  'dresser': DecorRole.wood,
  'desk': DecorRole.wood,
  'bookcase': DecorRole.wood,
  'base_cabinet': DecorRole.cabinet,
  'drawer_cabinet': DecorRole.cabinet,
  'sink_cabinet': DecorRole.cabinet,
  'upper_cabinet': DecorRole.cabinet,
  'pantry': DecorRole.cabinet,
  'island': DecorRole.cabinet,
  'vanity': DecorRole.cabinet,
  'vanity_double': DecorRole.cabinet,
  'vase': DecorRole.accent,
};

DecorRole? decorRole(String itemType) => _roles[itemType];

/// Apparence d'une pièce; `null` : ne rien changer.
@immutable
class RoomLook {
  const RoomLook({
    this.paint,
    this.floor,
    this.colors = const {},
    this.why = const [],
  });
  final String? paint, floor;

  /// Couleurs RRGGBB par rôle.
  final Map<DecorRole, String> colors;

  /// Raisons, montrées telles quelles.
  final List<Bi> why;
}

@immutable
class DecorIdea {
  const DecorIdea(this.name, this.rooms);
  final Bi name;
  final Map<String, RoomLook> rooms;

  /// Plan habillé. Seules les apparences changent; le contraire serait une
  /// erreur de programmation, arrêtée ici.
  Plan applyTo(Plan plan) {
    var p = plan;
    for (final MapEntry(key: id, value: look) in rooms.entries) {
      if (plan.rooms[id] == null) continue;
      p = p.updateRoom(id, floor: look.floor, paint: look.paint);
      for (final i in itemsIn(plan, id)) {
        final c = look.colors[decorRole(i.type)];
        if (c != null) p = p.updateItem(i.copyWith(color: () => c));
      }
    }
    if (measuredPart(p) != measuredPart(plan)) {
      throw StateError('Une idée de décoration a touché aux mesures');
    }
    return p;
  }

  /// Pièces où le plancher change de famille : leurs matériaux changeront
  /// si l'idée est appliquée au plan.
  List<String> newFloors(Plan plan) => [
    for (final e in rooms.entries)
      if (plan.rooms[e.key] case final r?)
        if (e.value.floor != null && _family(e.value.floor) != _family(r.floor))
          r.name,
  ];

  static Object _family(String? floor) {
    final id = floor ?? defaultFloor;
    return id == 'carpet' || id == 'concrete'
        ? id
        : floorFinishes[id]?.pattern == FloorPattern.tiles;
  }
}

/// Objets dont le centre est dans la pièce.
List<Item> itemsIn(Plan plan, String roomId) {
  final poly = [
    for (final p in plan.interior(plan.rooms[roomId]!).points)
      (p.x.toDouble(), p.y.toDouble()),
  ];
  bool inside(double x, double y) {
    var hit = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final (ax, ay) = poly[i];
      final (bx, by) = poly[j];
      if ((ay > y) != (by > y) && x < (bx - ax) * (y - ay) / (by - ay) + ax) {
        hit = !hit;
      }
    }
    return hit;
  }

  return [
    for (final i in plan.items.values)
      if (inside(i.at.x.toDouble(), i.at.y.toDouble())) i,
  ];
}

/// Tout ce qui sert au métré, sans les apparences. Deux plans de même partie
/// mesurée ont les mêmes murs, ouvertures, pièces et objets.
String measuredPart(Plan plan) {
  Object? strip(Object? v) => switch (v) {
    final Map<Object?, Object?> m => {
      for (final e in m.entries)
        if (!const {'floor', 'paint', 'color'}.contains(e.key))
          e.key: strip(e.value),
    },
    final List<Object?> l => [for (final x in l) strip(x)],
    _ => v,
  };
  return jsonEncode(strip(plan.toJson()));
}

/// Ce qu'une idée peut prendre en compte, tiré des mesures du plan.
@immutable
class RoomFacts {
  const RoomFacts._(this.area, this.windows, this.wet, this.items);

  factory RoomFacts.of(Plan plan, String roomId) {
    final room = plan.rooms[roomId]!;
    final walls = {for (final f in plan.interior(room).faces) f.wallId};
    var glass = Quantity.zero(Dimension.area);
    for (final o in plan.openings.values) {
      if (o.kind == OpeningKind.window && walls.contains(o.wallId)) {
        glass += Quantity(o.width * o.height, Dimension.area);
      }
    }
    final items = itemsIn(plan, roomId);
    return RoomFacts._(
      RoomTakeoff.of(plan, room).floorArea,
      glass,
      items.any((i) => _wet.contains(i.type)),
      items,
    );
  }

  static const _wet = {
    'toilet',
    'vanity',
    'vanity_double',
    'pedestal_sink',
    'bathtub',
    'freestanding_tub',
    'shower',
    'washer',
    'laundry_sink',
  };

  final Quantity area, windows;

  /// Contient des appareils de salle d'eau.
  final bool wet;
  final List<Item> items;

  /// Surface vitrée pour cent de plancher, arrondie.
  int get glazing => area.si.signum == 0
      ? 0
      : (windows.si.toDouble() / area.si.toDouble() * 100).round();

  /// Seuils d'usage en décoration, pas des exigences : ils ne servent qu'à
  /// choisir entre la version claire et la version soutenue d'une palette.
  bool get dim => glazing < 8;
  bool get small => area.inUnit(Unit.squareFoot).toDouble() < 100;
}

/// Palette de départ, avec un ton clair et un ton soutenu.
@immutable
class DecorMood {
  const DecorMood(
    this.id,
    this.name,
    this.story, {
    required this.light,
    required this.deep,
    required this.floor,
    required this.wetFloor,
    required this.colors,
  });
  final String id;
  final Bi name, story;
  final String light, deep, floor, wetFloor;
  final Map<DecorRole, String> colors;
}

const List<DecorMood> decorMoods = [
  DecorMood(
    'nordic',
    Bi('Nordique', 'Nordic'),
    Bi(
      'Blanc doux, bois clair et une touche de bleu : peu de contrastes, '
          'pour une pièce calme.',
      'Soft white, light wood and a touch of blue: low contrast for a calm '
          'room.',
    ),
    light: 'EEF0EE',
    deep: 'BCD3DE',
    floor: 'oak',
    wetFloor: 'white_tile',
    colors: {
      DecorRole.fabric: 'C9CDD0',
      DecorRole.rug: 'EEF0EE',
      DecorRole.curtain: 'F7F7F5',
      DecorRole.wood: 'D2AC78',
      DecorRole.cabinet: 'F7F7F5',
      DecorRole.accent: '4F6F86',
    },
  ),
  DecorMood(
    'forest',
    Bi('Forêt', 'Forest'),
    Bi(
      'Verts et noyer : des couleurs voisines, réchauffées par le bois foncé.',
      'Greens and walnut: neighbouring colours warmed by dark wood.',
    ),
    light: 'BFD0C3',
    deep: '6F8A74',
    floor: 'walnut',
    wetFloor: 'slate_tile',
    colors: {
      DecorRole.fabric: 'DDD3C4',
      DecorRole.rug: 'F3EAD9',
      DecorRole.curtain: 'F3EAD9',
      DecorRole.wood: '5A3D2B',
      DecorRole.cabinet: '6F8A74',
      DecorRole.accent: 'C99F6B',
    },
  ),
  DecorMood(
    'sun',
    Bi('Terre et soleil', 'Earth & sun'),
    Bi(
      'Crème, terre cuite et ocre : des tons chauds qui se répondent.',
      'Cream, terracotta and ochre: warm tones that echo one another.',
    ),
    light: 'F3EAD9',
    deep: 'E9C9BC',
    floor: 'herringbone',
    wetFloor: 'terracotta',
    colors: {
      DecorRole.fabric: 'DDD3C4',
      DecorRole.rug: 'C67B57',
      DecorRole.curtain: 'F3EAD9',
      DecorRole.wood: 'A9764A',
      DecorRole.cabinet: 'F3EAD9',
      DecorRole.accent: 'E8C76A',
    },
  ),
  DecorMood(
    'night',
    Bi('Nuit', 'Night'),
    Bi(
      'Bleu profond et chêne : un fort contraste entre les murs et le bois.',
      'Deep blue and oak: strong contrast between walls and wood.',
    ),
    light: 'C9CDD0',
    deep: '26394D',
    floor: 'oak',
    wetFloor: 'slate_tile',
    colors: {
      DecorRole.fabric: '8E979D',
      DecorRole.rug: 'DDD3C4',
      DecorRole.curtain: 'C9CDD0',
      DecorRole.wood: 'A9764A',
      DecorRole.cabinet: '26394D',
      DecorRole.accent: 'E8C76A',
    },
  ),
  DecorMood(
    'city',
    Bi('Urbain', 'Urban'),
    Bi(
      'Gris, noir et béton : une base neutre, un seul accent.',
      'Greys, black and concrete: a neutral base with a single accent.',
    ),
    light: 'C9CDD0',
    deep: '8E979D',
    floor: 'grey_wood',
    wetFloor: 'slate_tile',
    colors: {
      DecorRole.fabric: '8E979D',
      DecorRole.rug: 'C9CDD0',
      DecorRole.curtain: 'EEF0EE',
      DecorRole.wood: '1E2226',
      DecorRole.cabinet: '8E979D',
      DecorRole.accent: 'B5533C',
    },
  ),
];

/// Décline [mood] pour les pièces [rooms], d'après ce qui y est mesuré.
/// Toujours le même résultat pour le même plan.
DecorIdea moodIdea(Plan plan, DecorMood mood, Iterable<String> rooms) =>
    DecorIdea(mood.name, {
      for (final id in rooms) id: _look(RoomFacts.of(plan, id), mood),
    });

RoomLook _look(RoomFacts f, DecorMood m) {
  final light = f.dim || f.small, feet = f.area.inUnit(Unit.squareFoot);
  final size = feet.toDouble().round();
  return RoomLook(
    paint: light ? m.light : m.deep,
    floor: f.wet ? m.wetFloor : m.floor,
    colors: {
      for (final i in f.items) ?decorRole(i.type): ?m.colors[decorRole(i.type)],
    },
    why: [
      m.story,
      f.dim
          ? Bi(
              'Fenêtres : ${f.glazing} % de la surface du plancher. Un ton '
                  'clair renvoie mieux ce peu de lumière.',
              'Windows: ${f.glazing}% of the floor area. A light tone reflects '
                  'that limited light better.',
            )
          : f.small
          ? Bi(
              'Pièce de $size pi² : un ton clair la fait paraître plus '
                  'grande.',
              'A $size sq ft room: a light tone makes it feel larger.',
            )
          : Bi(
              'Pièce de $size pi² avec ${f.glazing} % de fenêtres : elle '
                  'supporte un ton soutenu.',
              'A $size sq ft room with ${f.glazing}% windows: it can carry a '
                  'deeper tone.',
            ),
      if (f.wet)
        const Bi(
          'Appareils sanitaires présents : carrelage au sol, qui craint moins '
              'l’eau que le bois.',
          'Plumbing fixtures present: tile floor, less sensitive to water than '
              'wood.',
        ),
    ],
  );
}

/// Constat sur une pièce, vérifiable sur le plan.
@immutable
class DecorNote {
  const DecorNote(this.roomId, this.text, this.why, {this.items = const []});
  final String roomId;
  final Bi text, why;
  final List<String> items;
}

const _lights = {
  'recessed_light',
  'ceiling_light',
  'pendant',
  'ceiling_fan',
  'sconce',
  'floor_lamp',
  'table_lamp',
};

/// Suggestions d'aménagement. Chacune dit ce qui a été constaté; aucune n'est
/// une exigence, aucune n'est appliquée d'office.
List<DecorNote> decorNotes(Plan plan, String roomId) {
  final f = RoomFacts.of(plan, roomId), notes = <DecorNote>[];
  if (f.items.isEmpty) return notes;
  String name(Item i, String lang) => itemType(i.type).name.of(lang);
  for (var a = 0; a < f.items.length; a++) {
    for (var b = a + 1; b < f.items.length; b++) {
      final x = f.items[a], y = f.items[b];
      if (_flat.contains(x.type) || _flat.contains(y.type)) continue;
      if (itemsCollide(x, y, slack: 0.03)) {
        notes.add(
          DecorNote(
            roomId,
            const Bi('Écarter deux objets', 'Move two objects apart'),
            Bi(
              '« ${name(x, 'fr')} » et « ${name(y, 'fr')} » se chevauchent '
                  'sur le plan.',
              '“${name(x, 'en')}” and “${name(y, 'en')}” overlap on the plan.',
            ),
            items: [x.id, y.id],
          ),
        );
      }
    }
  }
  if (!f.items.any((i) => _lights.contains(i.type))) {
    notes.add(
      DecorNote(
        roomId,
        const Bi('Ajouter un éclairage', 'Add a light'),
        const Bi(
          'Aucun luminaire n’est placé dans cette pièce.',
          'No light fixture is placed in this room.',
        ),
      ),
    );
  }
  return notes;
}

const _flat = {'rug', 'rug_round', 'curtains'};

// ------------------------------------------------ Idée demandée à une IA

/// Demande à remettre à l'assistant de son choix. Elle décrit les pièces par
/// des numéros et des mesures arrondies : ni nom, ni adresse, ni projet.
String ideaRequest(
  Plan plan,
  List<String> rooms, {
  required String lang,
  String wish = '',
}) {
  final described = [
    for (final (n, id) in rooms.indexed)
      () {
        final f = RoomFacts.of(plan, id), r = plan.rooms[id]!;
        final types = {for (final i in f.items) i.type}.toList()..sort();
        return {
          'room': 'R${n + 1}',
          'floor_area_sqft': f.area.inUnit(Unit.squareFoot).toDouble().round(),
          'window_to_floor_percent': f.glazing,
          'plumbing_fixtures': f.wet,
          'objects': types,
          'current_floor': r.floor ?? defaultFloor,
          'current_wall_color': r.paint ?? defaultPaint,
        };
      }(),
  ];
  const format = {
    'name': 'short name',
    'rooms': [
      {
        'room': 'R1',
        'wall_color': 'RRGGBB',
        'floor': 'one of the allowed floors',
        'colors': {'fabric': 'RRGGBB'},
        'why': 'one or two sentences',
      },
    ],
  };
  final french = lang != 'en';
  return [
    french
        ? 'Propose une ambiance de décoration pour ces pièces. Ne change que '
              'les couleurs et le revêtement de sol : les mesures, les murs et '
              'les objets restent tels quels.'
        : 'Suggest a decorating mood for these rooms. Change only colours and '
              'floor covering: measurements, walls and objects stay as they '
              'are.',
    if (wish.trim().isNotEmpty)
      french ? 'Souhait : ${wish.trim()}' : 'Wish: ${wish.trim()}',
    const JsonEncoder.withIndent('  ').convert({'rooms': described}),
    french
        ? 'Sols permis : ${floorFinishes.keys.join(', ')}. Rôles de couleur '
              'permis : ${DecorRole.values.map((r) => r.name).join(', ')}.'
        : 'Allowed floors: ${floorFinishes.keys.join(', ')}. Allowed colour '
              'roles: ${DecorRole.values.map((r) => r.name).join(', ')}.',
    french
        ? 'Réponds seulement avec ce JSON, et explique chaque choix en '
              'français dans « why » :'
        : 'Reply only with this JSON, and explain each choice in English in '
              '"why":',
    const JsonEncoder.withIndent('  ').convert(format),
  ].join('\n\n');
}

/// Idée relue d'une réponse. Tout ce qui n'est pas une apparence connue est
/// écarté et compté dans [ignored].
typedef IdeaReading = ({DecorIdea idea, int ignored});

const maxIdeaLength = 64 * 1024;

/// Lit la réponse [text] pour les pièces [rooms], numérotées comme dans
/// [ideaRequest]. Lève [FormatException] si rien n'est utilisable.
IdeaReading readIdea(String text, List<String> rooms) {
  if (text.length > maxIdeaLength) throw const FormatException('Trop long');
  final start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start < 0 || end <= start) throw const FormatException('Aucun JSON');
  final json = jsonDecode(text.substring(start, end + 1));
  if (json is! Map || json['rooms'] is! List) {
    throw const FormatException('Forme inattendue');
  }
  var ignored = json.keys.where((k) => k != 'name' && k != 'rooms').length;
  T? keep<T>(Object? v, bool Function(T) ok) {
    if (v == null) return null;
    if (v is T && ok(v as T)) return v as T;
    ignored++;
    return null;
  }

  final hex = RegExp(r'^#?([0-9A-Fa-f]{6})$');
  String? color(Object? v) => switch (keep<String>(v, hex.hasMatch)) {
    null => null,
    final s => hex.firstMatch(s)!.group(1)!.toUpperCase(),
  };
  String clean(String s, int max) {
    final t = s
        .replaceAll(RegExp(r'[\x00-\x1f\u200b-\u202e\u2066-\u2069]'), ' ')
        .trim();
    return t.length > max ? '${t.substring(0, max)}…' : t;
  }

  final looks = <String, RoomLook>{};
  for (final r in json['rooms'] as List) {
    final n = r is Map
        ? RegExp(r'^R(\d{1,3})$').firstMatch('${r['room']}')
        : null;
    final at = n == null ? 0 : int.parse(n.group(1)!);
    if (r is! Map || at < 1 || at > rooms.length) {
      ignored++;
      continue;
    }
    ignored += r.keys
        .where(
          (k) => !const {
            'room',
            'wall_color',
            'floor',
            'colors',
            'why',
          }.contains(k),
        )
        .length;
    final roles = <DecorRole, String>{};
    for (final e
        in (keep<Map<Object?, Object?>>(r['colors'], (_) => true) ?? const {})
            .entries) {
      final role = DecorRole.values.where((x) => x.name == e.key).firstOrNull;
      final c = role == null ? null : color(e.value);
      role == null
          ? ignored++
          : c != null
          ? roles[role] = c
          : null;
    }
    final why = keep<String>(r['why'], (_) => true);
    final look = RoomLook(
      paint: color(r['wall_color']),
      floor: keep<String>(r['floor'], floorFinishes.containsKey),
      colors: roles,
      why: [if (why != null) Bi(clean(why, 400), clean(why, 400))],
    );
    if (look.paint != null || look.floor != null || roles.isNotEmpty) {
      looks[rooms[at - 1]] = look;
    }
  }
  if (looks.isEmpty) throw const FormatException('Rien d’utilisable');
  final name = clean('${json['name'] ?? 'IA'}', 40);
  return (idea: DecorIdea(Bi(name, name), looks), ignored: ignored);
}
