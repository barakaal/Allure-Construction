import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity m(Object v) => Quantity(rat(v), Dimension.linear);

/// Pièce dont le contour extérieur fini mesure exactement [w] × [h].
Plan box(Object w, Object h, {Object x = 0, Object y = 0, Plan? on}) {
  final t = rat('2/10'), k = t / rat(2);
  return (on ?? Plan.empty).addPolygon(
    name: 'P',
    axis: [
      Pt(rat(x) + k, rat(y) + k),
      Pt(rat(x) + rat(w) - k, rat(y) + k),
      Pt(rat(x) + rat(w) - k, rat(y) + rat(h) - k),
      Pt(rat(x) + k, rat(y) + rat(h) - k),
    ],
    height: m('24/10'),
    thickness: m('2/10'),
  );
}

Plan poly(List<(Object, Object)> pts) => Plan.empty.addPolygon(
  name: 'L',
  axis: [for (final (x, y) in pts) Pt.of(x, y)],
  height: m('24/10'),
  thickness: m('2/10'),
);

Plan roofed(
  Plan p,
  RoofType t, {
  Object rise = 6,
  Object over = '1/2',
  int turn = 0,
}) => p.updateShell(
  p.shell.copyWith(
    roof: () =>
        RoofSpec(type: t, rise: rat(rise), overhang: rat(over), turn: turn),
  ),
);

/// Aire vue du dessus de tous les versants orientés vers le haut.
double topArea(RoofModel r) {
  var s = 0.0;
  for (final f in r.faces) {
    final n = f.normal;
    if (n.z > 1e-6 && f.finish != null) s += n.z / 2;
  }
  return s;
}

