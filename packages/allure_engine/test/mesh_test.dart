import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch;
import 'plan_test.dart' show door, rect, wallT, window;

double volume(Iterable<Face3> faces) => faces.fold(0.0, (s, f) {
  var v = 0.0;
  for (var i = 1; i + 1 < f.points.length; i++) {
    v += f.points[0].dot(f.points[i].cross(f.points[i + 1])) / 6;
  }
  return s + v;
});

double polygonArea(Face3 f) {
  var s = const V3(0, 0, 0);
  for (var i = 1; i + 1 < f.points.length; i++) {
    s = s + (f.points[i] - f.points[0]).cross(f.points[i + 1] - f.points[0]);
  }
  return s.length / 2;
}

void main() {
  var plan = rect();
  final [south, east, ...] = plan.walls.keys.toList();
  plan = window(door(plan, south), east);

  test('finition : dimensions identiques au plan 2D', () {
    final mesh = finishMesh(plan);
    final floor = mesh.singleWhere((f) => f.kind == FaceKind.floor);
    final xs = floor.points.map((p) => p.x).toList()..sort();
    expect(xs.last - xs.first, closeTo(ft(10).si.toDouble(), 1e-12));
    expect(floor.normal.z, greaterThan(0));
    final walls = mesh.where(
      (f) => f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge,
    );
    final z = walls.expand((f) => f.points).map((p) => p.z).toList()..sort();
    expect(z.first, 0);
    expect(z.last, closeTo(ft(8).si.toDouble(), 1e-12));
  });

  test('volume des murs = axes × épaisseur × hauteur − ouvertures + coins', () {
    final t = wallT.si.toDouble(), h = ft(8).si.toDouble();
    final mesh = finishMesh(plan)
        .where((f) => f.kind == FaceKind.wall || f.kind == FaceKind.wallEdge);
    final axis = plan.walls.values.fold(
      0.0,
      (s, w) => s + plan.wallLength(w).toDouble(),
    );
    final holes =
        plan.openings.values.fold(0.0, (s, o) => s + o.area.toDouble()) * t;
    // Chaque mur est prolongé d'une demi-épaisseur à ses deux bouts.
    expect(volume(mesh), closeTo((axis + 4 * t) * t * h - holes, 1e-9));
  });

  group('structure', () {
    final p = Params.validate(framingCommonParams, {});
    final model = structureModel(plan, p, layers: {StructureLayer.walls});
    double z(Iterable<Face3> f, double Function(double, double) pick) =>
        f.expand((x) => x.points).map((v) => v.z).reduce(pick);

    test('linteau visible au-dessus de chaque ouverture, sous la sablière', () {
      expect(model.count(MemberKind.header), 2 * 2);
      for (final o in plan.openings.values) {
        final h = model.faces.where(
          (f) => f.member == MemberKind.header && f.host == o.wallId,
        );
        expect(z(h, math.min), closeTo(o.top.toDouble(), 1e-9));
        expect(z(h, math.max), greaterThan(o.top.toDouble() + .1));
        expect(
          z(h, math.max),
          lessThanOrEqualTo((ft(8) - inch(3)).si.toDouble() + 1e-9),
        );
      }
    });

    test('aux coins, les pièces de bois ne se pénètrent pas', () {
      final boxes = <(MemberKind, List<double>)>[];
      for (var i = 0; i < model.faces.length; i += 6) {
        final v = model.faces.skip(i).take(6).expand((f) => f.points).toList();
        double lo(double Function(V3) k) => v.map(k).reduce(math.min);
        double hi(double Function(V3) k) => v.map(k).reduce(math.max);
        if (model.faces[i].kind != FaceKind.member) fail('plancher inattendu');
        boxes.add((
          model.faces[i].member!,
          [
            lo((p) => p.x), hi((p) => p.x), //
            lo((p) => p.y), hi((p) => p.y), //
            lo((p) => p.z), hi((p) => p.z),
          ],
        ));
      }
      const e = 1e-6;
      for (var i = 0; i < boxes.length; i++) {
        for (var j = i + 1; j < boxes.length; j++) {
          final (a, b) = (boxes[i].$2, boxes[j].$2);
          final hit =
              a[0] < b[1] - e &&
              b[0] < a[1] - e && //
              a[2] < b[3] - e &&
              b[2] < a[3] - e && //
              a[4] < b[5] - e &&
              b[4] < a[5] - e;
          expect(hit, isFalse, reason: '${boxes[i]} / ${boxes[j]}');
        }
      }
    });

    test('coins : montants de jonction et sablière qui chevauche', () {
      expect(model.count(MemberKind.extra), 4);
      final (a, b) = (
        plan.walls.values.first,
        model.faces.where((f) => f.member == MemberKind.topPlate),
      );
      expect(plan.wallLength(a), isNotNull);
      final lengths = {
        for (final p in model.parts.values)
          if (p.kind == MemberKind.topPlate) p.length!.si,
      };
      expect(lengths.length, greaterThan(2), reason: 'deux lits décalés');
      expect(b, isNotEmpty);
    });

    test('refend : murs alignés montés d’un seul tenant', () {
      final two = rect().addAdjacent(
        wallId: east,
        name: 'B',
        depth: ft(8),
        thickness: wallT,
      );
      final m = structureModel(two, p);
      final bottoms = [
        for (final x in m.parts.values)
          if (x.kind == MemberKind.bottomPlate) x.length!.toDouble2(),
      ]..sort();
      // Sud et nord filent sur les deux pièces.
      expect(bottoms.length, 5);
      expect(bottoms[3], greaterThan(ft(18).si.toDouble()));
      expect(m.count(MemberKind.nail), greaterThan(0));
      // Bois sur bois : aucune pièce de métal hors de la fondation.
      expect(m.count(MemberKind.anchor), greaterThan(0));
      final up = structureModel(two, p, onFoundation: false);
      expect(up.count(MemberKind.anchor), 0);
      expect(up.count(MemberKind.nail), greaterThan(m.count(MemberKind.nail)));
      expect(m.warnings, isEmpty);
    });

    test('couches facultatives', () {
      final all = structureModel(
        plan.addItem(
          placeItem(
            plan,
            newItem(itemType('outlet')),
            Pt.of(1, 0),
            step: rat('1/100'),
          ),
        ),
        p,
        layers: StructureLayer.values.toSet(),
      );
      for (final k in [
        MemberKind.joist,
        MemberKind.rimJoist,
        MemberKind.subfloor,
        MemberKind.spacer,
        MemberKind.deviceBox,
        MemberKind.cable,
      ]) {
        expect(all.count(k), greaterThan(0), reason: k.name);
        expect(memberInfo[k], isNotNull);
      }
      expect(memberInfo.keys.toSet(), MemberKind.values.toSet());
    });
  });

  group('charpente', () {
    final p = Params.validate(framingCommonParams, {});
    Plan big(RoofType? t) {
      final q = Plan.empty.addRectangle(
        name: 'A',
        length: ft(24),
        width: ft(16),
        height: ft(8),
        thickness: wallT,
      );
      return t == null
          ? q
          : q.updateShell(q.shell.copyWith(roof: () => RoofSpec.standard(t)));
    }

    test('trémie : solives coupées, encadrement jumelé', () {
      const hole = [(3.0, 1.5), (4.0, 1.5), (4.0, 3.5), (3.0, 3.5)];
      final m = structureModel(
        big(null),
        p,
        layers: {StructureLayer.floor, StructureLayer.subfloor},
        holes: const [hole],
      );
      expect(m.count(MemberKind.trimmer), 8);
      expect(m.count(MemberKind.bridging), greaterThan(0));
      for (final f in m.faces) {
        final c = f.points.reduce((a, b) => a + b) * (1 / f.points.length);
        expect(
          c.x > 3.001 && c.x < 3.999 && c.y > 1.501 && c.y < 3.499,
          isFalse,
          reason: '${f.member} dans la trémie',
        );
      }
      // Les panneaux couvrent la pièce moins la trémie.
      final area = m.faces
          .where((f) => f.member == MemberKind.subfloor)
          .where((f) => f.normal.z > .9 * f.normal.length)
          .fold(0.0, (s, f) => s + polygonArea(f));
      // Aux axes : les panneaux filent sur les murs.
      final room = ((ft(24) + wallT).si * (ft(16) + wallT).si).toDouble();
      expect(area, closeTo(room - 2, .15));
    });

    test('toit : chevrons sous chaque versant, faîte et bordures', () {
      for (final t in [RoofType.gable, RoofType.hip, RoofType.shed]) {
        final plan = big(t), roof = roofModel(plan)!;
        final beams = roofBeams(roof, .4064);
        int n(MemberKind k) => beams.where((b) => b.kind == k).length;
        expect(n(MemberKind.rafter), greaterThan(15), reason: t.name);
        expect(
          n(MemberKind.fascia),
          {RoofType.gable: 2, RoofType.hip: 4, RoofType.shed: 2}[t],
          reason: t.name,
        );
        expect(
          n(MemberKind.ridge),
          {RoofType.gable: 1, RoofType.hip: 5, RoofType.shed: 0}[t],
          reason: t.name,
        );
        for (final b in beams) {
          expect(volume(beamFaces(b)), greaterThan(0), reason: b.kind.name);
        }
      }
      final bare = structureModel(big(null), p, layers: {StructureLayer.roof});
      expect(bare.warnings, isNotEmpty);
    });

    test('chaque pièce de bois a une seule étape; règles situées', () {
      final all = [for (final s in assemblySteps) ...s.$3];
      expect(all.toSet().length, all.length);
      expect(membersAt(0), assemblySteps.first.$3);
      expect(membersAt(assemblySteps.length), isNull);
      for (final j in joints.values) {
        expect(j.source.effective, matches(r'^\d{4}-\d\d-\d\d$'));
        expect(j.source.reference, isNotEmpty);
        expect(j.source.status.fr, contains('non validé'));
      }
    });
  });

  test('chaque modèle du catalogue donne des volumes fermés et finis', () {
    for (final t in itemCatalog) {
      final i = newItem(t).copyWith(id: 'i', elevation: rat(1));
      final m = itemMesh(i).toList();
      expect(m.length, greaterThanOrEqualTo(6), reason: t.id);
      expect(volume(m), greaterThan(0), reason: t.id);
      expect(t.name.en, isNotEmpty);
      for (final p in t.parts) {
        expect(p.x1 > p.x0 && p.y1 > p.y0 && p.z1 > p.z0, isTrue, reason: t.id);
      }
    }
    expect({for (final t in itemCatalog) t.id}.length, itemCatalog.length);
  });
}

extension on Quantity {
  double toDouble2() => si.toDouble();
}
