import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

/// Hauteur des objets qu'on pose et qu'on déplace.
void main() {
  final step = rat('1/40');
  final room = Plan.empty.addRectangle(
    name: 'P',
    length: Quantity.of(6, Unit.metre),
    width: Quantity.of(5, Unit.metre),
    height: Quantity.of(8, Unit.foot),
    thickness: Quantity.of(6, Unit.inch),
  );
  Plan put(Plan p, String type, Object x, Object y, {Item Function(Item)? f}) {
    final i = placeItem(p, newItem(itemType(type), p), Pt.of(x, y), step: step);
    return p.addItem(f?.call(i) ?? i);
  }

  Item last(Plan p) => p.items.values.last;
  Plan move(Plan p, Item i, Pt to) =>
      carryItem(p, placeItem(p, i, to, step: step));
  double z(Item i) => i.elevation.toDouble();

  test('un objet garde le dessus du meuble jusqu’au bord, et un peu après', () {
    var p = put(room, 'dining_table', 3, '5/2');
    final table = last(p);
    p = put(p, 'vase', 3, '5/2');
    expect(z(last(p)), closeTo(table.height.toDouble(), 1e-6));
    for (final dx in ['1/2', '3/4', '9/10', '1']) {
      final at = table.at + Pt(table.width / rat(2) * rat(dx), Rational.zero);
      final i = placeItem(p, last(p), at, step: step);
      expect(z(i), closeTo(table.height.toDouble(), 1e-6), reason: dx);
    }
    final near = table.at + Pt(table.width / rat(2) + rat('1/10'), rat(0));
    final i = placeItem(p, last(p), near, step: step);
    expect(z(i), greaterThan(.5));
    expect(
      ItemFrame(table).contains(i.at.x.toDouble(), i.at.y.toDouble()),
      isTrue,
    );
    // Loin de tout meuble, il va au sol.
    expect(z(placeItem(p, last(p), Pt.of(1, '9/2'), step: step)), 0);
  });

  test('comptoir seul, tablette murale et meubles hauts portent aussi', () {
    for (final (type, low, high) in [
      ('counter', .9, .93),
      ('shelf_wall', 1.4, 1.5),
      ('bookcase', .3, 1.3),
      ('fridge', 1.7, 1.8),
      ('dresser', .8, .9),
      ('aquarium', .5, 1.35),
    ]) {
      final p = put(room, type, 3, '1/4'), host = last(p);
      final v = placeItem(
        p,
        newItem(itemType('books'), p),
        host.at,
        step: step,
      );
      expect(z(v), inInclusiveRange(low, high), reason: type);
    }
  });

  test(
    'tous les objets de surface tiennent sur chaque meuble de rangement',
    () {
      for (final s in itemCatalog.where((t) => t.mount == Mount.surface)) {
        for (final h in [
          'desk',
          'nightstand',
          'buffet',
          'island',
          'tv_stand',
        ]) {
          final p = put(room, h, 3, '5/2'), host = last(p);
          final i = placeItem(p, newItem(s, p), host.at, step: step);
          expect(z(i), greaterThan(.4), reason: '${s.id} sur $h');
        }
      }
    },
  );

  test('posé sur une tablette : tient au même mur, la suit sur un autre', () {
    var p = put(room, 'shelf_wall', 3, 0);
    final shelf = last(p);
    p = put(p, 'books', shelf.at.x, shelf.at.y);
    final books = last(p).id;
    expect(p.items[books]!.wallId, shelf.wallId);
    p = move(p, shelf, Pt.of(0, 2));
    expect(p.items[shelf.id]!.wallId, isNot(shelf.wallId));
    expect(p.items[books]!.wallId, p.items[shelf.id]!.wallId);
    expect(p.items[books]!.elevation, greaterThan(rat(1)));
  });

  test('sur un lit ou un canapé : sur le matelas ou l’assise', () {
    for (final h in ['bed_queen', 'sofa']) {
      final p = put(room, h, 3, '5/2'), host = last(p);
      final i = placeItem(
        p,
        newItem(itemType('cushions'), p),
        host.at,
        step: step,
      );
      expect(z(i), inInclusiveRange(.3, .75), reason: h);
    }
  });

  test('une hauteur réglée à la main survit au déplacement', () {
    final by = rat('6/5');
    var p = put(room, 'vase', 1, 4, f: (i) => i.copyWith(elevation: by));
    expect(placeItem(p, last(p), Pt.of(2, 3), step: step).elevation, by);
    p = put(room, 'pendant', 1, 4, f: (i) => i.copyWith(elevation: by));
    expect(placeItem(p, last(p), Pt.of(2, 3), step: step).elevation, by);
    p = put(room, 'art', 3, '1/4', f: (i) => i.copyWith(elevation: by));
    expect(placeItem(p, last(p), Pt.of(1, 0), step: step).elevation, by);
  });

  test('ce qui est posé suit le meuble déplacé, tourné ou agrandi', () {
    var p = put(room, 'side_table', 3, '5/2');
    final table = last(p);
    p = put(p, 'table_lamp', 3, '5/2');
    final lamp = last(p).id;
    p = move(p, table, Pt.of(1, 4));
    expect(p.items[lamp]!.at, p.items[table.id]!.at);
    expect(z(p.items[lamp]!), closeTo(table.height.toDouble(), 1e-6));
    p = carryItem(p, rotateItem(p.items[table.id]!, rat(90)));
    expect(p.items[lamp]!.angle, rat(90));
    p = carryItem(p, p.items[table.id]!.copyWith(height: rat('4/5')));
    expect(z(p.items[lamp]!), closeTo(.8, 1e-6));
    // La lampe déplacée seule laisse la table où elle est.
    final q = move(p, p.items[lamp]!, Pt.of(4, 4));
    expect(q.items[table.id]!.at, p.items[table.id]!.at);
  });
}