void main() {
  group('tous les niveaux sur un même plan', () {
    final low = box(6, 4).addItem(
      newItem(itemType('stairs_u'), box(6, 4)).copyWith(at: Pt.of(2, 2)),
    );
    final house = Building([
      ('a', 'Rez', low),
      ('b', 'Étage', box(6, 4)),
      ('c', 'Combles', box(5, 4)),
    ]);

    test('côte à côte, sans se toucher, avec leurs dimensions', () {
      final flat = FlatHouse(house, 2);
      expect(flat.plan.rooms, hasLength(3));
      expect(flat.plan.items, hasLength(1));
      final boxes = [
        for (final (_, p) in flat.rooms)
          (
            p.map((q) => q.$1).reduce((a, b) => a < b ? a : b),
            p.map((q) => q.$1).reduce((a, b) => a > b ? a : b),
            p.map((q) => q.$2).reduce((a, b) => a < b ? a : b),
            p.map((q) => q.$2).reduce((a, b) => a > b ? a : b),
          ),
      ];
      expect(boxes[0].$2 - boxes[0].$1, closeTo(5.6, 1e-9));
      expect(boxes[2].$2 - boxes[2].$1, closeTo(4.6, 1e-9));
      for (var i = 0; i < 3; i++) {
        for (var j = i + 1; j < 3; j++) {
          final (a, b) = (boxes[i], boxes[j]);
          expect(
            a.$2 < b.$1 || b.$2 < a.$1 || a.$4 < b.$3 || b.$4 < a.$3,
            isTrue,
          );
        }
      }
      // La trémie est dans le plancher de l'étage, pas du rez-de-chaussée.
      expect(flat.wells, hasLength(1));
      final (x, _) = flat.wells.single.first;
      expect(x, greaterThan(flat.shifts[1].$1));
    });

    test('chaque pièce réunie retrouve la sienne', () {
      final flat = FlatHouse(house, 3);
      for (final (r, _) in flat.rooms) {
        final (i, own) = flat.origin(r.id);
        expect(house.levels[i].plan.rooms[own.id], same(own));
        expect(own.name, r.name);
        expect(flat.plan.wallsOf(r), hasLength(4));
      }
    });

    test('colonnes selon la forme de l’écran', () {
      expect(FlatHouse.columnsFor(house, 3000, 400), 3);
      expect(FlatHouse.columnsFor(house, 400, 3000), 1);
    });
  });

  final house = box(10, 8);

  group('contour', () {
    test('faces extérieures finies', () {
      final o = outlines(house).single;
      expect(signedArea(o), rat(80));
      expect(o.length, 4);
    });
    test('deux pièces mitoyennes ne font qu’un contour', () {
      final p = house.splitRoom(
        house.rooms.keys.single,
        Pt.of(5, '1/10'),
        Pt.of(5, '79/10'),
        newName: 'B',
        thickness: m('2/10'),
      );
      expect(p.rooms.length, 2);
      expect(signedArea(outlines(p).single), rat(80));
      expect(outlines(p).single.length, 4);
    });
    test('triangulation d’un L', () {
      final l = [
        Pt.of(0, 0), Pt.of(4, 0), Pt.of(4, 2), //
        Pt.of(2, 2), Pt.of(2, 5), Pt.of(0, 5),
      ];
      final t = triangulate(l);
      expect(t.fold(Rational.zero, (s, x) => s + signedArea(x)), rat(14));
      expect(t.every((x) => signedArea(x).signum > 0), isTrue);
    });
  });

  group('toits', () {
    test('deux versants : surface, rives et pignons', () {
      final r = roofModel(roofed(house, RoofType.gable, rise: 9))!;
      // 9/12 donne un facteur exact de 5/4.
      expect(r.spec.factor, rat('5/4'));
      expect(r.projected, rat(99));
      expect(r.area, rat('495/4'));
      expect(r.eaves, rat(22));
      expect(r.rakes, rat('45/2'));
      // Base 0,16 + 0,375; triangle 8 × 3 / 2.
      expect(r.gables, rat(2) * (rat(8) * rat('535/1000') + rat(12)));
      expect(r.soffit, rat(19));
      expect(topArea(r), closeTo(99, 1e-6));
    });
    test('quatre versants : rives partout, même surface', () {
      final r = roofModel(roofed(house, RoofType.hip))!;
      expect(r.projected, rat(99));
      expect(r.eaves, rat(40));
      expect(r.gables, Rational.zero);
      expect(topArea(r), closeTo(99, 1e-6));
      expect(r.height, closeTo(roofEdge + 4.5 * .5, 1e-9));
    });
    test('plat et un versant', () {
      final f = roofModel(roofed(house, RoofType.flat))!;
      expect(f.area, rat(99));
      final s = roofModel(roofed(house, RoofType.shed, rise: 3))!;
      expect(s.eaves, rat(11));
      expect(topArea(s), closeTo(99, 1e-6));
      final t = roofModel(roofed(house, RoofType.shed, rise: 3, turn: 1))!;
      expect(t.eaves, rat(9));
    });
    test('forme en L : projection de l’union avec débords', () {
      final l = poly([(0, 0), (10, 0), (10, 6), (5, 6), (5, 12), (0, 12)]);
      final area = signedArea(outlines(l).single);
      for (final t in RoofType.values) {
        final r = roofModel(roofed(l, t))!;
        expect(r.faces, isNotEmpty, reason: t.name);
        expect(r.footprint, area, reason: t.name);
        // Contour décalé d'un demi-mètre.
        expect(
          r.projected,
          signedArea(offsetOutward(outlines(l).single, rat('1/2'))),
          reason: t.name,
        );
      }
    });
    test('toute normale de versant monte et rien ne passe sous les murs', () {
      final l = poly([(0, 0), (10, 0), (10, 6), (5, 6), (5, 12), (0, 12)]);
      for (final t in RoofType.values) {
        for (final f in roofModel(roofed(l, t))!.faces) {
          expect(f.points.every((p) => p.z >= -1e-9), isTrue);
          expect(f.normal.length, greaterThan(0));
        }
      }
    });
    test('murs de biais : le pignon est refusé et expliqué', () {
      final p = poly([(0, 0), (8, 0), (10, 5), (4, 9), (-1, 5)]);
      final g = roofModel(roofed(p, RoofType.gable))!;
      expect(g.isEmpty, isTrue);
      expect(g.notes, isNotEmpty);
      final h = roofModel(roofed(p, RoofType.hip))!;
      expect(topArea(h), closeTo(h.projected.toDouble(), 1e-4));
    });
    test('maison tournée : le pignon suit les murs', () {
      final p = poly([(0, 0), (8, 6), (5, 10), (-3, 4)]);
      final r = roofModel(roofed(p, RoofType.gable))!;
      expect(r.faces, isNotEmpty);
      final exact = signedArea(outlines(p).single).toDouble();
      expect(r.footprint.toDouble(), closeTo(exact, .05));
    });
    test('l’étage est retranché du toit du bas', () {
      final low = roofed(house, RoofType.gable), up = box(6, 8);
      final r = roofModel(low, above: up)!;
      expect(r.footprint, rat(32));
      expect(roofModel(low, above: house), isNull);
    });
  });

  group('maison', () {
    test('hauteurs cumulées, sous-sol en dessous', () {
      final cellar = house.updateShell(
        house.shell.copyWith(role: LevelRole.basement),
      );
      final b = Building([
        ('a', 'RDC', house),
        ('b', 'Étage', house),
        ('c', 'Sous-sol', cellar),
        ('d', 'Vide', Plan.empty),
        (
          'e',
          'Autre',
          house.updateShell(house.shell.copyWith(role: LevelRole.separate)),
        ),
      ]);
      expect([for (final l in b.levels) l.id], ['c', 'a', 'b']);
      final h = rat('24/10') + rat('3048/10000');
      expect([for (final l in b.levels) l.base], [-h, Rational.zero, h]);
      expect(b.apart, ['e']);
      expect(b.below('b')!.id, 'a');
    });
    test('façade, ouvertures et pignons', () {
      final b = Building([('a', 'RDC', roofed(house, RoofType.gable))]);
      final t = shellTakeoff(b, 0);
      expect(t.facade.si, rat(36) * rat('24/10'));
      expect(t.siding.si, greaterThan(t.facade.si));
    });
    test('le plan garde son enveloppe à l’enregistrement', () {
      final p = roofed(house, RoofType.hip, turn: 1);
      final q = Plan.fromJson(p.toJson());
      expect(q.toJson(), p.toJson());
      expect(q.shell.roof!.turn, 1);
      final old = house.toJson()..['version'] = 2;
      expect(Plan.fromJson(old).shell.roof, isNull);
      expect(house.toJson().containsKey('shell'), isFalse);
    });
    test('nouvel étage : pièces ou contour, aligné', () {
      final src = house
          .addItem(newItem(itemType('stairs'), house).copyWith(at: Pt.of(3, 3)))
          .addOpening(
            wallId: house.walls.keys.first,
            kind: OpeningKind.door,
            offset: m(2),
            width: m('9/10'),
            height: m(2),
            sill: m(0),
          );
      final a = levelFrom(src, LevelCopy.rooms);
      expect(a.items, isEmpty);
      expect(a.openings, isEmpty, reason: 'porte extérieure non reprise');
      final b = levelFrom(src, LevelCopy.outline, outlineName: 'Étage');
      expect(outlines(b), outlines(src));
      expect(levelFrom(src, LevelCopy.empty).rooms, isEmpty);
    });
  });

  group('escaliers', () {
    final p = house.addItem(
      newItem(itemType('stairs'), house).copyWith(at: Pt.of(4, 4)),
    );
    test('monte à l’étage et suit sa hauteur', () {
      expect(p.items.values.single.height, p.storeyHeight);
      final q = p.updateRoom(p.rooms.keys.single, ceilingHeight: m('27/10'));
      expect(q.items.values.single.height, q.storeyHeight);
      expect(q.storeyHeight, rat('27/10') + rat('3048/10000'));
    });
    test('contremarches égales, nombre modifiable', () {
      final i = p.items.values.single, l = stairLayout(i);
      expect(l.riser * rat(l.risers), i.height);
      expect(l.riser <= targetRiser, isTrue);
      expect(l.treads, l.risers - 1);
      expect(l.run! * rat(l.treads), i.depth);
      final j = i.copyWith(steps: () => 12);
      expect(stairLayout(j).risers, 12);
      final q = p.updateItem(j);
      expect(Plan.fromJson(q.toJson()).items.values.single.steps, 12);
      expect(
        () => p.updateItem(i.copyWith(steps: () => 1)),
        throwsA(isA<EngineException>()),
      );
    });
    test('chaque modèle a une marche par hauteur, dans sa boîte', () {
      for (final t in ['stairs', 'stairs_l', 'stairs_u', 'stairs_spiral']) {
        final i = newItem(itemType(t), house), n = stairRisers(i);
        final tops = {
          for (final x in partsOf(i)) (x.z1 * n).toStringAsFixed(3),
        };
        for (var k = 1; k < n; k++) {
          expect(tops, contains('$k.000'), reason: '$t marche $k');
        }
        for (final f in itemMesh(i)) {
          expect(f.normal.length, greaterThan(0), reason: t);
        }
      }
    });
    test('la trémie retire exactement son emprise du plancher', () {
      final holes = stairWells(p);
      double area(Iterable<Face3> f) =>
          f.fold(0, (s, x) => s + x.normal.length / 2);
      final i = p.items.values.single;
      expect(
        area(floorFaces(house)) - area(floorFaces(house, holes: holes)),
        closeTo((i.width * i.depth).toDouble(), 1e-6),
      );
    });
  });

  test('tranches : chaque morceau reste entre ses planchers', () {
    var p = Plan.empty.addRectangle(
      name: 'A',
      length: Quantity.of(20, Unit.foot),
      width: Quantity.of(14, Unit.foot),
      height: Quantity.of(8, Unit.foot),
      thickness: Quantity.of(6, Unit.inch),
    );
    p = p.addAdjacent(
      wallId: p.walls.keys.elementAt(1),
      name: 'B',
      depth: Quantity.of(10, Unit.foot),
      thickness: Quantity.of(6, Unit.inch),
    );
    p = p.updateShell(
      p.shell.copyWith(roof: () => RoofSpec.standard(RoofType.hip)),
    );
    final up = levelFrom(p, LevelCopy.rooms).removeRoom(p.rooms.keys.last);
    final cave = levelFrom(p, LevelCopy.outline, role: LevelRole.basement);
    final b = Building([('g', 'G', p), ('u', 'U', up), ('c', 'C', cave)]);
    final all = houseSlices(b);
    expect([for (final s in all) s.level.id], ['c', 'g', 'u']);
    for (var i = 0; i < all.length; i++) {
      final z = [
        for (final f in all[i].shell)
          for (final v in f.points) v.z,
      ];
      if (i > 0) expect(z.every((v) => v > -1e-6), isTrue);
      if (i + 1 < all.length) {
        final top = all[i + 1].base - all[i].base;
        expect(z.every((v) => v < top + 1e-6), isTrue);
      }
    }
    // Le toit bas se pose sur les murs du rez-de-chaussée.
    final low = all[1].shell
        .where((f) => f.normal.z > .1)
        .expand((f) => f.points)
        .map((v) => v.z);
    expect(low, isNotEmpty);
    expect(low.reduce((a, b) => a < b ? a : b), greaterThan(2));
    expect(houseSlices(b, basements: false).first.level.id, 'g');
    expect(houseSlices(b, top: 1, roofs: false), hasLength(2));
  });
}
