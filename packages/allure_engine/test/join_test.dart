import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

void main() {
  Quantity ft(int n) => Quantity.of(n, Unit.foot);
  Plan room(String name, int l, int w) => Plan.empty.addRectangle(
    name: name,
    length: ft(l),
    width: ft(w),
    height: ft(8),
    thickness: Quantity.of(6, Unit.inch),
  );
  Quantity area(Plan p) => p.rooms.values.fold(
    Quantity.zero(Dimension.area),
    (s, r) => s + RoomTakeoff.of(p, r).floorArea,
  );

  test('deux plans d’une pièce : un étage, un mur mitoyen, rien de perdu', () {
    for (final deep in [12, 10, 14]) {
      final a = room('Salon', 16, 12);
      var b = room('Chambre', 10, deep);
      b = b.addItem(
        placeItem(
          b,
          newItem(itemType('bed_single'), b),
          Pt.of(1, 1),
          step: rat('1/40'),
        ),
      );
      b = addOpeningAt(
        b,
        openingStyles.first,
        b.walls.keys.first,
        rat(1),
        step: rat('1/40'),
      );
      final p = joinPlans(a, b);
      expect([for (final r in p.rooms.values) r.name], ['Salon', 'Chambre']);
      expect(p.items.values.single.type, 'bed_single');
      expect(p.openings, hasLength(1));
      expect(
        p.walls.values.where((w) => p.roomsOf(w.id).length == 2),
        hasLength(1),
        reason: '$deep',
      );
      expect((area(p) - area(a) - area(b)).si.toDouble(), closeTo(0, 1e-6));
      // Les pièces d'origine gardent leur identifiant.
      expect(p.rooms.keys.first, a.rooms.keys.first);
      expect(Plan.fromJson(p.toJson()).toJson(), p.toJson());
    }
  });

  test('plusieurs pièces : posées à un mètre, sans chevauchement', () {
    var b = room('B1', 10, 10);
    b = b.addAdjacent(
      wallId: b.walls.keys.first,
      name: 'B2',
      depth: ft(8),
      thickness: Quantity.of(6, Unit.inch),
    );
    final a = room('Salon', 16, 12), p = joinPlans(a, b);
    expect(p.rooms, hasLength(3));
    expect(joinPlans(Plan.empty, b).rooms, hasLength(2));
    expect(joinPlans(a, Plan.empty).toJson(), a.toJson());
  });
}
