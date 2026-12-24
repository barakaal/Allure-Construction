import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show ft, inch, sf;
import 'plan_test.dart' show door, rect, takeoff, wallT;
import 'quantity_test.dart' show throwsCode;

final when = DateTime.utc(2026, 1, 2);

/// Toutes ces données sont synthétiques (Provenance.fixture).
Survey fixture(
  List<Pt> corners, {
  Pt? back,
  List<SurveyOpening> openings = const [],
  Quantity? height,
  TrackingQuality quality = TrackingQuality.normal,
}) => Survey(
  id: 's1',
  startedAt: when,
  device: 'fixture',
  provenance: Provenance.fixture,
  corners: corners,
  returnPoint: back,
  height: height ?? ft(8),
  openings: openings,
  quality: quality,
);

Pt f(Object x, Object y) => Pt(ft(x).si, ft(y).si);

SurveyOpening op(
  int side,
  Object at, {
  Object w = 3,
  Object h = 7,
  Object sill = 0,
  OpeningKind kind = OpeningKind.door,
}) => SurveyOpening(
  side: side,
  kind: kind,
  offset: ft(at),
  width: ft(w),
  height: ft(h),
  sill: ft(sill),
);

void main() {
  final tol = inch('1/2');

  group('parcours au ruban', () {
    Survey walk(List<(Object, Object)> sides) => Survey.traverse(
      id: 's',
      startedAt: when,
      device: 'ruban',
      sides: [for (final (l, a) in sides) (ft(l), rat(a))],
      height: ft(8),
    );
    test('rectangle fermé exactement', () {
      final s = walk([(10, 90), (12, 90), (10, 90), (12, 90)]);
      expect(s.closureError, ft(0));
      expect(s.issues(closureTolerance: tol), isEmpty);
      final p = s.addTo(Plan.empty, name: 'Relevé', thickness: wallT);
      expect(takeoff(p).floorArea, sf(120));
      expect(p.rooms.values.single.status, RoomStatus.draft);
    });
    test('L avec virage à droite', () {
      final s = walk([(12, 90), (5, 90), (7, -90), (5, 90), (5, 90), (10, 90)]);
      expect(s.closureError, ft(0));
      expect(
        takeoff(s.addTo(Plan.empty, name: 'L', thickness: wallT)).floorArea,
        sf(85),
      );
    });
    test('erreur de fermeture signalée puis répartie', () {
      final s = walk([(10, 90), (12, 90), ('9.9', 90), (12, 90)]);
      expect(s.closureError, ft('0.1'));
      expect(s.issues(closureTolerance: tol).single.code, 'closure_error');
      final c = s.distributeClosure();
      expect(c.returnPoint, isNull);
      expect(c.corners.first, s.corners.first);
      expect(s.closureError, ft('0.1'), reason: 'le brut est conservé');
      expect(isSimplePolygon(c.corners), isTrue);
    });
    test('angle non droit', () {
      final s = walk([(6, 120), (6, 120), (6, 120)]);
      expect(s.closureError! < Quantity.of('1/1000', Unit.millimetre), isTrue);
    });
  });

  group('contrôles', () {
    test('problèmes bloquants et avertissements', () {
      Set<String> codes(Survey s) => {
        for (final i in s.issues(closureTolerance: tol)) i.code,
      };
      expect(codes(fixture([f(0, 0), f(1, 0)])), contains('too_few_corners'));
      expect(
        codes(fixture([f(0, 0), f(4, 4), f(4, 0), f(0, 4)])),
        contains('crossing'),
      );
      expect(
        codes(
          fixture([
            f(0, 0),
            f(4, 0),
            f(4, 4),
          ], quality: TrackingQuality.limited),
        ),
        {'closure_unknown', 'limited_tracking', 'fixture'},
      );
      expect(
        codes(fixture([f(0, 0), f(4, 0), f(4, 4)], height: ft(0))),
        contains('missing_height'),
      );
    });
    test('calibration par référence', () {
      final s = fixture(
        [f(0, 0), f(5, 0), f(5, 6), f(0, 6)],
        openings: [op(0, 1, w: '3/2', h: '7/2')],
        height: ft(4),
      ).calibrate(reference: ft(10), measured: ft(5));
      expect(s.sideLength(0), ft(10));
      expect(s.height, ft(8));
      expect(s.openings.single.width, ft(3));
      expect(s.scale, rat(2));
    });
    test('sens horaire : ouvertures replacées', () {
      final cw = fixture(
        [f(0, 0), f(0, 12), f(10, 12), f(10, 0)],
        openings: [op(3, 2)],
      );
      final s = cw.counterClockwise;
      expect(signedArea(s.corners).signum, 1);
      expect(s.sideLength(s.openings.single.side), ft(10));
      expect(s.openings.single.offset, ft(5));
      final p = cw.addTo(Plan.empty, name: 'R', thickness: wallT);
      final o = p.openings.values.single, w = p.walls[o.wallId]!;
      final xs = [
        (p.start(w) + (p.end(w) - p.start(w)).unit * o.offset).x,
        (p.start(w) + (p.end(w) - p.start(w)).unit * o.end).x,
      ]..sort();
      expect(xs, [ft(5).si, ft(8).si], reason: 'position monde inchangée');
    });
    test('JSON', () {
      final s = Survey(
        id: 's',
        startedAt: when,
        device: 'd',
        provenance: Provenance.fixture,
        corners: [f(0, 0), f(4, 0), f(4, 4)],
        returnPoint: f(0, '1/10'),
        height: ft(8),
        openings: [op(0, 1, w: 1)],
        measurements: [
          Measurement(
            id: 'm',
            raw: ft(3),
            provenance: Provenance.fixture,
            takenAt: when,
            device: 'd',
          ).confirm(corrected: ft('3.1')),
        ],
      );
      final j = jsonEncode(s.toJson());
      final back = Survey.fromJson((jsonDecode(j) as Map).cast());
      expect(jsonEncode(back.toJson()), j);
      expect(back.measurements.single.raw, ft(3));
      expect(back.measurements.single.value, ft('3.1'));
      expect(() => Survey.fromJson({}), throwsFormatException);
    });
  });

  group('recalage', () {
    test('rotation et translation retrouvées', () {
      final target = [f(0, 0), f(10, 0), f(10, 12), f(0, 12)];
      final t = alignPoints([
        for (final p in target) Pt(-p.y + rat(5), p.x - rat(3)),
      ], target);
      expect(t.maxResidual, lessThan(1e-9));
      expect(t.cos, closeTo(0, 1e-12));
      expect(
        () => alignPoints([f(0, 0)], [f(0, 0)]),
        throwsCode('not_enough_points'),
      );
      expect(
        () => alignPoints([f(0, 0), f(0, 0)], [f(0, 0), f(1, 0)]),
        throwsCode('degenerate_alignment'),
      );
    });
  });

  group('fusion avec un plan existant', () {
    // Pièce A (10 × 12) et sa voisine B, à l'est.
    late Plan plan;
    late String a, east, south;
    setUp(() {
      plan = rect();
      [south, east] = plan.walls.keys.take(2).toList();
      plan = plan.addAdjacent(
        wallId: east,
        name: 'B',
        depth: ft(9),
        thickness: wallT,
      );
      a = plan.rooms.keys.first;
    });
    // Repère du relevé volontairement tourné de 90° et décalé.
    Pt r(Object x, Object y) => Pt(-ft(y).si + rat(7), ft(x).si + rat(2));

    test('relevé identique : aucune proposition', () {
      final s = fixture([r(0, 0), r(10, 0), r(10, 12), r(0, 12)]);
      expect(compareSurvey(plan, a, s, tolerance: tol, anchorSide: 3), isEmpty);
      expect(compareSurvey(plan, a, s, tolerance: tol), isEmpty);
    });
    test('mur mitoyen déplacé : impact signalé, rien sans accord', () {
      final s = fixture([r(0, 0), r('21/2', 0), r('21/2', 12), r(0, 12)]);
      final c = compareSurvey(plan, a, s, tolerance: tol, anchorSide: 3).single;
      expect(c.kind, ChangeKind.moveSide);
      expect(c.targetId, east);
      expect(c.affectedRooms, unorderedEquals(['A', 'B']));
      expect(c.conflict, isNull);
      expect(applyChanges(plan, [c]).toJson(), plan.toJson());
      expect(
        applyChanges(plan, [c.decide(ChangeDecision.rejected)]).toJson(),
        plan.toJson(),
      );
      final next = applyChanges(plan, [c.decide(ChangeDecision.accepted)]);
      expect(
        formatRational(
          takeoff(next, a).floorArea.inUnit(Unit.squareFoot),
          decimals: 1,
        ),
        '126',
      );
      expect(
        formatRational(
          takeoff(next, next.rooms.keys.last).floorArea.inUnit(Unit.squareFoot),
          decimals: 1,
        ),
        '102',
      );
      expect(
        takeoff(plan, a).floorArea,
        sf(120),
        reason: 'révision d’origine intacte',
      );
    });
    test('cote verrouillée : conflit', () {
      final locked = plan.updateWall(south, locked: true);
      final s = fixture([r(0, 0), r('21/2', 0), r('21/2', 12), r(0, 12)]);
      final c = compareSurvey(
        locked,
        a,
        s,
        tolerance: tol,
        anchorSide: 3,
      ).single;
      expect(c.conflict!.code, 'locked_dimension');
      expect(
        () => applyChanges(locked, [c.decide(ChangeDecision.accepted)]),
        throwsCode('locked_dimension'),
      );
    });
    test('coin déplacé : pas d’angle droit imposé', () {
      final s = fixture([r(0, 0), r(10, 0), r(10, 12), r(0, 13)]);
      final cs = compareSurvey(plan, a, s, tolerance: tol, anchorSide: 0);
      expect(cs.single.kind, ChangeKind.moveCorner);
      final next = applyChanges(plan, [
        cs.single.decide(ChangeDecision.accepted),
      ]);
      expect(next.interior(next.rooms[a]!).area > sf(120).si, isTrue);
    });
    test('hauteur et ouvertures', () {
      final s = fixture(
        [r(0, 0), r(10, 0), r(10, 12), r(0, 12)],
        height: ft(9),
        openings: [
          op(0, 2),
          op(3, 5, sill: 3, h: 4, kind: OpeningKind.window),
        ],
      );
      final cs = compareSurvey(
        door(plan, south, at: '5/2', w: 2),
        a,
        s,
        tolerance: tol,
        anchorSide: 0,
      );
      expect(cs.map((c) => c.kind), [
        ChangeKind.ceilingHeight,
        ChangeKind.updateOpening,
        ChangeKind.addOpening,
      ]);
      expect(cs.every((c) => c.conflict == null), isTrue);
      final next = applyChanges(
        door(plan, south, at: '5/2', w: 2),
        cs.map((c) => c.decide(ChangeDecision.accepted)),
      );
      expect(next.openings.length, 2);
      expect(next.openings.values.first.width, ft(3).si);
      expect(next.rooms[a]!.ceilingHeight, ft(9).si);
    });
    test('décalage du premier coin', () {
      final s = fixture([r(10, 0), r(10, 12), r(0, 12), r(0, 0)]);
      expect(
        compareSurvey(plan, a, s, tolerance: tol, firstCorner: 1),
        isEmpty,
      );
      expect(compareSurvey(plan, a, s, tolerance: tol), isNotEmpty);
    });
    test('nombre de coins différent', () {
      expect(
        () => compareSurvey(
          plan,
          a,
          fixture([f(0, 0), f(3, 0), f(0, 3)]),
          tolerance: tol,
        ),
        throwsCode('corner_count_mismatch'),
      );
    });
  });
}
