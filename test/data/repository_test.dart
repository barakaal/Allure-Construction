import 'dart:convert';
import 'dart:io';

import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/material_lists.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Quantity ft(Object v) => Quantity.of(v, Unit.foot);
Quantity sf(Object v) => Quantity.of(v, Unit.squareFoot);

Plan room({Object l = 10, Object w = 12}) => Plan.empty.addRectangle(
  name: 'Salon',
  length: ft(l),
  width: ft(w),
  height: ft(8),
  thickness: Quantity.of('9/2', Unit.inch),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late ProjectRepository repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ProjectRepository(db, clock: () => DateTime.utc(2026, 1, 1));
  });
  tearDown(() => db.close());

  /// L'article du calcul enregistré, parmi les listes automatiques.
  PurchaseItem floor(ProjectBundle b) =>
      b.purchases.singleWhere((i) => i.key.startsWith('floor.'));

  Future<(String, String)> seeded() async {
    final project = await repo.createProject('Maison');
    final plan = await repo.createPlan(
      project,
      'Rez-de-chaussée',
      plan: room(),
    );
    await repo.saveEstimate(
      projectId: project,
      name: 'Plancher',
      calculatorId: 'floor_covering',
      params: {'boxCoverage': sf(20)},
      planId: plan,
      roomIds: room().rooms.keys.toList(),
    );
    return (project, plan);
  }

  test('modifier le plan recalcule les matériaux, sans doublon', () async {
    final (project, plan) = await seeded();
    var b = (await repo.loadProject(project))!;
    expect(floor(b).packages, 7);

    var p = b.plans.single.plan;
    p = p.setSideLength(p.rooms.keys.first, p.walls.keys.first, ft(20));
    await repo.savePlan(plan, p, revision: 'Agrandissement');
    b = (await repo.loadProject(project))!;
    expect(b.estimates.length, 1);
    expect(floor(b).gross, sf(264));
    expect(floor(b).packages, 14);

    // La révision conserve l'état d'avant et peut être restaurée.
    final r = (await repo.watchRevisions(plan).first).single;
    expect(r.reason, 'Agrandissement');
    await repo.savePlan(plan, r.plan, revision: 'Restauration');
    b = (await repo.loadProject(project))!;
    expect(floor(b).packages, 7);
    expect((await repo.watchRevisions(plan).first).length, 2);
  });

  test(
    'pièce supprimée : estimation périmée, jamais fausse en silence',
    () async {
      final (project, plan) = await seeded();
      await repo.savePlan(plan, Plan.empty);
      var b = (await repo.loadProject(project))!;
      expect(b.estimates.single.stale, isNotNull);
      expect(b.isDraft, isTrue);
      await repo.savePlan(plan, room());
      b = (await repo.loadProject(project))!;
      expect(b.estimates.single.stale, isNull);
      await repo.deletePlan(plan, reason: const Bi('Plan supprimé', 'Deleted'));
      b = (await repo.loadProject(project))!;
      expect(b.plans, isEmpty);
      expect(b.estimates.single.planId, isNull);
      expect(b.estimates.single.stale, contains('Plan supprimé'));
    },
  );

  test('listes automatiques : pièces, étages et choix suivis', () async {
    final project = await repo.createProject('Maison');
    Plan put(Plan p, String type, Quantity x) => p.addItem(
      placeItem(
        p,
        newItem(itemType(type), p),
        Pt(x.si, ft(5).si),
        step: rat('1/100'),
      ),
    );
    final a = await repo.createPlan(
      project,
      'Rez',
      plan: put(room(), 'panel', ft(2)),
    );
    final b = await repo.createPlan(
      project,
      'Étage',
      plan: put(room(), 'outlet', ft(8)),
    );
    Future<ProjectBundle> load() async => (await repo.loadProject(project))!;
    MaterialList? list(ProjectBundle p, String plan, String key) =>
        p.lists.where((x) => x.id == '$plan/$key').firstOrNull;
    Rational cable(ProjectBundle p, String plan) =>
        list(p, plan, 'net_electrical')?.lines.single.net.si ?? Rational.zero;

    var p = await load();
    // Le panneau du bas dessert l'étage : une part de câble à chaque niveau.
    expect(cable(p, a) > Rational.zero, isTrue);
    expect(cable(p, b) > Rational.zero, isTrue);
    final below = cable(p, a);

    // Un calcul de réseau enregistré suit un changement fait à l'autre étage.
    await repo.saveEstimate(
      projectId: project,
      name: 'Câbles',
      calculatorId: 'net_electrical',
      params: {},
      planId: a,
      roomIds: room().rooms.keys.toList(),
    );
    await repo.savePlan(b, put(room(), 'outlet', ft(3)));
    p = await load();
    expect(p.estimates.single.stale, isNull);
    await repo.savePlan(b, room());
    p = await load();
    expect(p.estimates.single.stale, isNotNull, reason: 'plus rien à relier');
    await repo.savePlan(b, put(room(), 'outlet', ft(8)));
    p = await load();
    expect(p.estimates.single.value.lines.single.net.si, below);

    // Listes et matériaux retirés ou ajoutés, gardés dans la sauvegarde.
    await repo.saveChoices(
      a,
      const ListChoices(
        off: {'paint'},
        on: {'insulation'},
        without: {'item.panel'},
      ),
    );
    p = await load();
    expect(list(p, a, 'paint')!.included, isFalse);
    expect(list(p, a, 'insulation')!.included, isTrue);
    expect(p.purchases.map((i) => i.key), isNot(contains('item.panel|1')));
    final copy = await repo.importProject(
      jsonDecode(jsonEncode(await repo.exportProject(project)))
          as Map<String, Object?>,
    );
    final q = (await repo.loadProject(copy))!;
    expect(q.choices.values.single.off, {'paint'});

    await repo.deleteProject(project);
    final left = await repo.loadSettings();
    expect(left.keys.where((k) => k.startsWith('list.')).length, 1);
  });

  test(
    'calcul portant sur tout le plan : une pièce ajoutée est comptée',
    () async {
      final (project, plan) = await seeded();
      final before = floor((await repo.loadProject(project))!).gross;
      await repo.savePlan(
        plan,
        room().addRectangle(
          name: 'Ajout',
          length: ft(10),
          width: ft(10),
          height: ft(8),
          thickness: Quantity.of(6, Unit.inch),
          origin: Pt(ft(40).si, ft(0).si),
        ),
      );
      final b = (await repo.loadProject(project))!;
      expect(floor(b).gross > before, isTrue);
      expect(b.estimates.single.rooms.length, 2);
    },
  );

  test('historique des prix : origine, remplacement, suppression', () async {
    final p = await repo.createProject('P');
    PriceQuote q(String v) => PriceQuote(
      unitPrice: rat(v),
      supplier: 'S',
      date: DateTime.utc(2026, 5, 1, 12),
    );
    await repo.saveQuote(p, 'k', q('10'), source: 'https://a.test');
    await repo.saveQuote(p, 'k', q('12'));
    var b = (await repo.loadProject(p))!;
    expect(b.quotes['k']!.unitPrice, rat(12));
    expect(
      [for (final r in b.priceHistory['k']!) r.source],
      ['https://a.test', ''],
    );
    await repo.saveQuote(p, 'k', null);
    b = (await repo.loadProject(p))!;
    expect(b.quotes, isEmpty);
    expect(b.priceHistory['k'], hasLength(2));
    for (var i = 0; i < ProjectRepository.historyLimit + 3; i++) {
      await repo.saveQuote(p, 'k', q('${i + 20}'));
    }
    b = (await repo.loadProject(p))!;
    expect(b.priceHistory['k'], hasLength(ProjectRepository.historyLimit));
    await repo.deleteProject(p);
    expect(
      (await repo.loadSettings()).keys.where((k) => k.startsWith('prices.')),
      isEmpty,
    );
  });

  test('vérification de règle : relue, remplacée, retirée', () async {
    RuleReview r(String by) => RuleReview(
      ruleId: 'municipal',
      by: by,
      on: DateTime.utc(2026, 5),
      edition: 'E',
      reference: 'R',
      effectiveFrom: DateTime.utc(2026),
    );
    await repo.saveReview(r('A'));
    await repo.saveReview(r('B'));
    expect((await repo.loadReviews()).values.single.by, 'B');
    await repo.deleteReview('municipal');
    expect(await repo.loadReviews(), isEmpty);
  });

  test('entrées refusées : rien n’est écrit', () async {
    final project = await repo.createProject('P');
    await expectLater(
      repo.saveEstimate(
        projectId: project,
        name: 'x',
        calculatorId: 'paint',
        params: {},
      ),
      throwsA(isA<EngineException>()),
    );
    expect((await repo.loadProject(project))!.estimates, isEmpty);
  });

  test('observation des changements', () async {
    final project = await repo.createProject('P');
    final names = repo.watchProject(project).map((b) => b?.project.name);
    final done = expectLater(names, emitsInOrder(['P', 'Q', null]));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await repo.updateProject(project, name: 'Q');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await repo.deleteProject(project);
    await done;
  });

  group('sauvegarde', () {
    Future<String> full() async {
      final (project, plan) = await seeded();
      await repo.savePlan(plan, room(l: 15), revision: 'r');
      await repo.updateProject(project, delivery: rat('75.50'), notes: 'Note');
      final key = floor((await repo.loadProject(project))!).key;
      await repo.saveQuote(
        project,
        key,
        PriceQuote(
          unitPrice: rat('49.99'),
          supplier: 'Fournisseur',
          date: DateTime.utc(2026),
        ),
      );
      await repo.saveProgress(project, key, bought: 5, installed: 9);
      await repo.saveSurvey(
        project,
        Survey.traverse(
          id: 's1',
          startedAt: DateTime.utc(2026),
          device: 'ruban',
          height: ft(8),
          sides: [
            for (final l in [10, 12, 10, 12]) (ft(l), rat(90)),
          ],
        ),
      );
      return project;
    }

    test('aller-retour complet, sans écraser l’original', () async {
      final id = await full();
      final json = jsonDecode(jsonEncode(await repo.exportProject(id))) as Map;
      final copy = await repo.importProject(json.cast());
      expect(copy, isNot(id));
      final a = (await repo.loadProject(id))!,
          b = (await repo.loadProject(copy))!;
      expect(floor(b).packages, floor(a).packages);
      expect(b.quotes.values.single.unitPrice, rat('49.99'));
      expect(
        b.progress.values.single.installed,
        5,
        reason: 'installé ≤ acheté',
      );
      expect(b.project.notes, 'Note');
      expect(
        [for (final r in b.priceHistory.values.single) r.quote.unitPrice],
        [rat('49.99')],
      );
      expect(b.estimates.single.planId, b.plans.single.id);
      expect((await repo.watchRevisions(b.plans.single.id).first).length, 1);
    });

    test('fichiers invalides refusés en bloc', () async {
      final id = await full();
      final j = await repo.exportProject(id);
      final bad = <Map<String, Object?>>[
        {},
        {...j, 'version': 2},
        {...j, 'plans': 3},
        {...j, 'plans': <Object>[]},
        // Nombre piégé : son calcul bloquerait l'application.
        {
          ...j,
          'project': {
            ...j['project']! as Map<String, Object?>,
            'delivery': '1e2000000',
          },
        },
        {
          ...j,
          'estimates': [
            {
              ...(j['estimates']! as List).first as Map<String, Object?>,
              'calculatorId': 'nope',
            },
          ],
        },
        {
          ...j,
          'plans': [
            {
              ...(j['plans']! as List).first as Map<String, Object?>,
              'document': '{}',
            },
          ],
        },
      ];
      for (final b in bad) {
        await expectLater(() => repo.importProject(b), throwsFormatException);
      }
      expect((await repo.watchProjects().first).length, 1);
    });
  });

  test(
    'persistance sur disque : fermeture puis réouverture hors ligne',
    () async {
      final dir = await Directory.systemTemp.createTemp('allure');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/a.sqlite');
      final first = AppDatabase(NativeDatabase(file));
      final id = await ProjectRepository(first).createProject('Chalet');
      await ProjectRepository(first).createPlan(id, 'RDC', plan: room());
      await first.close();
      final second = AppDatabase(NativeDatabase(file));
      final b = (await ProjectRepository(second).loadProject(id))!;
      expect(b.project.name, 'Chalet');
      expect(
        jsonEncode(b.plans.single.plan.toJson()),
        jsonEncode(room().toJson()),
      );
      await second.close();
    },
  );
}
