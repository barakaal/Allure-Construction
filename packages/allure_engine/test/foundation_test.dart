import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'building_test.dart' show box, poly, roofed;

/// Vide sanitaire aux mesures rondes, sur un contour de 10 × 8 m.
FoundationSpec spec(FoundationType t) => FoundationSpec.standard(t).copyWith(
  exposed: rat('6/10'),
  depth: rat('15/10'),
  wall: rat('2/10'),
  footingWidth: rat('5/10'),
  footingHeight: rat('2/10'),
  slab: rat('1/10'),
  gravel: rat('15/100'),
  floor: rat('3/10'),
  clearance: rat('6/10'),
  sideSlope: rat(1),
  spacing: rat(3),
);

Plan on(Plan p, FoundationSpec f, {LevelRole role = LevelRole.storey}) =>
    p.updateShell(p.shell.copyWith(role: role, foundation: () => f));

FoundationModel model(FoundationType t, [Plan? p]) =>
    foundationModel(on(p ?? box(10, 8), spec(t)))!;

/// Volume enfermé par les faces de [kinds] : elles doivent le fermer.
double inside(FoundationModel m, Set<MemberKind> kinds) {
  var v = 0.0;
  for (final x in m.parts()) {
    if (!kinds.contains(x.kind)) continue;
    for (final f in x.faces) {
      for (var i = 1; i + 1 < f.length; i++) {
        v += f[0].dot(f[i].cross(f[i + 1])) / 6;
      }
    }
  }
  return v;
}

Storeys at(List<Plan> plans, int i) {
  final b = Building([for (final (k, p) in plans.indexed) ('$k', '$k', p)]);
  return Storeys.of(b, '$i', plans[i])!;
}

EstimateResult run(String id, Plan p, [Map<String, Object?> v = const {}]) =>
    runOnPlan(anyCalculator(id), p, p.rooms.keys, v, within: at([p], 0));

