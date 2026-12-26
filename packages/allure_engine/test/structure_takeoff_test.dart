import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity ft(Object v) => Quantity.of(v, Unit.foot);

void main() {
  Plan house({RoofType? roof, String? floor, LevelRole? role}) {
    var p = Plan.empty.addRectangle(
      name: 'Pièce',
      length: ft(32),
      width: ft(24),
      height: ft(8),
      thickness: Quantity.of(6, Unit.inch),
    );
    if (floor != null) p = p.updateRoom(p.rooms.keys.single, floor: floor);
    return p.updateShell(
      p.shell.copyWith(
        role: role,
        roof: () => roof == null ? null : RoofSpec.standard(roof),
      ),
    );
  }

  Map<String, MaterialSpec> specs(Plan p, [Storeys? s]) => {
    for (final m in materialSpecs(p, within: s))
      if (structureCalculators.containsKey(m.key)) m.key: m,
  };
  Storeys at(Plan p, {Plan? above}) => Storeys.of(
    Building([('a', 'A', p), if (above != null) ('b', 'B', above)]),
    'a',
    p,
  )!;

  test('solives : pièces de la vue structure, une à une', () {
    final p = house();
    final r = specs(p)['floor_framing']!.run(p);
    final m = structureModel(
      p,
      Params.validate(framingCommonParams, const {}),
      layers: {StructureLayer.floor},
    );
    var drawn = Quantity.zero(Dimension.linear);
    for (final k in [
      MemberKind.joist,
      MemberKind.rimJoist,
      MemberKind.bridging,
    ]) {
      drawn = drawn + m.length(k);
    }
    expect(r.line('framing.joist.2x10').net, drawn);
    // 32 pi aux 16 po : 23 solives entre les rives, plus celle de fin.
    expect(m.count(MemberKind.joist), inInclusiveRange(23, 24));
    // Aux axes des murs : 32,5 × 24,5 pi, plus 5 %, en panneaux de 32 pi².
    expect(
      r.line('framing.subfloor').net,
      Quantity.of('3185/4', Unit.squareFoot),
    );
    expect(r.line('framing.subfloor').packages, 27);
    expect(r.status, ResultStatus.nonCertified);
  });

  test('ni solives au sous-sol, ni sur une dalle', () {
    expect(
      specs(house(role: LevelRole.basement)),
      isNot(contains('floor_framing')),
    );
    expect(specs(house(floor: 'concrete')), isNot(contains('floor_framing')));
    final slab = house(floor: 'concrete');
    expect(
      specs(slab)['nails']!.run(slab).lines.map((l) => l.materialId),
      isNot(contains('nail.51')),
    );
  });

  test('chevrons : longueur des poutres dessinées, sous le seul toit', () {
    final p = house(roof: RoofType.gable), s = at(p);
    final r = specs(p, s)['roof_framing']!.run(p, within: s);
    final beams = roofBeams(s.house.roof(0)!, ft('4/3').si.toDouble());
    final sum = beams
        .where((b) => b.kind == MemberKind.rafter)
        .fold(0.0, (n, b) => n + b.length);
    expect(r.line('framing.rafter.2x6').net.si.toDouble(), closeTo(sum, 1e-3));
    expect(r.lines.map((l) => l.materialId), contains('framing.ceiling.2x6'));
    expect(specs(house()), isNot(contains('roof_framing')));

    // Couvert par un étage : aucun toit à charpenter.
    final under = at(p, above: house());
    expect(
      () => specs(p, under)['roof_framing']!.run(p, within: under),
      throwsA(isA<EngineException>().having(nothingToCount, 'rien', isTrue)),
    );
  });

  test('toit plat : des solives, aucun chevron', () {
    final p = house(roof: RoofType.flat), s = at(p);
    final ids = specs(
      p,
      s,
    )['roof_framing']!.run(p, within: s).lines.map((l) => l.materialId);
    expect(ids, contains('framing.ceiling.2x6'));
    expect(ids, isNot(contains('framing.rafter.2x6')));
  });

  test('clous : comptés par longueur, avec le toit en plus', () {
    final bare = house(), p = house(roof: RoofType.gable), s = at(p);
    final a = specs(bare)['nails']!.run(bare);
    final b = specs(p, s)['nails']!.run(p, within: s);
    // Quatre clous de 63 mm par bout de montant.
    expect(a.line('nail.63').net.si.toBigInt() % BigInt.from(8), BigInt.zero);
    expect(b.line('nail.63').net, a.line('nail.63').net);
    final rafters = roofBeams(
      s.house.roof(0)!,
      ft('4/3').si.toDouble(),
    ).where((x) => x.kind == MemberKind.rafter).length;
    expect(
      (b.line('nail.82').net - a.line('nail.82').net).si,
      greaterThanOrEqualTo(Rational.fromInt(rafters * 6)),
    );
    // 25 panneaux × (2 bouts × 9 + 5 solives × 5).
    expect(a.line('nail.51').net, Quantity.count(25 * 43));
  });

  test('prix : une boîte de clous est ramenée au clou', () {
    final p = house();
    final item = groupPurchases({'x': specs(p)['nails']!.run(p)})
        .firstWhere((i) => i.key.startsWith('nail.82'));
    final q = webPricesFor(item, Region.qc).single.$2;
    expect(
      q.costOf(item),
      roundTo(rat('74.99') * Rational.fromInt(item.orderCount!) / rat(3000), 2),
    );
  });
}
