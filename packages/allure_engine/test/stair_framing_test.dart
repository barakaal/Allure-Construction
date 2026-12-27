import 'dart:convert';
import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

void main() {
  Quantity ft(num v) => Quantity.of(v, Unit.foot);
  final p = Params.validate(framingCommonParams, const {});
  final base = Plan.empty.addRectangle(
    name: 'Pièce',
    length: ft(24),
    width: ft(20),
    height: ft(8),
    thickness: Quantity.of(6, Unit.inch),
  );

  Plan withStairs(String type, {int? stringers = 3, int angle = 0}) {
    final i = newItem(
      itemType(type),
      base,
    ).copyWith(at: Pt.of(3, 3), angle: rat(angle), stringers: () => stringers);
    return base.addItem(i);
  }

  StructureModel model(Plan plan) =>
      structureModel(plan, p, layers: {StructureLayer.stairs});
  Item only(Plan plan) => plan.items.values.single;

  /// Volume signé et somme des normales : nulle si la surface est fermée.
  (double, V3) solid(Iterable<Face3> faces) {
    var volume = 0.0, sum = const V3(0, 0, 0);
    for (final f in faces) {
      final q = f.points;
      volume += q.first.dot(f.normal) / 6;
      sum = sum + f.normal;
    }
    return (volume, sum);
  }

  for (final type in ['stairs', 'stairs_l', 'stairs_u']) {
    test('$type : pièces fermées, dans l’emprise et sous l’étage', () {
      for (final angle in [0, 90, 37]) {
        final plan = withStairs(type, angle: angle), m = model(plan);
        final i = only(plan), box = ItemFrame(i);
        expect(m.warnings, isEmpty);
        final (flights, landing) = stairFlights(i);
        final treads = flights.fold(0, (s, f) => s + f.treads);
        // Le palier remplace une marche.
        expect(treads + (landing == null ? 0 : 1), stairRisers(i) - 1);
        expect(m.count(MemberKind.tread), treads);
        expect(m.count(MemberKind.riser), treads);
        expect(m.count(MemberKind.stringer), 3 * flights.length);
        expect(m.count(MemberKind.stairHanger), flights.length);
        expect(m.count(MemberKind.landingPost), landing == null ? 0 : 4);
        final byRef = <String, List<Face3>>{};
        for (final f in m.faces) {
          byRef.putIfAbsent(f.ref!, () => []).add(f);
        }
        expect(byRef.keys.toSet(), m.parts.keys.toSet());
        for (final e in byRef.entries) {
          final (v, sum) = solid(e.value);
          final what = '$angle° ${m.parts[e.key]!.kind.name}';
          expect(v, greaterThan(1e-5), reason: what);
          expect(math.sqrt(sum.dot(sum)), lessThan(1e-9), reason: what);
          for (final q in e.value.expand((f) => f.points)) {
            expect(q.z, greaterThan(-1e-9), reason: what);
            expect(q.z, lessThan(i.height.toDouble() + 1e-9), reason: what);
            // Seul le nez de marche dépasse, d'un pouce.
            expect(box.contains(q.x, q.y, .0255), isTrue, reason: what);
          }
        }
      }
    });
  }

  test('droit : limon mesuré à la main', () {
    var plan = withStairs('stairs');
    // 14 contremarches de 200 mm, 13 marches de 250 mm.
    plan = plan.updateItem(
      only(plan).copyWith(
        height: rat('2.8'),
        depth: rat('3.25'),
        width: rat('0.9'),
        steps: () => 14,
      ),
    );
    final i = only(plan), m = model(plan);
    final slope = math.sqrt(.25 * .25 + .2 * .2);
    expect(stringerThroat(i), closeTo(.28575 - .25 * .2 / slope, 1e-9));
    // Du pied, à 19,05 mm du départ, jusqu'au bout sous la dernière marche.
    final high = ((3.25 - .01905) * .25 + (2.6 - .0254) * .2) / slope;
    final low = .01905 * .25 / slope;
    final drawn = m.length(MemberKind.stringer).si.toDouble() / 3;
    expect(drawn, closeTo(high - low, 1e-6));
    expect(m.length(MemberKind.tread).si.toDouble(), closeTo(13 * .9, 1e-6));
  });

  test('matériaux : pièces comptées, objet acheté retiré', () {
    Map<String, MaterialSpec> specs(Plan p) => {
      for (final s in materialSpecs(p)) s.key: s,
    };
    final loose = withStairs('stairs_l', stringers: null);
    expect(specs(loose), isNot(contains('stair_framing')));
    expect(
      specs(loose)['furnishings']!.run(loose).line('item.stairs_l').packages,
      1,
    );

    final plan = withStairs('stairs_l'), i = only(plan);
    final spec = specs(plan)['stair_framing']!;
    expect(spec.preset, isTrue);
    final r = spec.run(plan), m = model(plan);
    expect(r.status, ResultStatus.nonCertified);
    expect(r.line('framing.stringer.2x12').net, m.length(MemberKind.stringer));
    expect(r.line('framing.stair.tread').net, m.length(MemberKind.tread));
    expect(r.line('framing.stair.panel').net, stairPanels(i));
    final treads = m.count(MemberKind.tread);
    expect(
      r.line('nail.stairs').net,
      Quantity.count(treads * 3 * 2 * 2 + 6 * 4),
    );
    expect(
      () => specs(plan)['furnishings']!.run(plan),
      throwsA(predicate((e) => e is EngineException && nothingToCount(e))),
    );
    // Un limon de plus se retrouve aussitôt dans la liste.
    final more = plan.updateItem(i.copyWith(stringers: () => 4));
    expect(
      spec.run(more).line('framing.stringer.2x12').net,
      greaterThan(r.line('framing.stringer.2x12').net),
    );
  });

  test('sauvegarde : option gardée, anciens plans intacts', () {
    final plan = withStairs('stairs');
    final j = jsonDecode(jsonEncode(plan.toJson())) as Map<String, Object?>;
    expect(only(Plan.fromJson(j)).stringers, 3);
    final item = ((j['items']! as List).single as Map);
    item.remove('stringers');
    expect(only(Plan.fromJson(j)).stringers, isNull);
    expect(model(Plan.fromJson(j)).parts, isEmpty);
    item['stringers'] = 1;
    expect(() => Plan.fromJson(j), throwsFormatException);
  });

  test('trop raide : refusé avec une explication; colimaçon : objet', () {
    var plan = withStairs('stairs');
    plan = plan.updateItem(only(plan).copyWith(steps: () => 3, depth: rat(3)));
    expect(stringerThroat(only(plan)), lessThan(0));
    expect(model(plan).parts, isEmpty);
    expect(model(plan).warnings, isNotEmpty);
    expect(canFrameStairs('stairs_spiral'), isFalse);
    expect(model(withStairs('stairs_spiral')).parts, isEmpty);
  });

  test('limons proposés d’après la largeur', () {
    Item wide(String w) => only(withStairs('stairs')).copyWith(width: rat(w));
    expect(defaultStringers(wide('0.6')), 2);
    expect(defaultStringers(wide('0.914')), 3);
    expect(defaultStringers(wide('1.3')), 4);
  });
}
