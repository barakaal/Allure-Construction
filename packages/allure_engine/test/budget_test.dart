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

  group('vérification consignée d’une règle', () {
    RuleReview review({String by = 'A. Exemple', DateTime? to}) => RuleReview(
      ruleId: 'qc.energie',
      by: by,
      on: DateTime.utc(2026, 5),
      edition: 'édition de test',
      reference: 'article de test',
      effectiveFrom: DateTime.utc(2026),
      effectiveTo: to,
    );
    test('active à ses dates seulement, sans toucher aux autres', () {
      final r = RuleReview.fromJson(review(to: DateTime.utc(2027)).toJson());
      final book = ruleBook.withReviews({r.ruleId: r});
      expect(
        book.require('qc.energie', DateTime.utc(2026, 6)).validatedBy,
        'A. Exemple',
      );
      expect(
        () => book.require('qc.energie', DateTime.utc(2027, 2)),
        throwsCode('rule_not_active'),
      );
      expect(
        () => book.require('municipal', DateTime.utc(2026, 6)),
        throwsCode('rule_not_active'),
      );
    });
    test('refusée si incomplète ou incohérente', () {
      expect(() => review(by: ' '), throwsCode('missing_param'));
      expect(() => review(to: DateTime.utc(2025)), throwsCode('out_of_range'));
    });
  });

  group('tableau de prix', () {
    final items = groupPurchases({'Salon': a, 'Peinture': paint});
    final today = DateTime.utc(2026, 7, 2);
    String sheet(String lang, {PriceQuote? quote}) => priceListCsv(
      [
        for (final i in items)
          PriceListRow(
            item: i,
            quantity: '1',
            per: i.orderCount == null ? Unit.usGallon : null,
            quote: i == items.first ? quote : null,
          ),
      ],
      lang,
      number: (r) =>
          formatRational(r, decimals: 4, separator: lang == 'en' ? '.' : ','),
    );
    String fill(String lang, String price, {String more = 'X;;;'}) {
      final sep = lang == 'en' ? ',' : ';';
      final rows = parseCsv(sheet(lang)).rows;
      rows[1].setRange(4, 8, [price, ...more.split(';').take(3)]);
      return toCsv(rows, separator: sep);
    }

    test('aller-retour exact dans les deux langues', () {
      final q = PriceQuote(
        unitPrice: rat('1234.5'),
        supplier: 'Cour à bois "Nord"; Sud, Est',
        date: when,
        taxable: false,
      );
      for (final lang in ['fr', 'en']) {
        final r = readPriceList(sheet(lang, quote: q), items, today: today);
        expect(r.problems, isEmpty);
        expect(r.blank, 1);
        final (back, _) = r.quotes[items.first.key]!;
        expect(back.unitPrice, q.unitPrice);
        expect(back.supplier, q.supplier);
        expect(back.date, DateTime.utc(2026, 1, 1, 12));
        expect(back.taxable, isFalse);
      }
    });
    test('date vide : jour de la relecture; dollar et espaces admis', () {
      final (q, _) = readPriceList(
        fill('fr', '1 234,56 \$'),
        items,
        today: today,
      ).quotes.values.single;
      expect(q.unitPrice, rat('1234.56'));
      expect(q.date, today);
      expect(q.taxable, isTrue);
    });
    test('lignes douteuses refusées avec leur raison, jamais devinées', () {
      Bi why(String text) {
        final r = readPriceList(text, items, today: today);
        expect(r.quotes, isEmpty);
        return r.problems.single.$2;
      }

      // Séparateur de milliers anglais : ni 1,25 ni 1250.
      expect(why(fill('en', '1,250')).fr, contains('illisible'));
      expect(why(fill('fr', '-3')).fr, contains('illisible'));
      expect(why(fill('fr', '3', more: ';;;')).fr, contains('fournisseur'));
      expect(why(fill('fr', '3', more: 'X;2026-02-31;;')).fr, contains('date'));
      expect(why(fill('fr', '3', more: 'X;;peut-être;')).fr, contains('oui'));
      expect(
        why(fill('fr', '3').replaceFirst('floor.laminate', 'floor.autre')).fr,
        contains('absent'),
      );
      expect(
        why(fill('fr', '3').replaceFirst(';emballage;', ';m;')).fr,
        contains('unité'),
      );
      expect(
        () => readPriceList('a;b\n1;2', items, today: today),
        throwsFormatException,
      );
      expect(() => parseCsv('a;"b'), throwsFormatException);
    });
    test('un prix consigné se relit avec sa source', () {
      final r = PriceRecord(
        PriceQuote(
          unitPrice: rat('19/3'),
          supplier: 'X',
          date: when,
          per: Unit.usGallon,
        ),
        savedAt: today,
        source: 'https://exemple.test',
      );
      final back = PriceRecord.fromJson(r.toJson());
      expect(back.matches(r.quote), isTrue);
      expect(back.source, r.source);
    });
  });
}
