import 'dart:math' as math;

import 'package:allure_construction/presentation/scene3d.dart';
import 'package:allure_construction/presentation/walk.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// Deux étages et un sous-sol de 24 × 16 pi, reliés par des escaliers.
Building _house(String type) {
  final base = Plan.empty.addRectangle(
    name: 'Séjour',
    length: ft(24),
    width: ft(16),
    height: ft(8),
    thickness: inch(6),
  );
  Plan stairs(Plan p, num x) =>
      p.addItem(newItem(itemType(type), p).copyWith(at: Pt.of(x, 2)));
  return Building([
    ('g', 'Rez-de-chaussée', stairs(base, 5)),
    ('e', 'Étage', levelFrom(base, LevelCopy.rooms)),
    (
      'b',
      'Sous-sol',
      stairs(levelFrom(base, LevelCopy.rooms, role: LevelRole.basement), 2),
    ),
  ]);
}

void main() {
  test('visite : on n’entre jamais la tête dans une armoire', () {
    final empty = Plan.empty.addRectangle(
      name: 'Cuisine',
      length: ft(16),
      width: ft(13),
      height: ft(8),
      thickness: inch(6),
    );
    final free = enterRoom(empty, empty.rooms.values.first);
    final tall = itemType('bookcase');
    // Une bibliothèque posée là où la visite commençait.
    final p = empty.addItem(
      newItem(
        tall,
        empty,
      ).copyWith(at: Pt(fromDouble(free.target.x), fromDouble(free.target.y))),
    );
    final f = ItemFrame(p.items.values.single);
    final start = enterRoom(p, p.rooms.values.first);
    expect(f.contains(start.target.x, start.target.y, .2), isFalse);
    expect(
      p.roomAt(Pt(fromDouble(start.target.x), fromDouble(start.target.y))),
      isNotNull,
    );
    // En marchant droit dessus, on s'arrête devant.
    final dx = f.x - start.target.x, dy = f.y - start.target.y;
    var c = start.copyWith(yaw: math.atan2(-dx, dy));
    for (var k = 0; k < 80; k++) {
      c = walkStep(p, c, .1);
    }
    expect(f.contains(c.target.x, c.target.y), isFalse);
    expect((c.target - start.target).length, greaterThan(.2));
  });

  for (final type in ['stairs', 'stairs_l', 'stairs_u', 'stairs_spiral']) {
    test('visite : $type mène à l’étage et au sous-sol', () {
      final b = _house(type), walk = HouseWalk(b);
      final ground = b.levels[1];
      final start = enterRoom(ground.plan, ground.plan.rooms.values.first);
      expect(walk.levelOf(start), 1);
      final routes = walk.routes(start);
      expect(routes.map((r) => (r.to.name, r.up)), [
        ('Étage', true),
        ('Sous-sol', false),
      ]);
      for (final r in routes) {
        final g = Glide(start, r.points);
        var c = start, last = start.target.z;
        for (var t = 0.0; t < g.duration; t += .016) {
          c = g.at(t, .016, c);
          // Jamais de saut en hauteur.
          expect((c.target.z - last).abs(), lessThan(.12));
          last = c.target.z;
        }
        c = g.at(g.duration, .016, c);
        expect(b.levels[walk.levelOf(c)].name, r.to.name);
        expect(
          c.target.z,
          closeTo(r.to.base.toDouble() + Camera3.eyeHeight, 1e-6),
        );
      }
    });
  }

  test('visite : marcher tout droit monte les marches et sort en haut', () {
    final b = _house('stairs'), walk = HouseWalk(b);
    final r = walk
        .routes(
          Camera3(target: const V3(4, 4, Camera3.eyeHeight), walking: true),
        )
        .first;
    final d = r.points.last - r.points.first;
    var c = Camera3(
      target: r.points.first,
      yaw: math.atan2(-d.x, d.y),
      walking: true,
    );
    final heights = <double>[c.target.z];
    for (var i = 0; i < 14; i++) {
      c = walk.step(c, .5);
      heights.add(c.target.z);
    }
    for (var i = 1; i < heights.length; i++) {
      expect(heights[i], greaterThanOrEqualTo(heights[i - 1] - 1e-9));
    }
    expect(b.levels[walk.levelOf(c)].name, 'Étage');
    // Demi-tour : on redescend par le même chemin.
    c = c.copyWith(target: r.points.last, yaw: c.yaw + math.pi);
    for (var i = 0; i < 14; i++) {
      c = walk.step(c, .5);
    }
    expect(b.levels[walk.levelOf(c)].name, 'Rez-de-chaussée');
  });

  test('visite : on ne tombe pas dans la trémie par le côté', () {
    final b = _house('stairs'), walk = HouseWalk(b);
    final up = b.levels[2], well = b.wells(2).single;
    final cx = well.fold(0.0, (s, p) => s + p.$1) / 4;
    final cy = well.fold(0.0, (s, p) => s + p.$2) / 4;
    final f = ItemFrame(b.levels[1].plan.items.values.single);
    // Depuis le côté, à mi-longueur de la volée.
    var c = Camera3(
      target: V3(
        cx + f.c * (f.w / 2 + .5),
        cy + f.s * (f.w / 2 + .5),
        up.base.toDouble() + Camera3.eyeHeight,
      ),
      yaw: math.atan2(f.c, -f.s),
      walking: true,
    );
    for (var i = 0; i < 6; i++) {
      c = walk.step(c, .5);
    }
    expect(walk.levelOf(c), 2);
    expect(c.target.z, closeTo(up.base.toDouble() + Camera3.eyeHeight, 1e-6));
  });
}
