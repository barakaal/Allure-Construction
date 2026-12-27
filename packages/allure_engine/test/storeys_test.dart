import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'building_test.dart' show box, roofed;

Building _house(List<Plan> plans) =>
    Building([for (final (i, p) in plans.indexed) ('e$i', 'Étage $i', p)]);

/// Milieu de [f] dans la colonne x0..x1, y0..y1, bords exclus.
bool _within(Face3 f, double x0, double y0, double x1, double y1) {
  final n = f.points.length;
  final x = f.points.fold(0.0, (s, p) => s + p.x) / n;
  final y = f.points.fold(0.0, (s, p) => s + p.y) / n;
  return x > x0 + .01 && x < x1 - .01 && y > y0 + .01 && y < y1 - .01;
}

void main() {
  for (final type in [RoofType.gable, RoofType.hip]) {
    test('toit ${type.name} du bas : rien n’entre dans l’étage', () {
      final b = _house([
        roofed(box(10, 8), type),
        roofed(box(5, 4, x: 2, y: 2), type),
      ]);
      final r = b.roof(0)!;
      expect(r.faces, isNotEmpty);
      expect(r.faces.where((f) => _within(f, 2, 2, 7, 6)), isEmpty);
      // Le même toit seul couvre plus.
      final alone = _house([roofed(box(10, 8), type)]).roof(0)!;
      expect(r.projected < alone.projected, isTrue);
      expect(alone.projected - r.projected >= rat(20), isTrue);
    });
  }

  test('un troisième étage plus large coupe aussi le toit du premier', () {
    final b = _house([
      roofed(box(10, 8), RoofType.gable, rise: 12),
      box(4, 4, x: 3, y: 2),
      roofed(box(8, 7, x: 1, y: '1/2'), RoofType.hip),
    ]);
    final floor = (b.levels[2].base - b.levels[0].plan.ceiling).toDouble();
    for (final f in b.roof(0)!.faces) {
      if (!_within(f, 1, .5, 9, 7.5)) continue;
      expect(f.points.every((p) => p.z <= floor + 1e-6), isTrue);
    }
  });

  test('le dessous d’un étage en porte-à-faux est fermé, sauf la trémie', () {
    final p = box(6, 6);
    double plate(List<Face3> faces) {
      var s = 0.0;
      for (final f in faces) {
        if (f.normal.z < -1e-9) s -= f.normal.z / 2;
      }
      return s;
    }

    expect(plate(floorBand(p, rat('3/10'))), closeTo(36, 1e-6));
    final well = [(2.0, 2.0), (3.0, 2.0), (3.0, 4.0), (2.0, 4.0)];
    expect(plate(floorBand(p, rat('3/10'), wells: [well])), closeTo(34, 1e-6));
    expect(
      plate(floorBand(p, rat('3/10'), under: box(4, 6))),
      closeTo(12, 1e-6),
    );
  });

  test('les faces noyées dans les murs forment des suites à part', () {
    final mesh = RealMesh.of(RealScene.of(box(5, 4)));
    expect(mesh.ranges.where((r) => r.inner), isNotEmpty);
    expect(mesh.ranges.where((r) => r.inner && r.glass), isEmpty);
    expect(mesh.ranges.fold(0, (s, r) => s + r.count), mesh.index.length);
  });
}
