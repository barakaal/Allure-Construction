import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch;
import 'plan_test.dart' show door, rect, wallT, window;

void main() {
  final wood = Params.validate(framingCommonParams, {});
  List<DimensionCheck> check(Plan p) => checkDimensions(
    p,
    structure: structureModel(p, wood, layers: {StructureLayer.walls}).faces,
  );
  void same(Plan p) {
    final all = check(p);
    expect(all, isNotEmpty);
    for (final c in all) {
      expect(c.ok, isTrue, reason: '${c.what.fr} ${c.of} ${c.plan} ${c.drawn}');
    }
  }

  var base = rect();
  final [south, east, ...] = base.walls.keys.toList();
  base = window(door(base, south), east);

  test('pièce avec porte et fenêtre : toutes les cotes', () {
    same(base);
    final kinds = {for (final c in check(base)) c.what.en};
    expect(kinds, hasLength(11));
  });
  test('mur partagé, mur aligné et épaisseurs différentes', () {
    final p = base.addAdjacent(
      wallId: base.walls.keys.elementAt(2),
      name: 'B',
      depth: ft(9),
      length: ft('13/2'),
      thickness: inch('13/2'),
    );
    expect(p.rooms, hasLength(2));
    same(p);
  });
  test('forme en L, murs en biais, ouverture jusqu’au plafond', () {
    same(
      Plan.empty.addPolygon(
        name: 'L',
        axis: [
          for (final (x, y) in const [
            (0, 0), (20, 0), (20, 10), (12, 10), (12, 18), (0, 18), //
          ])
            Pt(ft(x).si, ft(y).si),
        ],
        height: ft(9),
        thickness: wallT,
      ),
    );
    var p = Plan.empty.addPolygon(
      name: 'Biais',
      axis: [
        for (final (x, y) in const [(0, 0), (16, 0), (16, 7), (9, 13), (0, 13)])
          Pt(ft(x).si, ft(y).si),
      ],
      height: ft(8),
      thickness: wallT,
    );
    final slant = p.walls.keys.elementAt(2);
    p = p.addOpening(
      wallId: slant,
      kind: OpeningKind.window,
      offset: ft(3),
      width: ft(2),
      height: ft(2),
      sill: ft(4),
    );
    p = p.addOpening(
      wallId: p.walls.keys.first,
      kind: OpeningKind.passage,
      offset: ft(4),
      width: ft(5),
      height: ft(8),
      sill: ft(0),
    );
    for (final c in checkDimensions(p)) {
      expect(c.ok, isTrue, reason: '${c.what.fr} ${c.plan} ${c.drawn}');
    }
  });
  test('modifier le plan 2D : la 3D suit au même écart nul', () {
    final o = base.openings.values.last;
    same(
      base.updateOpening(
        o.copyWith(width: ft('17/4').si, height: ft('11/3').si),
      ),
    );
  });
  test('un écart d’un millimètre est vu', () {
    final mesh = finishMesh(base);
    final off = [
      for (final f in mesh)
        f.ref == south && f.kind == FaceKind.wall
            ? f.withPoints([
                for (final v in f.points)
                  V3(v.x, v.y, v.z > 2.4 ? v.z + .001 : v.z),
              ])
            : f,
    ];
    final bad = checkDimensions(base, mesh: off).where((c) => !c.ok);
    expect(bad.map((c) => c.of).toSet(), {south});
    final gone = checkDimensions(
      base,
      mesh: [
        for (final f in mesh)
          if (f.ref != east) f,
      ],
    ).where((c) => !c.ok);
    expect(gone, isNotEmpty);
  });
}
