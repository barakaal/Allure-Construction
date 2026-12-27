import 'package:allure_engine/allure_engine.dart';

/// Temps des calculs sur une grande maison, pour docs/PERFORMANCE-BUDGET.md.
/// `dart run tool/bench.dart` : les temps dépendent de la machine.
void main() {
  Quantity ft(Object v) => Quantity.of(v, Unit.foot);
  final kits = ['living', 'bedroom', 'bathroom', 'kitchen'];
  var plan = Plan.empty;
  for (var i = 0; i < 24; i++) {
    plan = plan.addRectangle(
      name: 'P$i',
      length: ft(14),
      width: ft(12),
      height: ft(8),
      thickness: Quantity.of('9/2', Unit.inch),
      origin: Pt(rat(i % 6 * 6), rat(i ~/ 6 * 5)),
    );
    final id = plan.rooms.keys.last;
    if (roomKits.any((k) => k.id == kits[i % 4])) {
      plan = furnishRoom(plan, id, roomKit(kits[i % 4]));
    }
  }
  print('${plan.rooms.length} pièces, ${plan.items.length} objets');
  void time(String name, void Function() f) {
    f();
    final t = [
      for (var i = 0; i < 7; i++)
        () {
          final w = Stopwatch()..start();
          f();
          return w.elapsedMicroseconds / 1000;
        }(),
    ]..sort();
    print('| $name | ${t[3].toStringAsFixed(1)} |');
  }

  final json = plan.toJson(), wall = plan.walls.values.first;
  time('Surfaces de toutes les pièces', () {
    for (final r in plan.rooms.values) {
      RoomTakeoff.of(plan, r);
    }
  });
  time('Déplacer un nœud et recalculer', () {
    final p = plan.moveNode(
      wall.a,
      plan.nodes[wall.a]! + Pt(rat('0.01'), rat(0)),
    );
    for (final r in p.rooms.values) {
      RoomTakeoff.of(p, r);
    }
  });
  time('Volume 3D', () => finishMesh(plan));
  time('Ossature complète', () {
    structureModel(
      plan,
      Params.validate(framingCommonParams, {}),
      layers: StructureLayer.values.toSet(),
    );
  });
  time('Contrôle 2D/3D', () => checkDimensions(plan));
  time('Constats d’une ambiance', () {
    moodIdea(plan, decorMoods.first, plan.rooms.keys);
  });
  time('Cinq ambiances', () {
    for (final m in decorMoods) {
      moodIdea(plan, m, plan.rooms.keys).applyTo(plan);
    }
  });
  time('Lire le plan enregistré', () => Plan.fromJson(json));
}
