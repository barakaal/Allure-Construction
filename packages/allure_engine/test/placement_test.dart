import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch;
import 'plan_test.dart' show door, rect, wallT, window;
import 'quantity_test.dart' show throwsCode;

final Rational in1 = inch(1).si;
Item make(String type) => newItem(itemType(type));

void main() {
  final plan = rect();
  final walls = plan.walls.keys.toList();
  final room = plan.rooms.keys.single;
  final t = wallT.si;

  group('dessin', () {
    RectDraft draw(Plan p, Pt a, Pt b) =>
        draftRectangle(p, a, b, thickness: t, step: in1, reach: rat('15/100'));

    test('cote intérieure ronde', () {
      final d = draw(Plan.empty, Pt.of(0, 0), Pt.of('3.0637', '-2.4712'));
      expect((d.width / in1).isInteger, isTrue);
      expect((d.depth / in1).isInteger, isTrue);
      expect(d.y1, rat(0));
      expect(d.usable, isTrue);
      expect(draw(Plan.empty, Pt.of(0, 0), Pt.of('0.2', 3)).usable, isFalse);
    });

    test('aimanté sur un mur existant : mur mitoyen unique', () {
      final x = (ft(10) + wallT).si;
      final d = draw(
        plan,
        Pt(x + rat('1/10'), rat('1/20')),
        Pt(x + rat(3), rat(2)),
      );
      expect(d.x0, x);
      expect(d.y0, rat(0));
      final p = plan.addPolygon(
        name: 'B',
        axis: d.axis,
        height: ft(8),
        thickness: wallT,
      );
      expect(p.rooms.length, 2);
      expect(
        p.walls.values.where((w) => p.roomsOf(w.id).length == 2).length,
        1,
      );
    });

    test('cloison redressée, distance intérieure ronde', () {
      final cut = draftPartition(
        plan,
        room,
        Pt.of('1.52', '0.5'),
        Pt.of('1.58', '2.5'),
        thickness: t,
        step: in1,
      )!;
      expect(cut.$1.x, cut.$2.x);
      final p = plan.splitRoom(
        room,
        cut.$1,
        cut.$2,
        newName: 'B',
        thickness: wallT,
      );
      expect(p.rooms.length, 2);
      // L'autre côté absorbe l'épaisseur de la cloison.
      final widths = [
        for (final r in p.rooms.values)
          () {
            final xs = p.interior(r).points.map((q) => q.x).toList()..sort();
            return (xs.last - xs.first) / in1;
          }(),
      ];
      expect(widths.where((w) => w.isInteger).length, 1);
      expect(widths[0] + widths[1], rat('231/2'));
      expect(
        draftPartition(
          plan,
          room,
          Pt.of(9, 9),
          Pt.of(9, 10),
          thickness: t,
          step: in1,
        ),
        isNull,
      );
    });

    test('contour libre : aligné sur le premier point', () {
      final v = snapVertex(
        Plan.empty,
        Pt.of('0.04', 3),
        [Pt.of(0, 0), Pt.of(4, 0)],
        step: in1,
        reach: rat('1/10'),
      );
      expect(v.x, rat(0));
    });
  });

  group('objets', () {
    test('adossé au mur, façade vers la pièce', () {
      final i = placeItem(plan, make('sofa'), Pt.of('1.5', '0.6'), step: in1);
      expect(i.wallId, walls[0]);
      expect(i.at.y, roundTo(t / rat(2) + i.depth / rat(2), 6));
      // Mur sud : la façade regarde +y.
      expect(i.angle, rat(180));
    });

    test('coin puis voisin : bord à bord', () {
      final a = placeItem(
        plan,
        make('base_cabinet'),
        Pt.of('.3', '.3'),
        step: in1,
      );
      final p = plan.addItem(a);
      final b = placeItem(
        p,
        make('base_cabinet'),
        Pt(t / rat(2) + inch(37).si, rat('.3')),
        step: in1,
      );
      expect((b.at.x - a.at.x - a.width).abs() < rat('1/100000'), isTrue);
      expect(itemsCollide(a, b), isFalse);
      expect(itemsCollide(a, b.copyWith(at: b.at - Pt.of('.2', 0))), isTrue);
    });

    test('mural, plafond, sur un meuble', () {
      final o = placeItem(plan, make('outlet'), Pt.of('1.5', '1.5'), step: in1);
      expect(o.wallId, isNotNull);
      expect(o.elevation, inch(12).si);
      final l = placeItem(plan, make('ceiling_light'), Pt.of(1, 1), step: in1);
      expect(l.elevation + l.height, ft(8).si);
      final desk = placeItem(plan, make('desk'), Pt.of('1.5', '.4'), step: in1);
      final c = placeItem(
        plan.addItem(desk),
        make('computer'),
        desk.at,
        step: in1,
      );
      expect(c.elevation, desk.height);
      expect(
        () => placeItem(Plan.empty, make('outlet'), Pt.of(0, 0), step: in1),
        throwsCode('needs_wall'),
      );
    });

    test('un objet adossé suit son mur, une rotation comprise', () {
      final p = plan.addItem(
        placeItem(plan, make('sofa'), Pt.of('1.5', '0.6'), step: in1),
      );
      final i = p.items.values.single;
      final moved = p.moveWall(walls[0], Pt.of(0, '-.5')).items.values.single;
      expect(moved.at, i.at - Pt.of(0, '.5'));
      final thick = p.updateWall(walls[0], thickness: wallT.scale(rat(2)));
      expect(thick.items.values.single.at.y, i.at.y + t / rat(2));
      final n = p.walls[walls[0]]!.b;
      final turned = p.moveNode(n, p.nodes[n]! + Pt.of(0, '-.5'));
      final j = turned.items.values.single;
      expect(j.angle, isNot(i.angle));
      final f = nearestFace(turned, j.at)!;
      expect(f.$1.wallId, walls[0]);
      expect(f.$2, closeTo(i.depth.toDouble() / 2, .01));
    });

    test('étirer garde le bord opposé', () {
      final i = make('island').copyWith(angle: rat(90), at: Pt.of(1, 1));
      final a = ItemFrame(i).at(0, .5);
      final b = ItemFrame(stretchItem(i, ItemEdge.right, rat(3))).at(0, .5);
      expect(b.$1, closeTo(a.$1, 1e-5));
      expect(b.$2, closeTo(a.$2, 1e-5));
    });

    test('mur scindé puis pièce retirée : l’objet garde un mur valide', () {
      var p = plan.addItem(
        placeItem(plan, make('sofa'), Pt.of('2.2', '0.6'), step: in1),
      );
      p = p.splitRoom(
        room,
        Pt.of(1, 0),
        Pt(rat(1), (ft(12) + wallT).si),
        newName: 'B',
        thickness: wallT,
      );
      final i = p.items.values.single;
      final w = p.walls[i.wallId]!;
      expect(p.start(w).x >= rat(1), isTrue);
      final other = p.rooms.values.firstWhere((r) => p.itemsIn(r).isEmpty);
      expect(p.removeRoom(other.id).items.length, 1);
      final own = p.rooms.values.firstWhere((r) => p.itemsIn(r).isNotEmpty);
      expect(p.removeRoom(own.id).items, isEmpty);
    });
  });

  group('ouvertures', () {
    final p = door(window(plan, walls[0]), walls[0]);
    final d = p.openingsOf(walls[0]).first, w = p.openingsOf(walls[0]).last;

    test('glisser s’arrête à la voisine et change de mur', () {
      final q = slideOpening(p, d.id, walls[0], ft(5).si, step: in1);
      expect(q.openings[d.id]!.end <= w.offset, isTrue);
      final r = slideOpening(p, d.id, walls[1], ft(6).si, step: in1);
      expect(r.openings[d.id]!.wallId, walls[1]);
      final c = r.openings[d.id]!;
      final mid = p.wallLength(p.walls[walls[1]]!) / rat(2);
      expect(c.offset + c.width / rat(2), mid, reason: 'centrage aimanté');
    });

    test('étirer borne chaque côté', () {
      final o = stretchOpening(
        p,
        w.id,
        end: rat(99),
        top: rat(99),
        bottom: rat(-1),
      );
      final n = o.openings[w.id]!;
      expect(n.end, p.wallLength(p.walls[walls[0]]!) - t / rat(2));
      expect(n.sill, rat(0));
      expect(n.top, ft(8).si);
      final s = stretchOpening(p, w.id, start: rat(99)).openings[w.id]!;
      expect(s.width, rat('3/10'));
    });

    test('ajout sans place refusé', () {
      final small = rect(l: 2, w: 2);
      final id = small.walls.keys.first;
      final style = openingStyles.firstWhere((s) => s.id == 'garage');
      final one = addOpeningAt(small, style, id, ft(1).si, step: in1);
      expect(one.openings.values.single.width, ft(2).si);
      expect(
        () => addOpeningAt(one, style, id, ft(1).si, step: in1),
        throwsCode('no_space'),
      );
    });
  });

  test(
    'ensembles : tout tient, rien ne se chevauche ni ne bloque la porte',
    () {
      for (final kit in roomKits) {
        final p = addKitRoom(
          Plan.empty,
          kit,
          name: 'X',
          origin: Pt.of(0, 0),
          thickness: wallT,
        );
        final wanted = kit.items.fold(0, (n, k) => n + k.count);
        expect(
          p.items.length,
          greaterThanOrEqualTo(wanted - 1),
          reason: '${kit.id}: ${p.items.values.map((i) => i.type).join(' ')}',
        );
        final r = p.rooms.values.single;
        expect(p.itemsIn(r).length, p.items.length, reason: kit.id);
        final again = furnishRoom(
          addKitRoom(
            Plan.empty,
            kit,
            name: 'X',
            origin: Pt.of(0, 0),
            thickness: wallT,
            furnished: false,
          ),
          r.id,
          kit,
        );
        expect(jsonEncode(again.toJson()), jsonEncode(p.toJson()));
        expect(finishMesh(p), isNotEmpty);
      }
    },
  );

  test('document v2 : aller-retour, v1 encore lisible', () {
    var p = addKitRoom(
      Plan.empty,
      roomKit('bathroom'),
      name: 'X',
      origin: Pt.of(0, 0),
      thickness: wallT,
    );
    final i = p.items.values.first;
    p = p.updateItem(i.copyWith(color: () => '123ABC'));
    final j = jsonEncode(p.toJson());
    Map<String, Object?> read() => (jsonDecode(j) as Map).cast();
    expect(jsonEncode(Plan.fromJson(read()).toJson()), j);
    final old = {...rect().toJson(), 'version': 1}..remove('items');
    expect(Plan.fromJson(old).items, isEmpty);
    expect(
      () => Plan.fromJson(
        read()
          ..['items'] = [
            {
              ...i.id == '' ? {} : (read()['items']! as List).first as Map,
              'color': 'x',
            },
          ],
      ),
      throwsFormatException,
    );
  });

  test('inventaire des objets par pièce', () {
    final p = addKitRoom(
      Plan.empty,
      roomKit('dining'),
      name: 'X',
      origin: Pt.of(0, 0),
      thickness: wallT,
    );
    final r = runOnPlan(furnishings, p, p.rooms.keys, {});
    final chairs = r.lines.firstWhere(
      (l) => l.materialId == 'item.dining_chair',
    );
    expect(chairs.packages, 6);
    expect(
      () => runOnPlan(furnishings, plan, plan.rooms.keys, {}),
      throwsCode('nothing_to_compute'),
    );
  });
}
