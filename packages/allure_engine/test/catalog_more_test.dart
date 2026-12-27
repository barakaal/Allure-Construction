import 'dart:io';
import 'dart:math' as math;

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import '../tool/hypotheses.dart' show hypothesesDoc;
import '../tool/rules_audit.dart' show rulesAudit, rulesUsers;
import 'catalog_test.dart' show ft, inch, n, run, sf;
import 'plan_test.dart' show door, rect, wallT, window;
import 'quantity_test.dart' show throwsCode;

Quantity cf(Object v) => Quantity.of(v, Unit.cubicFoot);

void main() {
  final concrete = {
    'thickness': inch(8),
    'footingWidth': inch(20),
    'footingHeight': inch(8),
    'slab': inch(4),
    'base': inch(6),
  };

  Storeys house(Plan p) => Storeys.of(Building([('a', 'A', p)]), 'a', p)!;

  group('sous-sol', () {
    final quick = {
      ...concrete,
      'length': ft(40),
      'height': ft(8),
      'area': sf(96),
      'openings': sf(12),
    };
    test('cas calculé à la main', () {
      final r = run('foundation', quick);
      // 40 × 20/12 × 8/12; (320 − 12) × 8/12; 96 × 4/12; 96 × 6/12.
      expect(r.line('concrete.footing').net, cf('400/9'));
      expect(r.line('concrete.wall').net, cf('616/3'));
      expect(r.line('concrete.slab').net, cf(32));
      expect(r.line('aggregate.volume').net, cf(48));
      // 2 × 40 × (8 + 8/12); (40 + 4 × 8/12) × 8; 40 + 4 × 20/12.
      expect(r.line('concrete.formwork').net, sf('2080/3'));
      expect(r.line('foundation.coating').net, sf('1024/3'));
      expect(r.line('foundation.drain').net, ft('140/3'));
      expect(r.status, ResultStatus.nonCertified);
    });
    test('rien n’est supposé : dimensions du béton obligatoires', () {
      for (final k in ['thickness', 'footingWidth', 'footingHeight']) {
        expect(
          () => run('foundation', {...quick}..remove(k)),
          throwsCode('missing_param'),
        );
      }
      final r = run('foundation', {...quick, 'slab': null, 'base': null});
      expect(
        r.lines.map((l) => l.materialId),
        isNot(contains('concrete.slab')),
      );
      expect(
        () => run('foundation', {...quick, 'footingWidth': inch(6)}),
        throwsCode('out_of_range'),
      );
      expect(
        () => run('foundation', {...quick, 'openings': sf(400)}),
        throwsCode('openings_exceed_area'),
      );
    });
    test('mesures prises sur le plan, refend non compté', () {
      final one = rect(), wall = one.walls.keys.first;
      final p = window(one, wall);
      final r = runOnPlan(
        calculatorById('foundation'),
        p,
        p.rooms.keys,
        concrete,
        within: house(p),
      );
      // Axe : 2 × (10 + 12) + 4 × 4,5 po; dalle : 10 × 12.
      final axis = ft(44) + wallT.scale(rat(4));
      expect(r.line('concrete.footing').net, axis * inch(20) * inch(8));
      expect(r.line('concrete.wall').net, (axis * ft(8) - sf(12)) * inch(8));
      expect(r.line('concrete.slab').net, sf(120) * inch(4));

      final two = one.addAdjacent(
        wallId: one.walls.keys.toList()[1],
        name: 'B',
        depth: ft(8),
        thickness: wallT,
      );
      final t = shellTakeoff(house(two).house, 0);
      // Un seul contour : 10 + 8 + une cloison de 4,5 po, sur 12.
      expect(t.outerCorners, 4);
      expect(
        t.axis,
        (ft(18) + wallT.scale(rat(2)) + ft(12) + wallT).scale(rat(2)),
      );
      expect(t.slab, (ft(18) + wallT) * ft(12));
    });
    test('proposé au niveau le plus bas, jamais compté d’office', () {
      final p = rect();
      final s = materialSpecs(
        p,
        within: house(p),
      ).singleWhere((s) => s.key == 'foundation');
      expect(s.preset, isFalse);
      expect([
        for (final x in specParams(s)) x.key,
      ], isNot(anyElement(isIn(['length', 'height', 'area', 'openings']))));
    });
  });

  group('extérieur', () {
    test('coins et moulures : tour des ouvertures sans seuil de porte', () {
      var p = rect();
      final [south, east, ...] = p.walls.keys.toList();
      p = window(door(p, south), east);
      final r = runOnPlan(
        calculatorById('siding_trim'),
        p,
        p.rooms.keys,
        const {},
        within: house(p),
      );
      expect(r.line('siding.corner.outside').net, ft(32));
      expect(
        r.lines.map((l) => l.materialId),
        isNot(contains('siding.corner.inside')),
      );
      // Porte 3 × 7 : 17; fenêtre 3 × 4 : 14.
      expect(r.line('siding.jtrim').net, ft(31));
      // Contour extérieur moins la porte.
      expect(
        r.line('siding.starter').net,
        ft(44) + wallT.scale(rat(8)) - ft(3),
      );
    });

    Plan roofed(RoofType t) {
      final q = Plan.empty.addRectangle(
        name: 'A',
        length: ft(24),
        width: ft(16),
        height: ft(8),
        thickness: wallT,
      );
      return q.updateShell(q.shell.copyWith(roof: () => RoofSpec.standard(t)));
    }

    test('faîtes et arêtiers égaux à la géométrie du toit', () {
      const over = .4064;
      final l = (ft(24) + wallT.scale(rat(2))).si.toDouble() + 2 * over;
      final w = (ft(16) + wallT.scale(rat(2))).si.toDouble() + 2 * over;
      final gable = roofEdges(roofModel(roofed(RoofType.gable))!);
      expect(gable.ridge, closeTo(l, 1e-6));
      expect(gable.valley, 0);
      // Quatre versants, pente 6/12 : faîte L − l, arêtiers l/2 × √(2 + p²).
      final hip = roofEdges(roofModel(roofed(RoofType.hip))!);
      expect(hip.ridge, closeTo(l - w + 4 * w / 2 * math.sqrt(2 + .25), 1e-6));
      expect(hip.valley, 0);
      expect(roofEdges(roofModel(roofed(RoofType.shed))!).ridge, 0);
    });
    test('maison en L : une noue apparaît', () {
      final a = roofed(RoofType.hip);
      final p = a.addAdjacent(
        wallId: a.walls.keys.first,
        name: 'B',
        depth: ft(12),
        length: ft(12),
        thickness: wallT,
      );
      final e = roofEdges(roofModel(p)!);
      // Aile de même pente : chaque noue monte du coin rentrant au faîte de
      // l'aile, soit sa demi-largeur × √(2 + p²). Une rive étant alignée sur la
      // maison, une seule noue existe.
      final half = (ft(12) + wallT.scale(rat(2))).si.toDouble() / 2 + .4064;
      expect(e.valley, closeTo(half * math.sqrt(2.25), 1e-3));
      expect(shellTakeoff(house(p).house, 0).innerCorners, greaterThan(0));
    });
    test('bordures : longueurs du plan, achat par paquet', () {
      final p = roofed(RoofType.gable), roof = roofModel(p)!;
      final r = runOnPlan(calculatorById('roof_edges'), p, p.rooms.keys, {
        'capCoverage': ft(20),
        'edgeStock': ft(10),
      }, within: house(p));
      expect(
        r.line('roof.dripedge').net,
        Quantity(roof.eaves + roof.rakes, Dimension.linear),
      );
      // 24,75 pi + 2 débords de 16 po = 27,42 pi, + 10 % : deux paquets.
      expect(r.line('roof.cap').packages, 2);
    });
    test('charpente de terrasse : 16 pi à 16 po, poutre de deux plis', () {
      final r = run('deck_framing', {
        'length': ft(16),
        'span': ft(12),
        'spacing': inch(16),
        'beams': n(1),
        'plies': n(2),
        'posts': n(3),
        'postLength': ft(4),
        'waste': Quantity.of(0, Unit.percent),
      });
      // 13 solives de 12 pi + 2 rives de 16 pi.
      expect(r.line('deck.joist').net, ft(13 * 12 + 32));
      expect(r.line('deck.beam').net, ft(32));
      expect(r.line('deck.post').net, ft(12));
      expect(r.status, ResultStatus.nonCertified);
    });
    test('descentes et coudes', () {
      final r = run('downspouts', {
        'count': n(3),
        'height': ft(10),
        'elbows': n(2),
        'stock': ft(10),
      });
      // 30 pi + 5 % en longueurs de 10 pi.
      expect(r.line('eaves.downspout').packages, 4);
      expect(r.line('eaves.elbow').net, n(6));
    });
  });

  test(
    'colle, ruban et scellant : achat seulement si le rendement est donné',
    () {
      final a = run('adhesive', {'area': sf(120), 'coverage': sf(50)});
      expect(a.lines.single.packages, 3); // 132 ÷ 50
      expect(run('adhesive', {'area': sf(120)}).lines.single.packages, isNull);
      final s = run('sealing', {
        'length': ft(100),
        'tapeRoll': ft(60),
        'bead': ft(40),
      });
      expect(s.line('insulation.tape').packages, 2);
      expect(s.line('insulation.sealant').packages, isNull);
    },
  );

  test('chaque famille du catalogue a un calcul; revue à jour', () {
    final families = {for (final c in catalog) c.family};
    expect(
      families,
      containsAll(Family.values.where((f) => f != Family.furnishing)),
    );
    expect(
      File('../../docs/HYPOTHESES.md').readAsStringSync(),
      hypothesesDoc(),
      reason: 'dart run tool/hypotheses.dart',
    );
  });

  test('audit des règles à jour; aucun calcul ne dépend d’une règle', () {
    expect(rulesUsers(), isEmpty);
    expect(
      File('../../docs/AUDIT-REGLES.md').readAsStringSync(),
      rulesAudit(),
      reason: 'dart run tool/rules_audit.dart',
    );
  });
}
