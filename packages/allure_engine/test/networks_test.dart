import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity ft(Object v) => Quantity.of(v, Unit.foot);

void main() {
  final empty = Plan.empty.addRectangle(
    name: 'Pièce',
    length: ft(20),
    width: ft(12),
    height: ft(8),
    thickness: Quantity.of(6, Unit.inch),
  );
  Plan put(Plan p, String type, Object x, Object y) => p.addItem(
    placeItem(
      p,
      newItem(itemType(type), p),
      Pt(ft(x).si, ft(y).si),
      step: rat('1/100'),
    ),
  );

  test('catalogue : identifiants uniques, raccords connus', () {
    final ids = [for (final t in itemCatalog) t.id];
    expect(ids.toSet().length, ids.length);
    expect(ids, containsAll(plumbedItems.keys));
  });

  test('sans source : rien d’inventé, une note dit quoi placer', () {
    final p = put(put(empty, 'outlet', 5, 0), 'vanity', 10, 12);
    final n = networksOf(p);
    expect(n.length(MemberKind.cable), greaterThan(Rational.zero));
    // Seulement la montée de la prise vers le plafond.
    expect(
      n.runs.where((r) => r.kind == MemberKind.cable && !r.vertical),
      isEmpty,
    );
    expect(
      n.notes.map((x) => x.$1),
      containsAll([Trade.electrical, Trade.plumbing]),
    );
  });

  test('câble : longueur exacte, panneau → pièce → appareils', () {
    var p = put(empty, 'panel', 2, 0);
    p = put(p, 'outlet', 10, 0);
    final [panel, outlet] = p.items.values.toList();
    final n = networksOf(p);
    Rational mid(Item i) => i.elevation + i.height / rat(2);
    final top = p.ceiling;
    expect(
      n.length(MemberKind.cable),
      (top - mid(panel)) +
          (top - mid(outlet)) +
          (panel.at.x - outlet.at.x).abs() +
          (panel.at.y - outlet.at.y).abs(),
    );
    expect(n.notes.where((x) => x.$1 == Trade.electrical), isEmpty);
  });

  test('tout reste parallèle aux axes et ne dépend que du plan', () {
    var p = empty;
    for (final (t, x, y) in [
      ('panel', 1, 0), ('water_main', 1, 12), ('water_heater', 3, 12), //
      ('soil_stack', 5, 12), ('vanity', 9, 12), ('toilet', 13, 12),
      ('washer', 17, 12), ('dryer', 19, 6), ('furnace', 1, 6),
      ('floor_register', 8, 1), ('ceiling_register', 10, 6),
      ('return_grille', 14, 0), ('heat_pump', 17, 0), ('exhaust_fan', 12, 9),
      ('heat_pump_outdoor', 24, 4), ('radiator', 6, 0), ('boiler', 0, 3),
      ('recessed_light', 6, 6), ('ev_charger', 20, 10),
    ]) {
      p = put(p, t, x, y);
    }
    final a = networksOf(p), b = networksOf(p);
    expect(a.notes, isEmpty);
    expect(
      a.runs.map((r) => (r.kind, r.a, r.b, r.za, r.zb)),
      b.runs.map((r) => (r.kind, r.a, r.b, r.za, r.zb)),
    );
    for (final r in a.runs) {
      final d = [
        r.a.x != r.b.x,
        r.a.y != r.b.y,
        r.za != r.zb,
      ].where((x) => x).length;
      expect(d, 1, reason: '${r.kind}');
    }
    for (final k in [
      MemberKind.cable, MemberKind.pipeCold, MemberKind.pipeHot, //
      MemberKind.drain, MemberKind.duct, MemberKind.ductReturn,
      MemberKind.exhaust, MemberKind.refrigerant, MemberKind.hydronic,
    ]) {
      expect(a.length(k), greaterThan(Rational.zero), reason: k.name);
    }
    final m = structureModel(
      p,
      Params.validate(framingCommonParams, const {}),
      layers: {
        StructureLayer.electrical,
        StructureLayer.plumbing,
        StructureLayer.hvac,
      },
    );
    expect(m.count(MemberKind.duct), greaterThan(0));

    // Métré : même longueur que le tracé, jamais certifié.
    final r = runOnPlan(
      networkCalculators[Trade.plumbing]!,
      p,
      p.rooms.keys,
      const {},
    );
    expect(r.status, ResultStatus.nonCertified);
    expect(
      r.lines.firstWhere((l) => l.materialId == 'net.pipeCold').net.si,
      a.length(MemberKind.pipeCold),
    );
    expect(anyCalculator('net_hvac').id, 'net_hvac');
  });

  test('plan sans appareil : calcul refusé avec un motif', () {
    expect(
      () => runOnPlan(
        networkCalculators[Trade.hvac]!,
        empty,
        empty.rooms.keys,
        const {},
      ),
      throwsA(isA<EngineException>()),
    );
  });

  test('objets posés dehors : comptés pour la maison, pas pour une pièce', () {
    var p = put(empty, 'car', -30, -30).addRectangle(
      name: 'Autre',
      origin: Pt(ft(40).si, rat(0)),
      length: ft(10),
      width: ft(10),
      height: ft(8),
      thickness: Quantity.of(6, Unit.inch),
    );
    p = put(p, 'sofa', 10, 6);
    int lines(Iterable<String> rooms) =>
        runOnPlan(furnishings, p, rooms, const {}).lines.length;
    expect(lines(p.rooms.keys), 2);
    expect(lines([p.rooms.keys.first]), 1);
  });

  test('objets extérieurs posés hors des pièces', () {
    for (final t in itemCatalog.where(
      (t) => t.category == ItemCategory.outdoor && t.mount != Mount.wall,
    )) {
      final p = put(empty, t.id, -30, -30);
      expect(p.items.values.single.at.x, lessThan(Rational.zero), reason: t.id);
    }
  });

  group('entre les étages', () {
    Building house(Plan down, Plan up) =>
        Building([('a', 'Rez-de-chaussée', down), ('b', 'Étage', up)]);
    Rational mid(Item i) => i.elevation + i.height / rat(2);

    test('câble : le panneau du bas dessert l’étage, longueur exacte', () {
      final down = put(empty, 'panel', 2, 0);
      final up = put(empty, 'outlet', 10, 0);
      final nets = houseNetworks(house(down, up));
      final panel = down.items.values.single, outlet = up.items.values.single;
      final total =
          nets[0].length(MemberKind.cable) + nets[1].length(MemberKind.cable);
      // Hauteur entre le panneau et le plafond du haut, trajet au plafond,
      // puis descente vers la prise.
      expect(
        total,
        (down.storeyHeight + up.ceiling - mid(panel)) +
            (panel.at.x - outlet.at.x).abs() +
            (panel.at.y - outlet.at.y).abs() +
            (up.ceiling - mid(outlet)),
      );
      expect(nets[1].notes, isEmpty);
      // Chaque niveau ne compte que ce qui le traverse.
      expect(nets[0].length(MemberKind.cable), down.storeyHeight - mid(panel));
    });

    test('la vue d’un plan et celle de la maison concordent', () {
      final down = put(
        put(put(empty, 'panel', 2, 0), 'water_main', 4, 6),
        'soil_stack',
        6,
        6,
      );
      final up = put(put(empty, 'vanity', 10, 12), 'outlet', 15, 0);
      final h = house(down, up), nets = houseNetworks(h);
      for (final (i, id, plan) in [(0, 'a', down), (1, 'b', up)]) {
        final n = networksOf(plan, within: Storeys.of(h, id, plan));
        for (final k in MemberKind.values) {
          expect(n.length(k), nets[i].length(k), reason: '$id ${k.name}');
        }
      }
      expect(nets[1].length(MemberKind.pipeCold), greaterThan(Rational.zero));
      expect(nets[0].length(MemberKind.drain), greaterThan(Rational.zero));
      // Seul le chauffe-eau manque dans toute la maison.
      expect(nets[1].notes.length, 1);
    });

    test('colonnes continues : aucun vide entre deux niveaux', () {
      final h = house(
        put(empty, 'water_main', 4, 6),
        put(empty, 'toilet', 10, 6),
      );
      final nets = houseNetworks(h);
      final spans = [
        for (var i = 0; i < 2; i++)
          for (final r in nets[i].runs)
            if (r.vertical && r.kind == MemberKind.pipeCold)
              (r.a, r.za + h.levels[i].base, r.zb + h.levels[i].base),
      ];
      final top = h.levels[1].base;
      final crossing = spans.where((s) => s.$2 <= top && s.$3 >= top).toList();
      expect(crossing.map((s) => s.$1).toSet().length, 1);
    });

    test('plan à part ou seul : même résultat qu’avant', () {
      final p = put(put(empty, 'panel', 2, 0), 'outlet', 10, 0);
      final h = Building([('a', 'A', p)]);
      expect(
        networksOf(p, within: Storeys.of(h, 'a', p)).length(MemberKind.cable),
        networksOf(p).length(MemberKind.cable),
      );
      expect(Storeys.of(h, 'x', p), isNull);
    });
  });
}
