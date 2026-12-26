import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'plan_test.dart' show wallT;

Map<String, Object?> _capture(Map<String, Object?> more) => {
  'schema': 'allure.capture',
  'version': 1,
  'source': 'fixture',
  'device': 'fixture',
  'quality': 'normal',
  ...more,
};

Map<String, Object?> _wall(double ax, double ay, double bx, double by) => {
  'a': [ax, ay],
  'b': [bx, by],
  'height': 2.4,
};

Quantity m(Object v) => Quantity.of(v, Unit.metre);

Survey _survey(Capture c, {(int, Quantity)? reference}) => c.toSurvey(
  id: 's',
  takenAt: DateTime.utc(2026),
  height: c.height ?? m('2.4'),
  reference: reference,
);

void main() {
  // Murs dans le désordre, sens variables, coins non jointifs.
  final walls = [
    _wall(4.02, 3, 4, 0.05),
    _wall(0.03, 0, 3.96, 0),
    _wall(0, 2.95, 0, 0.04),
    _wall(0.05, 3, 3.95, 3),
  ];

  test('murs reconstruits : contour fermé et ouvertures placées', () {
    final c = Capture.fromJson(
      _capture({
        'walls': walls,
        'openings': [
          {
            'kind': 'door',
            'a': [1.0, 0.02],
            'b': [1.9, 0.02],
            'sill': 0.01,
            'height': 2.05,
          },
          {
            'kind': 'window',
            'a': [2.0, 9.0],
            'b': [3.0, 9.0],
            'sill': 1,
            'height': 1,
          },
        ],
      }),
    );
    expect(c.corners, hasLength(4));
    expect(c.height, m('2.4'));
    expect(c.warnings, hasLength(1), reason: 'fenêtre loin de tout mur');
    expect(c.openings.single.sill, m(0));
    final plan = _survey(c).addTo(Plan.empty, name: 'A', thickness: wallT);
    expect(plan.rooms.values.single.status, RoomStatus.draft);
    expect(plan.rooms.values.single.provenance, Provenance.fixture);
    final area = RoomTakeoff.of(plan, plan.rooms.values.single).floorArea;
    expect(area.si.toDouble(), closeTo(12, 0.1));
    expect(plan.openings.values.single.width.toDouble(), closeTo(0.9, 0.001));
  });

  test('murs intérieurs ignorés avec un avertissement', () {
    final c = Capture.fromJson(
      _capture({
        'walls': [...walls, _wall(2, 1, 2, 2)],
      }),
    );
    expect(c.corners, hasLength(4));
    expect(c.warnings, hasLength(1));
  });

  test('mur manquant : rien n’est inventé', () {
    expect(
      () => Capture.fromJson(_capture({'walls': walls.sublist(1)})),
      throwsA(
        isA<EngineException>().having(
          (e) => e.code,
          'code',
          'incomplete_outline',
        ),
      ),
    );
  });

  test('coins pointés : fermeture, calibration et valeurs brutes', () {
    final c = Capture.fromJson(
      _capture({
        'corners': [
          [0, 0],
          [4, 0],
          [4, 3],
          [0, 3],
        ],
        'returnPoint': [0.03, 0.04],
      }),
    );
    expect(c.height, isNull);
    final raw = _survey(c);
    expect(raw.closureError, m('0.05'));
    final s = _survey(c, reference: (0, m('4.4')));
    expect(s.sideLength(0), m('4.4'));
    expect(s.sideLength(1), m('3.3'));
    expect(s.height, m('2.4'), reason: 'hauteur saisie, non recalée');
    expect(s.measurements.first.raw, m(4));
    expect(s.measurements.first.corrected, m('4.4'));
    expect(s.measurements[1].corrected, isNull);
    expect(Survey.fromJson(s.toJson()).measurements, hasLength(4));
  });

  test('données invalides refusées', () {
    for (final bad in [
      {'schema': 'autre', 'version': 1},
      _capture({'source': 'inconnue', 'walls': walls}),
      _capture({
        'corners': [
          [0, double.nan],
          [1, 1],
          [2, 0],
        ],
      }),
    ]) {
      expect(() => Capture.fromJson(bad), throwsFormatException);
    }
    expect(
      () => Capture.fromJson(_capture({'corners': <Object>[]})),
      throwsA(isA<EngineException>()),
    );
  });
}
