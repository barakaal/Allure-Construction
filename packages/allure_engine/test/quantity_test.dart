import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Matcher throwsCode(String code) =>
    throwsA(isA<EngineException>().having((e) => e.code, 'code', code));

void main() {
  group('unités', () {
    test('facteurs exacts', () {
      expect(Quantity.of(1, Unit.foot).inUnit(Unit.inch), rat(12));
      expect(Quantity.of(1, Unit.foot).inUnit(Unit.millimetre), rat('304.8'));
      expect(
        Quantity.of(1, Unit.squareFoot).inUnit(Unit.squareMetre),
        rat('0.09290304'),
      );
      expect(Quantity.of(1, Unit.cubicYard).inUnit(Unit.cubicFoot), rat(27));
      expect(
        Quantity.of(1, Unit.usGallon).inUnit(Unit.litre),
        rat('3.785411784'),
      );
      expect(
        Quantity.of(1, Unit.usGallon).inUnit(Unit.cubicFoot),
        rat(231) / rat(1728),
      );
      expect(
        Quantity.of(1, Unit.pound).inUnit(Unit.kilogram),
        rat('0.45359237'),
      );
    });

    test('toutes les unités font un aller-retour exact', () {
      for (final u in Unit.values) {
        final q = Quantity.of('37/16', u);
        expect(q.inUnit(u), rat('37/16'), reason: u.name);
        final back = Quantity.fromJson(q.toJson());
        expect(back, q);
        expect(back.unit, u);
      }
    });

    test('unités incompatibles refusées', () {
      final m = Quantity.of(1, Unit.metre),
          a = Quantity.of(1, Unit.squareMetre);
      expect(() => m + a, throwsCode('unit_mismatch'));
      expect(() => m.compareTo(a), throwsCode('unit_mismatch'));
      expect(() => a.inUnit(Unit.litre), throwsCode('unit_mismatch'));
      expect((m * m).dimension, Dimension.area);
      expect(
        () => m / Quantity.zero(Dimension.linear),
        throwsCode('division_by_zero'),
      );
    });

    test('les doubles sont refusés par rat()', () {
      expect(() => rat(1.5), throwsArgumentError);
      expect(() => fromDouble(double.nan), throwsArgumentError);
    });
  });

  group('numérique', () {
    test('plafond exact, sans erreur de virgule flottante', () {
      expect((3 * 0.1 / 0.3).ceil(), 2, reason: 'le piège évité');
      expect(ceilInt(rat(3) * rat('0.1') / rat('0.3')), 1);
      expect(ceilInt(rat('-7/2')), -3);
      expect(ceilInt(rat(0)), 0);
      expect(ceilInt(rat('1/1000000')), 1);
    });

    test('racine carrée', () {
      expect(sqrtRational(rat('9/16')), rat('3/4'));
      expect(sqrtRational(rat(0)), rat(0));
      final r = sqrtRational(rat(2));
      expect(formatRational(r, decimals: 11), '1.41421356237');
      expect(() => sqrtRational(rat(-1)), throwsArgumentError);
    });

    test('arrondi et formatage', () {
      expect(formatRational(rat('5/2'), decimals: 0), '3');
      expect(formatRational(rat('-5/2'), decimals: 0), '-3');
      expect(formatRational(rat('-1/1000')), '0');
      expect(formatRational(rat('12.5'), fixed: true, separator: ','), '12,50');
      expect(formatRational(rat(100), decimals: 0), '100');
    });
  });

  group('saisie', () {
    Quantity p(String s) => parseLength(s, defaultUnit: Unit.foot);
    test('formes acceptées', () {
      expect(p('10'), Quantity.of(10, Unit.foot));
      expect(p("10'6"), Quantity.of(126, Unit.inch));
      expect(p('10\' 6 1/2"'), Quantity.of('253/2', Unit.inch));
      expect(p('10 pi 6 po'), Quantity.of(126, Unit.inch));
      expect(p('10 ft. 6 in.'), Quantity.of(126, Unit.inch));
      expect(p('3 1/2 po'), Quantity.of('7/2', Unit.inch));
      expect(p('3,25 m'), Quantity.of('3.25', Unit.metre));
      expect(p('320cm'), Quantity.of('3.2', Unit.metre));
      expect(p('10’ 6”'), Quantity.of(126, Unit.inch));
      expect(p('1/2"'), Quantity.of('1/2', Unit.inch));
      expect(p('3,2 m').unit, Unit.metre);
    });
    test('formes refusées', () {
      for (final s in [
        '',
        'abc',
        '-3',
        '1/0',
        '3 m 4 pi',
        '3 m 20 cm',
        '10 6',
        '6 po 10 pi',
        '10 pi 6 po 3',
        '1.2.3',
      ]) {
        expect(() => p(s), throwsCode('invalid_number'), reason: s);
      }
      expect(parseNumber('3 1/2'), rat('7/2'));
      expect(() => parseNumber('3 pi'), throwsCode('invalid_number'));
    });
    test('affichage pieds-pouces', () {
      String f(Object v, [Unit u = Unit.inch]) =>
          formatFeetInches(Quantity.of(v, u));
      expect(f('253/2'), '10\' 6 1/2"');
      expect(f(120), "10'");
      expect(f(0), '0"');
      expect(f('3/4'), '3/4"');
      expect(f('72.5'), '6\' 1/2"');
      expect(f('191.99999'), "16'");
    });
  });

  group('plan de coupe', () {
    final kerf = Quantity.of('1/8', Unit.inch);
    Quantity inch(Object v) => Quantity.of(v, Unit.inch);
    test('le trait de scie empêche deux moitiés exactes', () {
      expect(
        planCuts([inch(48), inch(48)], stock: inch(96), kerf: kerf).barCount,
        2,
      );
      expect(
        planCuts([inch(48), inch(48)], stock: inch(96), kerf: inch(0)).barCount,
        1,
      );
    });
    test('chutes réutilisées seulement si la pièce entre', () {
      final plan = planCuts(
        [inch(60), inch(35), inch(36), inch(30)],
        stock: inch(96),
        kerf: kerf,
      );
      expect(plan.barCount, 2);
      final used = plan.bars
          .expand((b) => b.pieces)
          .fold(inch(0), (s, p) => s + p);
      expect(used, inch(161));
      for (final b in plan.bars) {
        final cuts =
            b.pieces.fold(inch(0), (s, p) => s + p) +
            kerf.scale(b.pieces.length - 1);
        expect(cuts + b.offcut, inch(96));
      }
    });
    test('erreurs', () {
      expect(
        () => planCuts([inch(97)], stock: inch(96), kerf: kerf),
        throwsCode('piece_too_long'),
      );
      expect(
        () => planCuts([inch(0)], stock: inch(96), kerf: kerf),
        throwsCode('invalid_piece'),
      );
      expect(
        () => planCuts([inch(1)], stock: inch(0), kerf: kerf),
        throwsCode('invalid_stock'),
      );
    });
    test('débit d’une longueur continue', () {
      expect(splitRun(inch(200), inch(96)), [inch(96), inch(96), inch(8)]);
      expect(splitRun(inch(192), inch(96)), [inch(96), inch(96)]);
      expect(splitRun(inch(0), inch(96)), isEmpty);
    });
  });
}
