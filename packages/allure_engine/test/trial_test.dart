import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity mm(Object v) => Quantity.of(v, Unit.millimetre);

/// Essais synthétiques : ils vérifient le calcul, pas une caméra.
ScanTrial trial(
  String id,
  Object? measured, {
  Object reference = 3000,
  TrialKind kind = TrialKind.distance,
}) => ScanTrial(
  id: id,
  at: DateTime.utc(2026),
  device: 'fixture',
  source: Provenance.fixture,
  kind: kind,
  reference: mm(reference),
  measured: measured == null ? null : mm(measured),
);

void main() {
  test('erreurs, biais, dérive et échecs', () {
    final all = [
      trial('a', 3030),
      trial('b', 2990),
      trial('c', null),
      trial('d', 25, reference: 10000, kind: TrialKind.closure),
    ];
    final [d, c] = summarizeTrials(all);
    expect((d.count, d.failures), (3, 1));
    expect(d.meanAbs, rat('2/100'));
    expect(d.maxAbs, rat('3/100'));
    expect(d.bias, rat('1/100'));
    expect(d.maxRelative, rat('1/100'));
    expect(c.kind, TrialKind.closure);
    expect(c.maxAbs, rat('25/1000'));
    expect(c.maxRelative, rat('25/10000'));
    final [f] = summarizeTrials([trial('x', null)]);
    expect((f.failures, f.meanAbs), (1, null));
    expect(summarizeTrials(const []), isEmpty);
  });

  test('aller-retour JSON et tableau', () {
    final t = trial('a', '3030');
    expect(ScanTrial.fromJson(t.toJson()).toJson(), t.toJson());
    final failed = ScanTrial.fromJson(trial('b', null).toJson());
    expect(failed.failed, isTrue);
    final csv = trialsCsv(
      [t, failed],
      'fr',
      number: (r) => formatRational(r, decimals: 1),
    );
    expect(csv, contains(';3000;3030;30;1;ok'));
    expect(csv, contains(';3000;;;;échec'));
  });

  test('distance native : valeur saine exigée', () {
    Map<String, Object?> j(Object? d) => {
      'schema': 'allure.capture',
      'version': 1,
      'source': 'ar',
      'device': 'fixture',
      'quality': 'limited',
      'distance': d,
    };
    final p = PointDistance.fromJson(j(2.34567));
    expect(p.length.si, rat('23457/10000'));
    expect(p.quality, TrackingQuality.limited);
    for (final bad in [null, 0, -1, double.nan, double.infinity, 'x']) {
      expect(() => PointDistance.fromJson(j(bad)), throwsFormatException);
    }
  });

  test('nombre démesuré refusé aussitôt', () {
    final w = Stopwatch()..start();
    for (final s in ['1e2000000', '1E-999999999', '1e99999999999999999999']) {
      expect(() => decodeRational(s), throwsFormatException);
    }
    expect(() => decodeRational('1${'0' * 5000}'), throwsFormatException);
    expect(w.elapsedMilliseconds, lessThan(1000));
    expect(decodeRational('1.5e2'), rat(150));
    expect(decodeRational('-7/3'), rat(-7) / rat(3));
  });
}
