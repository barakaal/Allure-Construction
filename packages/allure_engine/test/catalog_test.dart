import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

import 'quantity_test.dart' show throwsCode;

Quantity ft(Object v) => Quantity.of(v, Unit.foot);
Quantity inch(Object v) => Quantity.of(v, Unit.inch);
Quantity sf(Object v) => Quantity.of(v, Unit.squareFoot);
Quantity n(int v) => Quantity.count(v);

EstimateResult run(String id, Map<String, Object?> v) =>
    calculatorById(id).run(v);

/// Entrées minimales valides pour chaque calculateur.
Map<String, Object?> sample(Calculator c) => {
  for (final p in c.params)
    p.key:
        p.initial ??
        (p.kind == ParamKind.count
            ? n(3)
            : Quantity.of(
                p.dimension == Dimension.linear && p.imperial == Unit.foot
                    ? 6
                    : 1,
                p.imperial,
              )),
};

void main() {
  group('cas de référence (ROADMAP) : pièce 10 × 12 × 8 pi', () {
    test('plancher +10 % : 132 pi², 7 boîtes de 20 pi²', () {
      final l = run('floor_covering', {
        'area': sf(120),
        'boxCoverage': sf(20),
      }).lines.single;
      expect(l.net, sf(120));
      expect(l.gross, sf(132));
      expect(l.packages, 7);
      expect(l.purchased, sf(140));
    });
    test('peinture deux couches : 1,823 gal US ≈ 6,90 L', () {
      final l = run('paint', {
        'area': sf(352),
        'openings': sf(33),
      }).lines.single;
      expect(formatRational(l.net.inUnit(Unit.usGallon), decimals: 3), '1.823');
      expect(formatRational(l.net.inUnit(Unit.litre), fixed: true), '6.90');
    });
    test('plinthes nettes 41 pi', () {
      final l = run('baseboard', {
        'perimeter': ft(44),
        'openings': ft(3),
        'waste': Quantity.of(0, Unit.percent),
        'stock': ft(8),
      }).lines.single;
      expect(l.net, ft(41));
      expect(l.packages, 6);
    });
    test('dalle de 4 po : 40 pi³ ≈ 1,133 m³', () {
      final l = run('concrete_slab', {
        'area': sf(120),
        'thickness': inch(4),
      }).lines.single;
      expect(l.net, Quantity.of(40, Unit.cubicFoot));
      expect(
        formatRational(l.net.inUnit(Unit.cubicMetre), decimals: 3),
        '1.133',
      );
      expect(l.packages, isNull, reason: 'aucun rendement de sac inventé');
    });
  });

  group('contrat commun', () {
    for (final c in catalog) {
      test('${c.id} : exécution, traçabilité, JSON', () {
        final r = c.run(sample(c));
        expect(r.lines, isNotEmpty);
        expect(r.version, c.version);
        expect(r.inputs.keys.toSet(), {for (final p in c.params) p.key});
        for (final l in r.lines) {
          expect(l.net.isNegative, isFalse);
          expect(l.gross >= l.net, isTrue);
          expect(l.purchased >= l.net, isTrue, reason: l.materialId);
          expect(l.formula.fr, isNotEmpty);
          expect(l.formula.en, isNotEmpty);
        }
        final json = jsonEncode(r.toJson());
        final back = EstimateResult.fromJson((jsonDecode(json) as Map).cast());
        expect(jsonEncode(back.toJson()), json);
        // Rejouer les entrées enregistrées redonne exactement le même résultat.
        expect(
          jsonEncode(c.run(Params.decodeValues(back.inputs)).toJson()),
          json,
        );
      });
      test('${c.id} : négatifs, unités et zéros refusés', () {
        for (final p in c.params.where((p) => p.kind == ParamKind.quantity)) {
          final s = sample(c);
          expect(
            () => c.run({...s, p.key: Quantity.of(-1, p.imperial)}),
            throwsCode('negative_quantity'),
          );
          expect(
            () => c.run({...s, p.key: Quantity.of(1, Unit.tonne)}),
            throwsCode('unit_mismatch'),
          );
          if (!p.allowZero) {
            expect(
              () => c.run({...s, p.key: Quantity.of(0, p.imperial)}),
              throwsCode('zero_quantity'),
            );
          }
        }
      });
    }
    test('identifiants uniques', () {
      expect({for (final c in catalog) c.id}.length, catalog.length);
    });
    test('paramètres manquants ou inconnus', () {
      expect(() => run('paint', {}), throwsCode('missing_param'));
      expect(() => run('paint', {'x': 1}), throwsCode('unknown_param'));
      expect(
        () => run('paint', {'area': sf(1), 'coats': Quantity.count('3/2')}),
        throwsCode('not_integer'),
      );
      expect(() => run('nope', {}), throwsCode('unknown_calculator'));
    });
    test('pertes zéro : brut = net', () {
      final l = run('floor_covering', {
        'area': sf(100),
        'waste': Quantity.of(0, Unit.percent),
        'boxCoverage': sf(20),
      }).lines.single;
      expect(l.gross, l.net);
      expect(l.packages, 5);
    });
    test('mêmes quantités en métrique et en impérial', () {
      final a = run('paint', {'area': sf(100), 'openings': sf(0)}).lines.single;
      final b = run('paint', {
        'area': Quantity.of('9.290304', Unit.squareMetre),
        'openings': Quantity.of(0, Unit.squareMetre),
      }).lines.single;
      expect(a.net, b.net);
    });
  });

  group('familles', () {
    test('gypse : ouvertures non déduites par défaut', () {
      final v = {
        'area': sf(352),
        'openings': sf(33),
        'waste': Quantity.of(0, Unit.percent),
      };
      expect(run('drywall', v).lines.single.packages, 11);
      expect(run('drywall', {...v, 'deduct': true}).lines.single.packages, 10);
      expect(
        () => run('drywall', {...v, 'openings': sf(400)}),
        throwsCode('openings_exceed_area'),
      );
    });
    test('gypse : vis comptées sur les feuilles achetées', () {
      final r = run('drywall', {
        'area': sf(100),
        'openings': sf(0),
        'screwsPerSheet': n(30),
        'screwsPerBox': n(100),
      });
      expect(r.line('drywall.sheet').packages, 4);
      expect(r.line('drywall.screw').net, n(120));
      expect(r.line('drywall.screw').packages, 2);
    });
    test('céramique : 12 × 12 po sans joint, 100 pi²', () {
      final v = {
        'area': sf(100),
        'tileLength': inch(12),
        'tileWidth': inch(12),
        'joint': inch(0),
        'tilesPerBox': n(15),
      };
      final l = run('tile', v).line('tile.unit');
      expect(l.net, n(100));
      expect(l.gross.si, rat(110));
      expect(l.packages, 8);
    });
    test('coulis : volume des joints', () {
      // Carreau 9 po + joint 1 po : 19 % de joints, 1 po d'épaisseur.
      final l = run('tile', {
        'area': Quantity.of(1, Unit.squareMetre),
        'tileLength': inch(9),
        'tileWidth': inch(9),
        'joint': inch(1),
        'tileThickness': inch(1),
      }).line('tile.grout');
      expect(l.net.inUnit(Unit.cubicMetre), rat('0.19') * rat('0.0254'));
    });
    test('cadrage de porte : 2 × hauteur + largeur par face', () {
      final l = run('casing', {
        'doors': n(1),
        'doorWidth': ft(3),
        'doorHeight': ft(7),
        'allowance': inch(0),
      }).lines.single;
      expect(l.net, ft(34));
      expect(
        l.packages,
        5,
        reason:
            '4 montants de 7 pi + 2 têtes de 3 pi dans des longueurs de 8 pi',
      );
    });
    test('toiture 12/12 : facteur √2', () {
      final l = run('roofing', {'area': sf(100), 'rise': n(12)}).lines.first;
      expect(
        formatRational(l.net.inUnit(Unit.squareFoot), decimals: 4),
        '141.4214',
      );
      expect(
        run('roofing', {'area': sf(100), 'rise': n(0)}).lines.first.net,
        sf(100),
      );
      expect(
        run('roofing', {
          'area': sf(100),
          'rise': n(5),
        }).lines.first.net.inUnit(Unit.squareFoot),
        rat('1300/12'),
      );
    });
    test('plafond suspendu 12 × 8 pi, module 2 × 4', () {
      final r = run('suspended_ceiling', {
        'length': ft(12),
        'width': ft(8),
        'waste': Quantity.of(0, Unit.percent),
      });
      expect(r.line('ceiling.tile.2x4').net, n(12));
      expect(r.line('ceiling.main').packages, 1);
      expect(r.line('ceiling.cross4').net, n(10));
      expect(r.line('ceiling.angle').net, ft(40));
    });
    test('platelage : dernière rangée sans espace', () {
      final r = run('decking', {
        'length': ft(12),
        'width': inch(23),
        'gap': inch('1/3'),
        'waste': Quantity.of(0, Unit.percent),
      });
      expect(r.lines.single.packages, 4);
    });
    test('fourrures : rangée finale comprise', () {
      expect(
        run('furring', {
          'run': ft(8),
          'span': ft(8),
          'waste': Quantity.of(0, Unit.percent),
        }).lines.single.packages,
        7,
      );
    });
    test('calculs sensibles marqués non certifiés', () {
      for (final id in [
        'wall_framing',
        'concrete_slab',
        'rebar',
        'stairs',
        'technical_run',
        'decking',
      ]) {
        final r = calculatorById(id).run(sample(calculatorById(id)));
        expect(r.status, ResultStatus.nonCertified);
        expect(r.warnings, contains(Calculator.nonCertifiedWarning));
      }
    });
  });

  group('ossature', () {
    FramingSpec wall(
      Quantity l, {
      List<FramingOpening> o = const [],
      int blocking = 0,
      Quantity? header,
    }) => FramingSpec(
      length: l,
      height: ft(8),
      spacing: inch(16),
      memberThickness: inch('3/2'),
      openings: o,
      blockingRows: blocking,
      headerDepth: header,
    );
    int common(Quantity l) => frameWall(wall(l)).count(MemberKind.stud);

    test('montants courants aux longueurs limites', () {
      expect(common(ft(8)), 7);
      expect(common(ft(12)), 10);
      expect(
        common(inch(97)),
        8,
        reason: 'sinon le dernier entraxe dépasserait 16 po',
      );
      expect(common(inch(99)), 8);
      expect(common(inch(16)), 2);
    });
    test('aucun montant ne se chevauche', () {
      for (var i = 20; i < 220; i += 7) {
        final s =
            frameWall(wall(inch(i))).members
                .where((m) => m.kind == MemberKind.stud)
                .toList()
              ..sort((a, b) => a.s0.compareTo(b.s0));
        expect(s.first.s0, rat(0));
        expect(s.last.s1, inch(i).si);
        for (var k = 1; k < s.length; k++) {
          expect(s[k].s0 >= s[k - 1].s1, isTrue, reason: '$i po');
          expect(
            s[k].s0 - s[k - 1].s1 <= inch('29/2').si,
            isTrue,
            reason: '$i po',
          );
        }
      }
    });
    test('fenêtre : poteaux, jambages, nains, appui', () {
      final f = frameWall(
        wall(
          ft(12),
          o: [
            FramingOpening(
              offset: ft(4),
              width: ft(3),
              height: ft(4),
              sill: ft(3),
            ),
          ],
          header: inch('15/2'),
        ),
      );
      expect(f.count(MemberKind.king), 2);
      expect(f.count(MemberKind.jack), 2);
      expect(f.count(MemberKind.header), 2);
      expect(f.pieces({MemberKind.header}).first, inch(39));
      expect(f.count(MemberKind.sill), 1);
      // Dessus et dessous : un à chaque bout, contre le poteau, puis les axes
      // à 64 et 80 po dans le vide de 48 à 84.
      List<Rational> at(bool below) => [
        for (final m in f.members)
          if (m.kind == MemberKind.cripple && (m.z0 < ft(3).si) == below) m.s0,
      ];
      expect(at(true), [
        for (final x in [48, '253/4', '317/4', '165/2']) inch(x).si,
      ]);
      expect(at(false), [
        for (final x in ['93/2', '253/4', '317/4', 84]) inch(x).si,
      ]);
      expect(f.pieces({MemberKind.jack}).first, inch('165/2'));
      expect(f.pieces({MemberKind.bottomPlate}), [ft(12)]);
      expect(f.warnings, isEmpty);
    });
    test('porte : lisse basse interrompue', () {
      final f = frameWall(
        wall(
          ft(12),
          o: [
            FramingOpening(
              offset: ft(4),
              width: ft(3),
              height: ft(7),
              sill: ft(0),
            ),
          ],
        ),
      );
      expect(f.pieces({MemberKind.bottomPlate}), [ft(4), ft(5)]);
      expect(f.count(MemberKind.sill), 0);
    });
    test('ouvertures invalides', () {
      FramingOpening o(Object at, {Object w = 3, Object h = 7}) =>
          FramingOpening(
            offset: ft(at),
            width: ft(w),
            height: ft(h),
            sill: ft(0),
          );
      expect(
        () => frameWall(wall(ft(12), o: [o(10)])),
        throwsCode('opening_outside_wall'),
      );
      expect(
        () => frameWall(wall(ft(12), o: [o(2), o(4)])),
        throwsCode('openings_overlap'),
      );
      expect(
        () => frameWall(wall(ft(12), o: [o(2, h: 8)])),
        throwsCode('opening_too_high'),
      );
      expect(frameWall(wall(ft(12), o: [o(0)])).warnings, isNotEmpty);
    });
    test('entretoises entre montants, hors ouvertures', () {
      final f = frameWall(wall(ft(8), blocking: 1));
      expect(f.count(MemberKind.blocking), 6);
      final g = frameWall(
        wall(
          ft(12),
          blocking: 1,
          o: [
            FramingOpening(
              offset: ft(4),
              width: ft(3),
              height: ft(7),
              sill: ft(0),
            ),
          ],
        ),
      );
      for (final b in g.members.where((m) => m.kind == MemberKind.blocking)) {
        expect(b.s1 <= ft(4).si || b.s0 >= ft(7).si, isTrue);
      }
    });
    test('achat : 8 pi sans ouverture', () {
      final r = run('wall_framing', {
        'length': ft(8),
        'corners': n(0),
        'waste': Quantity.of(0, Unit.percent),
      });
      expect(r.line('framing.2x4.studs').packages, 7);
      expect(r.line('framing.2x4.plates').net, ft(24));
      expect(r.lines.length, 2);
      expect(
        () => run('wall_framing', {'length': ft(8), 'height': ft(9)}),
        throwsCode('piece_too_long'),
      );
      expect(
        () => run('wall_framing', {'length': ft(5), 'doors': n(2)}),
        throwsCode('openings_exceed_wall'),
      );
    });
  });
}
