import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'catalog_test.dart' show run, sf;
import 'quantity_test.dart' show throwsCode;

void main() {
  final a = run('floor_covering', {'area': sf(120), 'boxCoverage': sf(20)});
  final b = run('floor_covering', {'area': sf(50), 'boxCoverage': sf(20)});
  final c = run('floor_covering', {'area': sf(50), 'boxCoverage': sf(25)});
  final paint = run('paint', {'area': sf(350)});
  final when = DateTime.utc(2026);
  // Taux de test uniquement.
  final taxes = [TaxRate('A', rat('0.05')), TaxRate('B', rat('0.09975'))];

  test('regroupement par matériau et format', () {
    final items = groupPurchases({
      'Salon': a,
      'Chambre': b,
      'Bureau': c,
      'Peinture': paint,
    });
    expect(items.length, 3);
    expect(items.first.packages, 7 + 3);
    expect(items.first.gross, sf(187));
    expect(items.first.sources, ['Salon', 'Chambre']);
    expect(items.last.orderCount, isNull);
  });

  test('taxes non composées, arrondies au cent', () {
    final items = groupPurchases({'Salon': a, 'Peinture': paint});
    final t = computeBudget(
      items,
      {
        items[0].key: PriceQuote(
          unitPrice: rat('19.99'),
          supplier: 'X',
          date: when,
        ),
        items[1].key: PriceQuote(
          unitPrice: rat('10.005'),
          supplier: 'X',
          date: when,
          per: Unit.usGallon,
          taxable: false,
        ),
      },
      taxes: taxes,
      delivery: rat(50),
    );
    expect(t.subtotal, rat('139.93') + rat('20.01'));
    expect(t.taxes[0].$2, rat('9.50'));
    expect(t.taxes[1].$2, rat('18.95'));
    expect(t.total, rat('238.39'));
    expect(t.unpriced, 0);
  });

  test('articles sans prix ou prix incompatible comptés', () {
    final items = groupPurchases({'Salon': a, 'Peinture': paint});
    final t = computeBudget(items, {
      items[1].key: PriceQuote(
        unitPrice: rat(10),
        supplier: 'X',
        date: when,
        per: Unit.metre,
      ),
    }, taxes: taxes);
    expect(t.unpriced, 2);
    expect(t.total, rat(0));
  });

  test('règles non vérifiées bloquées', () {
    final now = DateTime.utc(2026, 6);
    for (final r in ruleBook.rules) {
      expect(() => ruleBook.require(r.id, now), throwsCode('rule_not_active'));
      expect(r.links, isNotEmpty, reason: r.id);
      for (final k in r.links) {
        for (final u in [k.url.fr, k.url.en].map(Uri.parse)) {
          expect(u.scheme, 'https');
          // Sources publiques officielles seulement.
          expect(
            u.host,
            matches(r'(\.gouv\.qc\.ca|\.canada\.ca|quebec\.ca|\.gov\.bc\.ca)$'),
          );
        }
      }
    }
    RegulatoryRule r({String? reference, DateTime? to}) => RegulatoryRule(
      id: 't',
      title: const Bi('t', 't'),
      jurisdiction: const Bi('t', 't'),
      scope: const Bi('t', 't'),
      nature: RuleNature.obligation,
      edition: 'test',
      effectiveFrom: DateTime.utc(2026),
      effectiveTo: to,
      reference: reference,
      validatedBy: 'test',
      validatedOn: when,
      validation: RuleValidation.verified,
    );
    expect(RuleBook([r(reference: 'x')]).require('t', now).id, 't');
    expect(
      () => RuleBook([r()]).require('t', now),
      throwsCode('rule_not_active'),
    );
    expect(
      () =>
          RuleBook([r(reference: 'x', to: DateTime.utc(2026, 2))])
              .require('t', now),
      throwsCode('rule_not_active'),
    );
    expect(
      () => RuleBook([r(reference: 'x')]).require('t', DateTime.utc(2025)),
      throwsCode('rule_not_active'),
    );
  });

  test('CSV : échappement et formules', () {
    expect(
      toCsv([
        ['a,b', 'c"d', 3, null, '=1+1', '-3,5', '-x'],
      ]),
      '"a,b","c""d",3,,\'=1+1,"-3,5",\'-x\r\n',
    );
    expect(
      toCsv([
        ['1,5', 'x'],
      ], separator: ';'),
      '1,5;x\r\n',
    );
  });
}
