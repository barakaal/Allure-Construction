import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch, n, sf;
import 'quantity_test.dart' show throwsCode;

Quantity get wallT => inch('9/2');

Plan rect({
  Object l = 10,
  Object w = 12,
  Plan? on,
  Pt? at,
  String name = 'A',
}) => (on ?? Plan.empty).addRectangle(
  name: name,
  length: ft(l),
  width: ft(w),
  height: ft(8),
  thickness: wallT,
  origin: at,
);

Plan door(Plan p, String wall, {Object at = 2, Object w = 3, Object h = 7}) =>
    p.addOpening(
      wallId: wall,
      kind: OpeningKind.door,
      offset: ft(at),
      width: ft(w),
      height: ft(h),
      sill: ft(0),
    );

Plan window(Plan p, String wall, {Object at = 6}) => p.addOpening(
  wallId: wall,
  kind: OpeningKind.window,
  offset: ft(at),
  width: ft(3),
  height: ft(4),
  sill: ft(3),
);

RoomTakeoff takeoff(Plan p, [String? id]) =>
    RoomTakeoff.of(p, id == null ? p.rooms.values.first : p.rooms[id]!);

void main() {
  group('géométrie', () {
    test('polygones simples ou non', () {
      final sq = [Pt.of(0, 0), Pt.of(2, 0), Pt.of(2, 2), Pt.of(0, 2)];
      expect(isSimplePolygon(sq), isTrue);
      expect(signedArea(sq), rat(4));
      expect(isSimplePolygon([sq[0], sq[2], sq[1], sq[3]]), isFalse);
      expect(isSimplePolygon([sq[0], sq[1], sq[0], sq[3]]), isFalse);
      expect(isSimplePolygon([sq[0], sq[1]]), isFalse);
      expect(
        isSimplePolygon([Pt.of(0, 0), Pt.of(3, 0), Pt.of(1, 0), Pt.of(1, 2)]),
        isFalse,
        reason: 'demi-tour',
      );
    });
    test('point intérieur d’un L et d’un U', () {
      final u = [
        Pt.of(0, 0),
        Pt.of(5, 0),
        Pt.of(5, 4),
        Pt.of(4, 4),
        Pt.of(4, 1),
        Pt.of(1, 1),
        Pt.of(1, 4),
        Pt.of(0, 4),
      ];
      expect(locate(interiorPoint(u), u), Side.inside);
      expect(locate(Pt.of(2, 3), u), Side.outside);
      expect(locate(Pt.of(2, 1), u), Side.boundary);
    });
  });

  group('cas de référence depuis un plan', () {
    var p = rect();
    final walls = p.walls.keys.toList();
    p = window(door(p, walls[0]), walls[1]);
    final t = takeoff(p);
    test('mesures', () {
      expect(t.floorArea, sf(120));
      expect(t.perimeter, ft(44));
      expect(t.wallGrossArea, sf(352));
      expect(t.wallNetArea, sf(319));
      expect(t.baseboard, ft(41));
    });
    test('matériaux calculés sur le plan', () {
      final room = p.rooms.keys;
      final paint = runOnPlan(calculatorById('paint'), p, room, {});
      expect(
        formatRational(
          paint.lines.single.net.inUnit(Unit.usGallon),
          decimals: 3,
        ),
        '1.823',
      );
      final floor = runOnPlan(calculatorById('floor_covering'), p, room, {
        'boxCoverage': sf(20),
      });
      expect(floor.lines.single.packages, 7);
      final casing = runOnPlan(calculatorById('casing'), p, room, {
        'allowance': inch(0),
      });
      expect(casing.lines.single.net, ft(17 + 14));
    });
  });

  group('murs partagés', () {
    test('pièce contiguë : un seul mur mitoyen', () {
      var p = rect();
      final east = p.walls.keys.elementAt(1);
      p = p.addAdjacent(
        wallId: east,
        name: 'B',
        depth: ft(9),
        thickness: wallT,
      );
      expect(p.walls.length, 7);
      expect(p.nodes.length, 6);
      expect(p.roomsOf(east).length, 2);
      final b = p.rooms.values.last;
      expect(takeoff(p, b.id).floorArea, sf(108));
      expect(
        () => p.addAdjacent(
          wallId: east,
          name: 'C',
          depth: ft(9),
          thickness: wallT,
        ),
        throwsCode('wall_already_shared'),
      );

      // La porte mitoyenne compte sur les deux faces, mais une fois en ossature.
      p = door(p, east);
      final both = p.rooms.values
          .map((r) => RoomTakeoff.of(p, r))
          .reduce((a, b) => a + b);
      expect(both.wallOpeningArea, sf(42));
      final framing = runOnPlan(
        calculatorById('wall_framing'),
        p,
        p.rooms.keys,
        {'studStock': ft(8)},
      );
      expect(framing.lines.first.formula.fr, contains('2 poteaux'));
      expect((framing.inputs['walls']! as List).length, 7);
      expect(framing.status, ResultStatus.nonCertified);
    });

    test('mur plus court contre un mur long : scission en T', () {
      var p = rect(l: 20, w: 10);
      final south = p.walls.keys.first;
      final len = p.wallLength(p.walls[south]!);
      p = door(p, south, at: 15);
      // Pièce au sud, partageant une partie du mur.
      p = p.addPolygon(
        name: 'B',
        axis: [Pt.of(0, 0), Pt.of(3, 0), Pt.of(3, -2), Pt.of(0, -2)],
        height: ft(8),
        thickness: wallT,
      );
      expect(p.walls.length, 8);
      expect(p.wallLength(p.walls[south]!), rat(3));
      final o = p.openings.values.single;
      expect(o.wallId, isNot(south));
      expect(o.offset, ft(15).si - rat(3), reason: 'position réelle conservée');
      expect(takeoff(p, p.rooms.keys.first).floorArea, sf(200));
      // Retirer B redonne le plan initial.
      final back = p.removeRoom(p.rooms.keys.last);
      expect(back.walls.length, 4);
      expect(back.nodes.length, 4);
      expect(
        back.wallLength(
          back
              .wallsOf(back.rooms.values.single)
              .firstWhere((w) => back.openingsOf(w.id).isNotEmpty),
        ),
        len,
      );
      expect(back.openings.values.single.offset, ft(15).si);
    });

    test('pièce contiguë plus courte ou plus longue que le mur', () {
      final p = rect(l: 20, w: 10);
      final s = p.walls.keys.first;
      for (final (len, end) in [(8, false), (8, true), (25, false)]) {
        final q = p.addAdjacent(
          wallId: s,
          name: 'B',
          depth: ft(6),
          thickness: wallT,
          length: ft(len),
          fromEnd: end,
        );
        expect(takeoff(q, q.rooms.keys.last).floorArea, sf(6 * len));
        expect(takeoff(q, q.rooms.keys.first).floorArea, sf(200));
        expect(q.walls.length, 8);
      }
    });

    test('chevauchements refusés', () {
      final p = rect();
      expect(() => rect(on: p, at: Pt.of(1, 1)), throwsCode('walls_cross'));
      expect(
        () => rect(on: p, at: Pt.of(1, 1), l: 2, w: 2),
        throwsCode('rooms_overlap'),
      );
      expect(() => rect(on: p), throwsCode('rooms_overlap'));
      expect(rect(on: p, at: Pt.of(20, 20)).rooms.length, 2);
    });
    test('mur rejoignant une ouverture refusé', () {
      final p = door(rect(l: 20), 'w5', at: 9);
      expect(p.walls.keys.first, 'w5');
      final x = ft(10).si;
      expect(
        () => p.addPolygon(
          name: 'B',
          axis: [Pt.of(0, 0), Pt(x, rat(0)), Pt(x, rat(-2)), Pt.of(0, -2)],
          height: ft(8),
          thickness: wallT,
        ),
        throwsCode('opening_split'),
      );
    });
  });

  group('formes', () {
    test('L : contour intérieur exact', () {
      Pt f(int x, int y) => Pt(ft(x).si, ft(y).si);
      final l = [f(0, 0), f(12, 0), f(12, 5), f(5, 5), f(5, 10), f(0, 10)];
      final p = Plan.empty.addInteriorPolygon(
        name: 'L',
        interior: l,
        height: ft(8),
        thickness: wallT,
      );
      final t = takeoff(p);
      expect(t.floorArea, sf(85));
      expect(t.perimeter, ft(44));
      // Sens horaire accepté : même résultat.
      final q = Plan.empty.addInteriorPolygon(
        name: 'L',
        interior: l.reversed.toList(),
        height: ft(8),
        thickness: wallT,
      );
      expect(takeoff(q).floorArea, sf(85));
    });
    test('mur diagonal 3-4-5 exact et non pythagoricien approché', () {
      final p = Plan.empty.addInteriorPolygon(
        name: 'T',
        interior: [Pt.of(0, 0), Pt.of(4, 0), Pt.of(0, 3)],
        height: ft(8),
        thickness: wallT,
      );
      expect(takeoff(p).floorArea.si, rat(6));
      expect(takeoff(p).perimeter.si, rat(12));
      final q = Plan.empty.addInteriorPolygon(
        name: 'T',
        interior: [Pt.of(0, 0), Pt.of(4, 0), Pt.of(1, 3)],
        height: ft(8),
        thickness: wallT,
      );
      expect(formatRational(takeoff(q).floorArea.si, decimals: 9), '6');
    });
    test('épaisseurs différentes : le décroché est compté', () {
      var p = rect(l: 20, w: 10);
      p = p.addPolygon(
        name: 'B',
        axis: [Pt.of(0, 0), Pt.of(3, 0), Pt.of(3, -2), Pt.of(0, -2)],
        height: ft(8),
        thickness: wallT,
      );
      final south = p.walls.values.firstWhere(
        (w) => p.roomsOf(w.id).length == 2,
      );
      final before = takeoff(p, p.rooms.keys.first);
      p = p.updateWall(south.id, thickness: inch('13/2'));
      final after = takeoff(p, p.rooms.keys.first);
      expect(after.floorArea < before.floorArea, isTrue);
      // Le retour d'un pouce s'ajoute; le mur ouest perd un pouce.
      expect(after.perimeter, before.perimeter);
    });
    test('pièce trop petite pour ses murs', () {
      expect(
        () => Plan.empty.addPolygon(
          name: 'x',
          axis: [Pt.of(0, 0), Pt.of('0.1', 0), Pt.of('0.1', 1), Pt.of(0, 1)],
          height: ft(8),
          thickness: wallT,
        ),
        throwsCode('room_too_small'),
      );
    });
  });

  group('modifications', () {
    test('changer une cote recalcule la pièce et sa voisine', () {
      var p = rect();
      final [s, e, _, _] = p.walls.keys.toList();
      p = p.addAdjacent(wallId: e, name: 'B', depth: ft(9), thickness: wallT);
      final [a, b] = p.rooms.keys.toList();
      expect(p.sideLength(a, s), ft(10));
      p = p.setSideLength(a, s, ft(11));
      expect(takeoff(p, a).floorArea, sf(132));
      expect(
        takeoff(p, b).floorArea,
        sf(96),
        reason: 'le mitoyen est déplacé, pas copié',
      );
    });
    test('une ouverture garde sa position réelle', () {
      var p = rect();
      final [s, _, _, w] = p.walls.keys.toList();
      p = door(p, s, at: 2);
      final x0 = p.start(p.walls[s]!).x + p.openings.values.single.offset;
      p = p.moveWall(w, Pt(ft(-1).si, rat(0)));
      expect(p.start(p.walls[s]!).x + p.openings.values.single.offset, x0);
      expect(p.sideLength(p.rooms.keys.first, s), ft(11));
    });
    test('verrou : une cote confirmée ne change pas silencieusement', () {
      var p = rect();
      final [s, e, _, _] = p.walls.keys.toList();
      p = p.updateWall(s, locked: true);
      final room = p.rooms.keys.first;
      expect(
        () => p.setSideLength(room, s, ft(11)),
        throwsCode('locked_dimension'),
      );
      expect(p.setSideLength(room, e, ft(13)).sideLength(room, e), ft(13));
      expect(
        p
            .updateWall(s, locked: false)
            .setSideLength(room, s, ft(11))
            .sideLength(room, s),
        ft(11),
      );
    });
    test('diviser puis réunir une pièce', () {
      var p = rect(l: 20, w: 10);
      final t = wallT.si;
      final y = (ft(10).si + t);
      p = p.splitRoom(
        p.rooms.keys.first,
        Pt.of(2, 0),
        Pt(rat(2), y),
        newName: 'B',
        thickness: wallT,
      );
      expect(p.rooms.length, 2);
      expect(p.walls.length, 7);
      final sum = p.rooms.keys
          .map((r) => takeoff(p, r).floorArea)
          .reduce((a, b) => a + b);
      expect(sum, sf(200) - ft(10) * wallT);
      expect(
        () => p.splitRoom(
          p.rooms.keys.first,
          Pt.of(0, 0),
          Pt.of(1, 0),
          newName: 'x',
          thickness: wallT,
        ),
        throwsCode('invalid_partition'),
      );
    });
    test('ouvertures : limites de face, chevauchement, plafond', () {
      final p = rect();
      final s = p.walls.keys.first;
      expect(
        () => door(p, s, at: 0),
        throwsCode('opening_outside_wall'),
        reason: 'cachée par le mur voisin',
      );
      expect(() => door(p, s, at: 8), throwsCode('opening_outside_wall'));
      expect(() => door(door(p, s), s, at: 4), throwsCode('openings_overlap'));
      expect(() => door(p, s, h: 9), throwsCode('opening_too_high'));
      final q = door(p, s);
      expect(
        () => q.updateRoom(q.rooms.keys.first, ceilingHeight: ft(6)),
        throwsCode('opening_too_high'),
      );
    });
    test('une erreur laisse le plan intact', () {
      final p = rect();
      final before = jsonEncode(p.toJson());
      expect(
        () => p.moveNode(p.nodes.keys.first, Pt.of(50, 50)),
        throwsA(isA<EngineException>()),
      );
      expect(jsonEncode(p.toJson()), before);
    });
    test('hauteur de mur : suit le plus haut plafond adjacent', () {
      var p = rect();
      final e = p.walls.keys.elementAt(1);
      p = p.addAdjacent(wallId: e, name: 'B', depth: ft(9), thickness: wallT);
      p = p.updateRoom(p.rooms.keys.last, ceilingHeight: ft(9));
      expect(p.walls[e]!.height, ft(9).si);
      expect(takeoff(p, p.rooms.keys.first).wallGrossArea, sf(352));
    });
  });

  group('historique et JSON', () {
    test('annuler, rétablir, nouvelle branche', () {
      final h = const History(1).push(2).push(3);
      expect(h.undo().present, 2);
      expect(h.undo().undo().undo().present, 1);
      expect(h.undo().redo().present, 3);
      expect(h.undo().push(9).canRedo, isFalse);
      var long = const History(0);
      for (var i = 1; i < 300; i++) {
        long = long.push(i);
      }
      expect(long.past.length, History.limit);
      expect(long.past.last, 298);
    });
    test('aller-retour exact', () {
      var p = rect();
      p = window(door(p, p.walls.keys.first), p.walls.keys.elementAt(1));
      final s = jsonEncode(p.toJson());
      final back = Plan.fromJson((jsonDecode(s) as Map).cast());
      expect(jsonEncode(back.toJson()), s);
      expect(
        rect(on: back, at: Pt.of(20, 0)).rooms.length,
        2,
        reason: 'pas de collision d’identifiants',
      );
    });
    test('documents invalides refusés', () {
      final j = rect().toJson();
      expect(() => Plan.fromJson({}), throwsFormatException);
      expect(() => Plan.fromJson({...j, 'version': 99}), throwsFormatException);
      expect(
        () => Plan.fromJson({...j, 'walls': <Object>[]}),
        throwsFormatException,
      );
      expect(() => Plan.fromJson({...j, 'nodes': 3}), throwsFormatException);
      expect(
        () => Plan.fromJson({
          ...j,
          'openings': [
            {'id': 'o'},
          ],
        }),
        throwsFormatException,
      );
    });
  });

  test('un brouillon est signalé dans chaque résultat', () {
    final p = Plan.empty.addRectangle(
      name: 'S',
      length: ft(10),
      width: ft(10),
      height: ft(8),
      thickness: wallT,
      status: RoomStatus.draft,
      provenance: Provenance.fixture,
    );
    for (final c
        in catalog.where(supportsPlan).where((c) => c.id != 'casing')) {
      final values = {
        for (final s in planParams(c))
          s.key:
              s.initial ??
              (s.kind == ParamKind.count ? n(2) : Quantity.of(1, s.imperial)),
      };
      final r = runOnPlan(c, p, p.rooms.keys, values);
      expect(r.warnings.first.fr, startsWith('BROUILLON'), reason: c.id);
    }
    expect(
      () => runOnPlan(calculatorById('casing'), p, p.rooms.keys, {}),
      throwsCode('nothing_to_compute'),
    );
    expect(
      () => runOnPlan(calculatorById('paint'), p, [], {}),
      throwsCode('no_room'),
    );
  });
}