void main() {
  test('vide sanitaire : chaque quantité refaite à la main', () {
    final m = model(FoundationType.crawl);
    expect(m.bottom, rat('-21/10'));
    expect(m.wallHeight, rat('16/10'));
    // Semelle : 10,3 × 8,3 − 9,3 × 7,3 = 17,6 m², sur 20 cm.
    expect(m.footingVolume, rat('352/100'));
    // Mur : 10 × 8 − 9,6 × 7,6 = 7,04 m², sur 1,6 m.
    expect(m.wallVolume, rat('11264/1000'));
    expect(m.slabVolume, rat(0));
    expect(m.drain, rat('372/10'));
    expect(m.coating, rat('468/10'));
    // Tronc : 11,5 × 9,5 en bas, 13 × 11 au milieu, 14,5 × 12,5 en haut.
    expect(m.excavation, rat('215625/1000'));
    expect(m.backfill, rat('94527/1000'));
  });

  test('le dessin 3D enferme exactement le béton compté', () {
    var low = box(10, 8);
    for (final w in low.walls.keys.toList().take(3)) {
      low = low.addOpening(
        wallId: w,
        kind: OpeningKind.window,
        offset: Quantity.of(2, Unit.metre),
        width: Quantity.of(1, Unit.metre),
        height: Quantity.of('1/2', Unit.metre),
        sill: Quantity.of('3/2', Unit.metre),
      );
    }
    final l = poly([(0, 0), (9, 0), (9, 4), (4, 4), (4, 9), (0, 9)]);
    for (final m in [
      for (final t in FoundationType.values) ...[
        if (t != FoundationType.full) ...[model(t), model(t, l)],
      ],
      foundationModel(
        on(low, spec(FoundationType.full), role: LevelRole.basement),
      )!,
    ]) {
      if (!m.type.posts) {
        expect(
          inside(m, {MemberKind.footing, MemberKind.foundationWall}),
          closeTo((m.footingVolume + m.wallVolume).toDouble(), 1e-6),
          reason: m.type.name,
        );
      }
      expect(
        inside(m, {MemberKind.concreteSlab}),
        closeTo(m.slabVolume.toDouble(), 1e-6),
        reason: m.type.name,
      );
      for (final f in m.faces(above: m.grade.toDouble())) {
        expect(f.points.every((v) => v.z >= m.grade.toDouble() - 1e-6), isTrue);
      }
    }
  });

  test('sous-sol : profondeur déduite, murs coulés et non charpentés', () {
    final p = on(
      box(10, 8),
      spec(FoundationType.crawl),
      role: LevelRole.basement,
    );
    final m = foundationModel(p)!;
    expect(m.type, FoundationType.full);
    // 2,4 m de plafond + plancher − 0,6 m hors sol + dalle + semelle.
    expect(m.depth, p.storeyHeight - rat('6/10') + rat('3/10'));
    expect(m.wallVolume, rat('704/100') * rat('25/10'));
    expect(
      () => run('wall_framing', p),
      throwsA(isA<EngineException>().having(nothingToCount, 'rien', isTrue)),
    );
    final s = structureModel(
      p,
      Params.validate(framingCommonParams, const {}),
      layers: {StructureLayer.walls, StructureLayer.foundation},
    );
    expect(s.count(MemberKind.stud), 0);
    expect(s.count(MemberKind.foundationWall), 4);
    expect(s.count(MemberKind.rebar), greaterThan(20));
  });

  test('gel : seulement ce que l’utilisateur inscrit', () {
    bool warns(Rational? frost) => foundationModel(
      on(
        box(10, 8),
        spec(FoundationType.frostWall).copyWith(frost: () => frost),
      ),
    )!.notes.any((n) => n.fr.contains('au-dessus du gel'));
    expect(warns(null), isFalse);
    expect(warns(rat('14/10')), isFalse);
    expect(warns(rat('16/10')), isTrue);
    expect(
      model(FoundationType.crawl).notes.map((n) => n.fr),
      anyElement(contains('Profondeur de gel inconnue')),
    );
  });

  test('piliers : coins, écart maximal et grille', () {
    final m = model(FoundationType.piers);
    // 9,8 m en 4 travées, 7,8 m en 3 : 14 au bord, 6 à l'intérieur.
    expect(m.posts, hasLength(20));
    expect(m.footingVolume, rat(20) * rat('5/100'));
    expect(
      run('foundation_build', m.plan).lines.map((l) => l.materialId),
      containsAll(['concrete.tube', 'concrete.wall']),
    );
    final screw = model(FoundationType.screws);
    expect(screw.concrete, rat(0));
    expect(run('foundation_build', screw.plan).lines.map((l) => l.materialId), [
      'foundation.screw_pile',
    ]);
  });

  test('listes automatiques : seulement ce que le dessin demande', () {
    Set<String> keys(Plan p) => {
      for (final s in materialSpecs(p, within: at([p], 0)))
        if (s.preset) s.key,
    };
    final bare = box(10, 8);
    expect(keys(bare).where(groundCalculators.containsKey), isEmpty);
    final mild = on(bare, spec(FoundationType.slab));
    expect(keys(mild), containsAll(['foundation_build', 'foundation_earth']));
    expect(keys(mild), isNot(contains('foundation_winter')));
    // Une dalle n'a pas de solives.
    expect(keys(mild), isNot(contains('floor_framing')));
    final cold = on(
      bare,
      spec(FoundationType.crawl).copyWith(winter: WinterMode.blankets, days: 5),
    );
    expect(keys(cold), containsAll(['foundation_winter', 'floor_framing']));
    final r = run('foundation_winter', cold);
    expect(r.line('winter.protection').net, Quantity.count(10));
    // Deux faces de mur et le dessus : (36 + 34,4) × 1,6 + 7,04.
    expect(r.line('winter.blanket').net.si, rat('1197/10') - rat('2/100'));
    expect(r.status, ResultStatus.nonCertified);
  });

  test('un étage ne porte pas de fondation', () {
    final p = on(box(10, 8), spec(FoundationType.slab));
    final w = at([p, p], 1);
    expect(w.house.levels[1].plan.shell.foundation, isNull);
    expect(w.house.grade, closeTo(-.6, 1e-9));
    expect(
      materialSpecs(p, within: w).map((s) => s.key),
      isNot(contains('foundation_build')),
    );
  });

  test('enregistrement : aller-retour, ancien plan, valeurs refusées', () {
    final p = on(
      roofed(box(10, 8), RoofType.gable),
      spec(FoundationType.crawl).copyWith(
        frost: () => rat('14/10'),
        foam: () => rat('5/100'),
        winter: WinterMode.shelter,
      ),
    );
    final q = p.updateShell(
      p.shell.copyWith(
        roof: () => p.shell.roof!.copyWith(
          framing: RoofFraming.trusses,
          ice: true,
          winter: true,
        ),
      ),
    );
    final j = jsonDecode(jsonEncode(q.toJson())) as Map<String, Object?>;
    final back = Plan.fromJson(j);
    expect(jsonEncode(back.toJson()), jsonEncode(q.toJson()));
    expect(back.shell.roof!.framing, RoofFraming.trusses);
    expect(box(4, 4).shell.foundation, isNull);
    ((j['shell']! as Map)['foundation'] as Map)['spacing'] = '1/1000';
    expect(() => Plan.fromJson(j), throwsFormatException);
    expect(
      () => on(box(4, 4), spec(FoundationType.slab).copyWith(wall: rat(0))),
      throwsA(isA<EngineException>()),
    );
  });

  group('fermes', () {
    Plan framed(RoofType t, RoofFraming f) {
      final p = roofed(box(10, 8), t);
      return p.updateShell(
        p.shell.copyWith(roof: () => p.shell.roof!.copyWith(framing: f)),
      );
    }

    test('en travers du faîte, une par entraxe, comptées par portée', () {
      final p = framed(RoofType.gable, RoofFraming.trusses);
      final t = roofTrusses(roofModel(p)!, outlines(p), .6);
      expect(t.length, greaterThanOrEqualTo(14));
      expect(t.map((x) => x.span).toSet(), hasLength(1));
      final r = run('roof_framing', p);
      final truss = r.lines.where((l) => l.materialId.startsWith('roof.truss'));
      expect(truss, hasLength(1));
      expect(r.lines.where((l) => l.materialId.contains('rafter')), isEmpty);
      expect(r.lines.where((l) => l.materialId.contains('ceiling')), isEmpty);
    });

    test('chaque type de toit donne des pièces sous la couverture', () {
      for (final t in [RoofType.shed, RoofType.gable, RoofType.hip]) {
        final p = framed(t, RoofFraming.trusses);
        final roof = roofModel(p)!;
        for (final x in roofTrusses(roof, outlines(p), .6)) {
          for (final b in x.beams) {
            for (final v in [...b.low, ...b.high]) {
              expect(v.z, lessThan(roof.height), reason: t.name);
            }
          }
        }
      }
    });

    test('cathédrale : chevrons sans solives de plafond', () {
      final r = run(
        'roof_framing',
        framed(RoofType.gable, RoofFraming.cathedral),
      );
      final ids = r.lines.map((l) => l.materialId).join(' ');
      expect(ids, contains('rafter'));
      expect(ids, isNot(contains('ceiling')));
      expect(r.warnings, contains(ridgeNotice));
    });

    test('membrane contre la glace : largeur mesurée sur la pente', () {
      final p = framed(RoofType.gable, RoofFraming.rafters);
      final q = p.updateShell(
        p.shell.copyWith(
          roof: () => p.shell.roof!.copyWith(ice: true, winter: true),
        ),
      );
      final r = run('roof_cold', q), roof = roofModel(q)!;
      // Débord 0,5 + mur 0,2 + 0,3 = 1 m à plat.
      expect(r.line('roof.ice').net.si, roof.eaves * roof.spec.factor);
      expect(r.line('winter.roof_tarp').net.si, roof.area);
    });
  });
}
