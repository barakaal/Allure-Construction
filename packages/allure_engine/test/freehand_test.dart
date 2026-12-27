import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

final _thick = Quantity.of('9/2', Unit.inch);
final _high = Quantity.of(8, Unit.foot);
final _step = Quantity.of(3, Unit.inch).si;

/// Trait tremblé passant par [p], en mètres, comme un doigt.
List<Pt> ink(List<(num, num)> p, {double shake = .05, int seed = 3}) {
  final rng = math.Random(seed), out = <Pt>[];
  for (var i = 0; i + 1 < p.length; i++) {
    final (ax, ay) = p[i];
    final (bx, by) = p[i + 1];
    for (var k = 0; k < 24; k++) {
      final t = k / 24;
      out.add(
        Pt(
          fromDouble(ax + (bx - ax) * t + (rng.nextDouble() - .5) * 2 * shake),
          fromDouble(ay + (by - ay) * t + (rng.nextDouble() - .5) * 2 * shake),
        ),
      );
    }
  }
  return out..add(Pt(fromDouble(p.last.$1 + 0.0), fromDouble(p.last.$2 + 0.0)));
}

InkDraft? read(Plan p, List<Pt> s, {String? wall, String reach = '1/5'}) =>
    readInk(
      p,
      s,
      thickness: _thick.si,
      step: _step,
      reach: rat(reach),
      wallId: wall,
    );

Plan draw(Plan p, List<Pt> s, {String? wall}) => applyInk(
  p,
  read(p, s, wall: wall)!,
  name: 'x',
  height: _high,
  thickness: _thick,
);

double area(Plan p, Room r) =>
    signedArea(p.interior(r).points).toDouble().abs();

/// Pièce de 5 × 4 m entre axes, coin à l'origine.
final base = Plan.empty.addPolygon(
  name: 'Salon',
  axis: [Pt.of(0, 0), Pt.of(5, 0), Pt.of(5, 4), Pt.of(0, 4)],
  height: _high,
  thickness: _thick,
);
String wallAt(Plan p, num x, num y) =>
    nearestWall(p, Pt(fromDouble(x + 0.0), fromDouble(y + 0.0)))!.wallId;

