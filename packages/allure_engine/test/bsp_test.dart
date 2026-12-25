import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'plan_test.dart' show door, rect, window;

/// Profondeur le long de [eye] de la face [f] sur la droite passant par [p],
/// ou `null` si la droite manque la face (ou frôle son bord).
double? _hit(Face3 f, V3 p, V3 eye) {
  final n = f.normal, d = n.dot(eye);
  if (d <= 1e-9) return null;
  final t = n.dot(f.points.first - p) / d;
  final q = V3(p.x + eye.x * t, p.y + eye.y * t, p.z + eye.z * t);
  for (var i = 0; i < f.points.length; i++) {
    final a = f.points[i], b = f.points[(i + 1) % f.points.length];
    final e = b - a, k = math.sqrt(n.dot(n) * e.dot(e));
    if (k > 0 && e.cross(q - a).dot(n) / k < 1e-4) return null;
  }
  return t;
}

void main() {
  var plan = rect();
  final [south, east, ...] = plan.walls.keys.toList();
  plan = window(door(plan, south), east);
  final p = Params.validate(framingCommonParams, {});
  final meshes = {
    'finition': finishMesh(plan),
    'structure': structureModel(plan, p, layers: {StructureLayer.walls}).faces,
  };

  for (final MapEntry(key: name, value: mesh) in meshes.entries) {
    test('$name : la dernière face peinte est toujours la plus proche', () {
      final solids = mesh.where((f) => f.kind != FaceKind.floor).toList();
      final tree = BspTree(solids);
      final random = math.Random(7);
      var hits = 0;
      for (var view = 0; view < 24; view++) {
        final yaw = random.nextDouble() * 2 * math.pi;
        final pitch = 0.1 + random.nextDouble() * 1.4;
        final eye = V3(
          math.sin(yaw) * math.cos(pitch),
          -math.cos(yaw) * math.cos(pitch),
          math.sin(pitch),
        );
        final order = tree.backToFront(eye);
        for (var ray = 0; ray < 40; ray++) {
          final q = V3(
            random.nextDouble() * 5 - 1,
            random.nextDouble() * 5 - 1,
            random.nextDouble() * 2.5,
          );
          double? painted, nearest;
          for (final f in order) {
            painted = _hit(f, q, eye) ?? painted;
          }
          for (final f in solids) {
            final t = _hit(f, q, eye);
            if (t != null && (nearest == null || t > nearest)) nearest = t;
          }
          if (painted == null || nearest == null) continue;
          hits++;
          expect(painted, closeTo(nearest, 2e-3));
        }
      }
      expect(hits, greaterThan(200));
    });
  }

  test('faces mobiles insérées sans reconstruire, œil rapproché', () {
    final solids = finishMesh(plan)
        .where((f) => f.kind != FaceKind.floor)
        .toList();
    final moving = itemMesh(
      newItem(itemType('desk')).copyWith(id: 'i', at: Pt.of('1.4', '1.6')),
    ).toList();
    final tree = BspTree(solids), all = [...solids, ...moving];
    final random = math.Random(3);
    var hits = 0, seen = 0;
    for (var view = 0; view < 30; view++) {
      final eye = V3(
        random.nextDouble() * 8 - 2,
        random.nextDouble() * 8 - 2,
        random.nextDouble() * 5 + .5,
      );
      final order = tree.fromEye(eye, extra: moving);
      for (var ray = 0; ray < 60; ray++) {
        final q = V3(
          random.nextDouble() * 2.5 + .3,
          random.nextDouble() * 3 + .3,
          random.nextDouble(),
        );
        // Droite de l'œil vers q : t croît vers l'œil.
        final back = eye - q;
        double? painted, nearest;
        Face3? top;
        for (final f in order) {
          final t = _hit(f, q, back);
          if (t != null && t < .999) (painted, top) = (t, f);
        }
        for (final f in all) {
          final t = _hit(f, q, back);
          if (t != null && t < .999 && (nearest == null || t > nearest)) {
            nearest = t;
          }
        }
        if (painted == null || nearest == null) continue;
        hits++;
        if (top!.ref == 'i') seen++;
        expect(painted, closeTo(nearest, 2e-3));
      }
    }
    expect(hits, greaterThan(200));
    expect(seen, greaterThan(20));
  });

  test('maillage vide', () {
    expect(BspTree(const []).backToFront(const V3(0, 0, 1)), isEmpty);
  });
}
