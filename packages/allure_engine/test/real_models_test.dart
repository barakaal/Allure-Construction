import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

/// Objet seul, posé à l'origine, sans le terrain : boîte et triangles.
(List<double>, int) shape(String id) {
  final item = newItem(itemType(id)).copyWith(elevation: Rational.zero);
  final s = RealScene.of(Plan.empty.addItem(item), closed: true);
  final box = [1e9, 1e9, 1e9, -1e9, -1e9, -1e9];
  var count = 0;
  for (var i = 0; i < s.triangles; i++) {
    if (s.surfaces[s.mats[i]].matter == Matter.grass) continue;
    count++;
    for (var c = 0; c < 3; c++) {
      for (var a = 0; a < 3; a++) {
        final v = s.tri[i * 9 + a] + (c == 0 ? 0 : s.tri[i * 9 + c * 3 + a]);
        expect(v.isFinite, isTrue, reason: id);
        box[a] = math.min(box[a], v);
        box[a + 3] = math.max(box[a + 3], v);
      }
    }
  }
  return (box, count);
}

Plan flat() {
  final th = Quantity.of('9/2', Unit.inch);
  var p = addKitRoom(
    Plan.empty,
    roomKit('living'),
    name: 'Salon',
    origin: Pt.of(0, 0),
    thickness: th,
  );
  p = attachKitRoom(p, roomKit('kitchen'), name: 'Cuisine', thickness: th);
  return attachKitRoom(p, roomKit('bathroom'), name: 'Bain', thickness: th);
}

void main() {
  test('un objet sculpté garde les dimensions du catalogue', () {
    expect(RealScene.sculpted.length, greaterThan(40));
    for (final id in RealScene.sculpted) {
      final t = itemType(id);
      final w = t.width.si.toDouble(), d = t.depth.si.toDouble();
      final h = t.height.si.toDouble();
      final (b, count) = shape(id);
      expect(count, inInclusiveRange(100, 26000), reason: '$id : triangles');
      // Un drap, une feuille ou une poignée débordent à peine.
      const slack = .06;
      expect(b[0], greaterThan(-w / 2 - slack), reason: '$id : gauche');
      expect(b[3], lessThan(w / 2 + slack), reason: '$id : droite');
      expect(b[1], greaterThan(-d / 2 - slack), reason: '$id : avant');
      expect(b[4], lessThan(d / 2 + slack), reason: '$id : arrière');
      expect(b[2], greaterThan(-.01), reason: '$id : bas');
      // Le robinet dépasse du meuble qui le porte.
      final tap = const {
        'bathtub',
        'pedestal_sink',
        'vanity',
        'vanity_double',
        'sink_cabinet', //
      }.contains(id);
      expect(b[5], lessThan(h + (tap ? .4 : slack)), reason: '$id : haut');
      expect(b[3] - b[0], greaterThan(w * .55), reason: '$id : largeur');
      expect(b[5] - b[2], greaterThan(h * .75), reason: '$id : hauteur');
    }
  });

  test('deux rendus du même objet sont identiques', () {
    final a = shape('plant'), b = shape('plant');
    expect(a.$1, b.$1);
    expect(a.$2, b.$2);
  });

  test('aucune mesure de lumière visible ne tombe dans un mur', () {
    final plan = flat();
    final s = RealScene.of(plan, closed: true), m = RealMesh.of(s);
    // Un luminaire couvre bel et bien le plafond qui le porte.
    final lights = [
      for (final i in plan.items.values)
        if (itemType(i.type).mount == Mount.ceiling)
          (i.at.x.toDouble(), i.at.y.toDouble()),
    ];
    final t = Tracer(
      s,
      const TraceView(V3(0, 0, 1), V3(1, 0, 0), V3(0, 0, 1), V3(0, 1, 0), 1),
      1,
      1,
    );
    final lost = <String>[];
    var seen = 0;
    for (var i = m.first; i < m.cellCount; i++) {
      final c = i * 6;
      // Le haut des murs et le plafond, là où aucun meuble ne touche.
      final chart = m.map.charts[m.map.owner[m.spot[i - m.first]]];
      if (m.rooms[i] < 0 || m.cells[c + 2] < 2.3 || chart.room < 0) continue;
      if (lights.any(
        (p) =>
            (p.$1 - m.cells[c]).abs() < .4 &&
            (p.$2 - m.cells[c + 1]).abs() < .4,
      )) {
        continue;
      }
      seen++;
      t.gather(
        V3(m.cells[c], m.cells[c + 1], m.cells[c + 2]),
        V3(m.cells[c + 3], m.cells[c + 4], m.cells[c + 5]),
        8,
        i * 8,
      );
      if (t.buried > .4) {
        lost.add(
          [for (var a = 0; a < 6; a++) m.cells[c + a].toStringAsFixed(2)]
              .join(' '),
        );
      }
    }
    expect(seen, greaterThan(300));
    expect(lost, isEmpty);
  });
}