void main() {
  test('un rectangle tremblé devient une pièce d’équerre, cotes rondes', () {
    for (var seed = 0; seed < 12; seed++) {
      final s = ink([
        (0, 0),
        (4.1, .1),
        (4, 3.1),
        (-.1, 3),
        (.05, .15),
      ], seed: seed);
      final d = read(Plan.empty, s)!;
      expect(d.kind, InkKind.room);
      expect(d.points, hasLength(4));
      final p = draw(Plan.empty, s), r = p.rooms.values.single;
      final f = p.interior(r);
      for (final e in f.faces) {
        final v = e.to - e.from;
        expect(v.x == Rational.zero || v.y == Rational.zero, isTrue);
        expect((v.norm / _step).isInteger, isTrue);
      }
      expect(area(p, r), closeTo(12, 1.4));
    }
  });

  test('le même trait donne toujours le même plan', () {
    final s = ink([(0, 0), (4, 0), (4, 3), (0, 3), (0, .2)]);
    expect(read(Plan.empty, s)!.points, read(Plan.empty, s)!.points);
  });

  test('un rond devient un rectangle, un L garde ses six murs', () {
    final round = [
      for (var k = 0; k <= 60; k++)
        Pt(
          fromDouble(2 * math.cos(k * math.pi / 30)),
          fromDouble(1.6 * math.sin(k * math.pi / 30)),
        ),
    ];
    expect(read(Plan.empty, round)!.points, hasLength(4));
    final l = ink([(0, 0), (6, 0), (6, 2.5), (3, 2.5), (3, 5), (0, 5), (0, 0)]);
    final p = draw(Plan.empty, l);
    expect(p.interior(p.rooms.values.single).faces, hasLength(6));
  });

  test('un pan coupé franc reste en biais', () {
    final s = ink([(0, 0), (6, 0), (6, 3), (4, 5), (0, 5), (0, 0)]);
    final d = read(Plan.empty, s)!;
    expect(d.points, hasLength(5));
  });

  test('une boucle qui dépasse en se fermant est nettoyée', () {
    final s = ink([(-.4, 0), (4, 0), (4, 3), (0, 3), (0, -.5)]);
    final d = read(Plan.empty, s)!;
    expect((d.kind, d.points.length), (InkKind.room, 4));
  });

  test(
    'trois côtés d’un trait : pièce fermée d’équerre; en suite : on attend',
    () {
      final s = ink([(0, 0), (4, 0), (4, 2.6), (.1, 2.6)]);
      expect(
        (read(Plan.empty, s)!.kind, read(Plan.empty, s)!.points.length),
        (InkKind.room, 4),
      );
      final d = readInk(
        Plan.empty,
        s,
        thickness: _thick.si,
        step: _step,
        reach: rat('1/5'),
        chained: true,
      )!;
      expect((d.kind, d.points.length), (InkKind.open, 4));
      expect(d.points.first.x, d.points.last.x);
    },
  );

  test('trait trop court : rien', () {
    expect(read(Plan.empty, ink([(0, 0), (.1, 0)], shake: 0)), isNull);
  });

  test('trait en U contre un mur : pièce accolée, mur partagé', () {
    // Le premier bout s'arrête avant le mur, l'autre le dépasse.
    final s = ink([(5.15, .8), (8, .8), (8.1, 3.2), (4.8, 3.1)]);
    final p = draw(base, s);
    expect(p.rooms, hasLength(2));
    final shared = p.walls.values.where((w) => p.roomsOf(w.id).length == 2);
    expect(shared, hasLength(1));
    expect(p.wallLength(shared.single).toDouble(), closeTo(2.35, .15));
  });

  test('trait autour d’un coin : la pièce suit les deux murs', () {
    final s = ink([(5.1, 2), (7, 2), (7, 6), (2, 6), (2, 4.1)]);
    final p = draw(base, s);
    expect(p.rooms, hasLength(2));
    expect(
      p.walls.values.where((w) => p.roomsOf(w.id).length == 2),
      hasLength(2),
    );
  });

  test('trait droit dans une pièce : cloison jusqu’aux murs', () {
    final p = draw(base, ink([(2.4, .5), (2.5, 3.6)]));
    expect(p.rooms, hasLength(2));
    final sum = p.rooms.values.fold(0.0, (s, r) => s + area(p, r));
    expect(sum, lessThan(area(base, base.rooms.values.single)));
  });

  test('trait en L dans une pièce : cloison coudée', () {
    final s = ink([(3, .2), (3, 2), (4.9, 2)]);
    expect(read(base, s)!.kind, InkKind.partition);
    final p = draw(base, s);
    expect(p.rooms, hasLength(2));
    final (a, b) = (p.rooms.values.first, p.rooms.values.last);
    expect({p.interior(a).points.length, p.interior(b).points.length}, {4, 6});
    expect(Plan.fromJson(p.toJson()).toJson(), p.toJson());
  });

  test('rectangle dessiné dans un coin : placard', () {
    final s = ink([(3, .1), (4.9, .1), (4.9, 2), (3, 2), (3, .2)]);
    final p = draw(base, s);
    expect(p.rooms, hasLength(2));
  });

  test('un mur seul attend la suite', () {
    final d = read(Plan.empty, ink([(0, 0), (4, .1)]))!;
    expect((d.kind, d.points.length), (InkKind.open, 2));
    expect(
      () =>
          applyInk(Plan.empty, d, name: 'x', height: _high, thickness: _thick),
      throwsA(isA<EngineException>()),
    );
  });

  group('sur le mur choisi', () {
    final wall = wallAt(base, 5, 2);
    test('un trait qui s’éloigne tire une pièce sur tout le mur', () {
      final p = draw(base, ink([(5, 2), (8, 2.1)]), wall: wall);
      expect(p.rooms, hasLength(2));
      expect(p.roomsOf(wall), hasLength(2));
      expect(p.wallLength(p.walls[wall]!), rat(4));
    });

    test('un rectangle proche s’y appuie', () {
      final s = ink([(5.6, .9), (8, .9), (8, 3), (5.6, 3), (5.6, .9)]);
      final p = draw(base, s, wall: wall);
      expect(p.rooms, hasLength(2));
      expect(
        p.walls.values.where((w) => p.roomsOf(w.id).length == 2),
        hasLength(1),
      );
    });

    test('une pièce modèle s’y accole, ou dit pourquoi non', () {
      Plan kit(Plan p) => attachKitRoom(
        p,
        roomKit('bathroom'),
        name: 'x',
        thickness: _thick,
        wallId: wall,
      );
      final p = kit(base);
      final shared = p.walls.values.where((w) => p.roomsOf(w.id).length == 2);
      expect(shared, isNotEmpty);
      for (final w in shared) {
        expect({p.start(w).x, p.end(w).x}, {rat(5)});
      }
      final glazed = addOpeningAt(
        base,
        openingStyles.firstWhere((s) => s.id == 'picture'),
        wall,
        rat(2),
        step: rat('1/40'),
      );
      expect(() => kit(glazed), throwsA(isA<EngineException>()));
    });

    test('mur en biais : la pièce suit sa direction', () {
      final tilted = Plan.empty.addPolygon(
        name: 'a',
        axis: [Pt.of(0, 0), Pt.of(4, 1), Pt.of(3, 5), Pt.of(-1, 4)],
        height: _high,
        thickness: _thick,
      );
      final id = wallAt(tilted, 3.5, 3);
      final p = draw(tilted, ink([(3.6, 3), (6, 3.6)]), wall: id);
      expect(p.rooms, hasLength(2));
      expect(p.roomsOf(id), hasLength(2));
      expect(p.interior(p.rooms.values.last).points, hasLength(4));
    });
  });
}
