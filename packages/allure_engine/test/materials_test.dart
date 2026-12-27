import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity ft(Object v) => Quantity.of(v, Unit.foot);
Quantity inch(Object v) => Quantity.of(v, Unit.inch);

void main() {
  final empty = Plan.empty.addRectangle(
    name: 'Pièce',
    length: ft(20),
    width: ft(12),
    height: ft(8),
    thickness: inch(6),
  );
  Plan put(Plan p, String type, Object x, Object y) => p.addItem(
    placeItem(
      p,
      newItem(itemType(type), p),
      Pt(ft(x).si, ft(y).si),
      step: rat('1/100'),
    ),
  );
  Map<String, EstimateResult> lists(Plan p, {Storeys? within}) {
    final out = <String, EstimateResult>{};
    for (final s in materialSpecs(p, within: within)) {
      if (!s.preset) continue;
      try {
        out[s.key] = s.run(p, within: within);
      } on EngineException catch (e) {
        if (!nothingToCount(e)) rethrow;
      }
    }
    return out;
  }

  PurchaseItem item(EstimateLine l) => groupPurchases({
    'x': EstimateResult(
      calculatorId: 'x',
      version: 1,
      inputs: const {},
      lines: [l],
    ),
  }).single;

  test('un objet ajouté au plan entre aussitôt dans la liste', () {
    final before = lists(empty);
    expect(before.keys, isNot(contains('furnishings')));
    expect(before.keys, containsAll(['drywall', 'paint', 'floor_covering']));
    final after = lists(put(empty, 'toilet', 5, 6));
    expect(after['furnishings']!.line('item.toilet').packages, 1);
    final two = lists(put(put(empty, 'toilet', 5, 6), 'toilet', 10, 6));
    expect(two['furnishings']!.line('item.toilet').packages, 2);
  });

  test('le plancher suit la finition de chaque pièce', () {
    final id = empty.rooms.keys.single;
    final tiled = empty.updateRoom(id, floor: 'white_tile');
    final keys = [for (final s in materialSpecs(tiled)) s.key];
    expect(keys, contains('tile'));
    expect(keys, isNot(contains('floor_covering')));
    final carpet = empty.updateRoom(id, floor: 'carpet');
    expect(
      lists(carpet)['floor_carpet']!.lines.single.materialId,
      'floor.carpet',
    );
    expect(
      materialSpecs(empty.updateRoom(id, floor: 'concrete'))
          .where((s) => s.key.startsWith('floor')),
      isEmpty,
    );
  });

  test('portes et fenêtres : par modèle et dimensions, une fois chacune', () {
    final wall = empty.walls.keys.first;
    var p = empty;
    for (final x in [1, 8]) {
      p = p.addOpening(
        wallId: wall,
        kind: OpeningKind.door,
        offset: ft(x),
        width: inch(30),
        height: inch(80),
        sill: ft(0),
      );
    }
    final l = lists(p)['openings']!.lines.single;
    expect(l.materialId, 'opening.swing.30x80');
    expect(l.label.fr, 'Porte battante 30 × 80 po');
    expect(l.packages, 2);
  });

  test('enveloppe : quantités de la maison, matériau choisi', () {
    final p = empty.updateShell(
      empty.shell.copyWith(
        cladding: 'brick',
        roof: () => RoofSpec.standard(RoofType.gable),
      ),
    );
    final h = Building([('a', 'A', p)]);
    final s = Storeys.of(h, 'a', p)!;
    final all = lists(p, within: s), t = shellTakeoff(h, 0);
    expect(all['siding']!.lines.first.materialId, 'siding.main.brick');
    expect(all['siding']!.lines.first.net, t.siding - t.openings);
    expect(all.keys, containsAll(['roofing', 'eaves']));
    // Un prix de déclin ne s'applique pas à la brique.
    expect(webPricesFor(item(all['siding']!.lines.first), Region.qc), isEmpty);
    expect(lists(empty).keys, isNot(contains('siding')));
  });

  group('prix relevés', () {
    test('chaque relevé a une source, un prix et une page du détaillant', () {
      for (final w in webPrices) {
        expect(rat(w.price).signum, 1, reason: w.product.fr);
        expect(
          Uri.parse(w.url).host,
          endsWith(w.store.site.split('/').first),
          reason: w.url,
        );
        expect(w.materials, isNotEmpty);
      }
    });

    test('le détaillant dépend de la province', () {
      final sheet = item(lists(empty)['drywall']!.line('drywall.sheet'));
      String first(Region r) => webPricesFor(sheet, r).first.$1.store.label;
      expect(first(Region.qc), 'Canac');
      expect(first(Region.ns), 'Kent');
      expect(first(Region.bc), 'Home Depot');
      expect(
        webPricesFor(sheet, Region.bc).map((x) => x.$1.store),
        isNot(contains(Store.canac)),
      );
    });

    test('coût exact : à la feuille, et au prorata d’un rouleau', () {
      final sheet = item(lists(empty)['drywall']!.line('drywall.sheet'));
      final q = webPricesFor(sheet, Region.qc).first.$2;
      expect(
        q.costOf(sheet),
        rat('18.99') * Rational.fromInt(sheet.orderCount!),
      );
      final cable = item(
        EstimateLine.compute(
          materialId: 'net.cable',
          label: const Bi('c', 'c'),
          net: Quantity.of(150, Unit.metre),
          formula: const Bi('', ''),
        ),
      );
      expect(webPricesFor(cable, Region.qc).first.$2.costOf(cable), rat('278'));
    });

    test('Québec : chaque quincaillerie a des prix, la préférée d’abord', () {
      final here = Store.hardwareIn(Region.qc);
      expect(
        here,
        containsAll([
          Store.canac,
          Store.rona,
          Store.homeDepot,
          Store.renoDepot,
          Store.bmr,
          Store.patrickMorin,
        ]),
      );
      expect(here, isNot(contains(Store.ikea)));
      expect(Store.hardwareIn(Region.on), isNot(contains(Store.renoDepot)));
      for (final s in here) {
        expect(webPrices.where((w) => w.store == s), isNotEmpty);
      }
      final sheet = item(lists(empty)['drywall']!.line('drywall.sheet'));
      final (w, q) = webPricesFor(sheet, Region.qc, first: Store.bmr).first;
      expect((w.store, w.price), (Store.bmr, '19.98'));
      expect(q.date, DateTime.utc(2026, 12, 27, 12));
      // Un magasin sans ce produit ne masque pas les autres.
      expect(
        webPricesFor(sheet, Region.qc, first: Store.renoDepot).first.$1.store,
        Store.canac,
      );
      // Une seule offre par produit et par magasin.
      final seen = <String>{};
      for (final w in webPrices) {
        expect(seen.add('${w.store}${w.materials}'), isTrue, reason: w.url);
      }
    });

    test('format différent : aucun prix à la pièce inventé', () {
      final odd = item(
        EstimateLine.compute(
          materialId: 'item.unknown_thing',
          label: const Bi('x', 'x'),
          net: Quantity.count(3),
          packageSize: Quantity.count(1),
          formula: const Bi('', ''),
        ),
      );
      expect(webPricesFor(odd, Region.qc), isEmpty);
    });
  });
}
