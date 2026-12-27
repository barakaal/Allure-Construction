import 'dart:convert';

import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _orphan = Bi('Plan supprimé', 'Plan deleted');

Plan room(Object length) => Plan.empty.addRectangle(
  name: 'Salon',
  length: Quantity.of(length, Unit.foot),
  width: Quantity.of(12, Unit.foot),
  height: Quantity.of(8, Unit.foot),
  thickness: Quantity.of('9/2', Unit.inch),
);

/// Le fichier passe par du texte, comme dans la vraie vie.
Future<Map<String, Object?>> file(ProjectRepository r, String id) async =>
    (jsonDecode(jsonEncode(await r.exportProject(id))) as Map).cast();

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late ProjectRepository a, b;
  late String p, plan;
  setUp(() async {
    final x = AppDatabase(NativeDatabase.memory());
    final y = AppDatabase(NativeDatabase.memory());
    addTearDown(x.close);
    addTearDown(y.close);
    a = ProjectRepository(x);
    b = ProjectRepository(y);
    p = await a.createProject('Maison');
    plan = await a.createPlan(p, 'RDC', plan: room(10));
    await a.saveEstimate(
      projectId: p,
      name: 'Sol',
      calculatorId: 'floor_covering',
      params: {'boxCoverage': Quantity.of(20, Unit.squareFoot)},
      planId: plan,
      roomIds: room(10).rooms.keys.toList(),
    );
    // Le projet garde son identité sur le deuxième appareil.
    expect(await b.importProject(await file(a, p)), p);
  });

  Future<ProjectMerge> merge(
    ProjectRepository from,
    ProjectRepository to, [
    Set<String> theirs = const {},
  ]) async {
    final m = (await to.prepareMerge(await file(from, p)))!;
    await to.applyMerge(m, theirs: theirs, revision: 'R', orphan: _orphan);
    return m;
  }

  Future<ProjectBundle> load(ProjectRepository r) async =>
      (await r.loadProject(p))!;

  test('modifications séparées réunies; calculs refaits', () async {
    await a.savePlan(plan, room(20));
    await b.saveQuote(
      p,
      'k',
      PriceQuote(unitPrice: rat(5), supplier: 'S', date: DateTime.utc(2026)),
    );
    await b.saveTask(
      TaskRow(
        projectId: p,
        id: 'walls',
        title: '',
        stage: 'structure',
        note: 'Ok',
        doneAt: DateTime.utc(2026),
        hidden: false,
      ),
    );
    expect((await merge(a, b)).plan.conflicts, isEmpty);
    expect((await merge(b, a)).plan.conflicts, isEmpty);
    for (final r in [a, b]) {
      final x = await load(r);
      expect(
        x.estimates.single.value.lines.first.net,
        Quantity.of(20 * 12, Unit.squareFoot),
      );
      expect(x.quotes['k']!.unitPrice, rat(5));
      expect(x.priceHistory['k'], hasLength(1));
      expect(x.tasks['walls']!.note, 'Ok');
    }
    // L'ancien dessin remplacé sur b reste dans ses versions.
    final old = await b.watchRevisions(plan).first;
    expect(old.single.plan.toJson(), room(10).toJson());
    // Tout le monde est à jour.
    await merge(b, a);
    expect((await a.prepareMerge(await file(b, p)))!.plan.isEmpty, isTrue);
  });

  test('même plan modifié des deux côtés : choix, et rien de perdu', () async {
    await a.savePlan(plan, room(20));
    await b.savePlan(plan, room(30));
    final m = (await b.prepareMerge(await file(a, p)))!;
    expect(m.plan.conflicts.single.key, 'plan/$plan');
    expect(m.nameOf('plan/$plan'), 'RDC');
    // Préparer n'écrit rien.
    expect((await load(b)).plans.single.plan.toJson(), room(30).toJson());

    await b.applyMerge(m, revision: 'R', orphan: _orphan);
    expect((await load(b)).plans.single.plan.toJson(), room(30).toJson());
    expect(
      [for (final r in await b.watchRevisions(plan).first) r.plan.toJson()],
      [room(20).toJson()],
    );
    expect((await merge(b, a)).plan.conflicts, isEmpty);
    expect((await load(a)).plans.single.plan.toJson(), room(30).toJson());
  });

  test('version reçue retenue : la mienne est archivée', () async {
    await a.savePlan(plan, room(20));
    await b.savePlan(plan, room(30));
    await merge(a, b, {'plan/$plan'});
    expect((await load(b)).plans.single.plan.toJson(), room(20).toJson());
    expect(
      [for (final r in await b.watchRevisions(plan).first) r.plan.toJson()],
      [room(30).toJson()],
    );
    expect(
      (await load(b)).estimates.single.value.lines.first.net,
      Quantity.of(20 * 12, Unit.squareFoot),
    );
  });

  test('plan supprimé ailleurs : son calcul reste, signalé', () async {
    final e = (await load(b)).estimates.single;
    await a.deletePlan(plan, reason: _orphan);
    await b.saveEstimate(
      id: e.id,
      projectId: p,
      name: 'Sol renommé',
      calculatorId: e.calculatorId,
      params: e.inputs,
      planId: plan,
      roomIds: e.rooms,
    );
    final m = await merge(a, b);
    expect(
      m.plan.changes.any(
        (c) => c.key == 'plan/$plan' && c.action == SyncAction.remove,
      ),
      isTrue,
    );
    final x = await load(b);
    expect(x.plans, isEmpty);
    expect(x.estimates.single.name, 'Sol renommé');
    expect(x.estimates.single.staleReason, _orphan);
  });

  test('projet changé pendant la réunion : rien n’est appliqué', () async {
    await a.savePlan(plan, room(20));
    final m = (await b.prepareMerge(await file(a, p)))!;
    await b.savePlan(plan, room(25));
    await expectLater(
      b.applyMerge(m, revision: 'R', orphan: _orphan),
      throwsStateError,
    );
    expect((await load(b)).plans.single.plan.toJson(), room(25).toJson());
  });

  test('fichier retouché : refusé; projet inconnu : signalé', () async {
    final j = await file(a, p);
    ((j['project']! as Map))['name'] = 'Autre';
    await expectLater(b.prepareMerge(j), throwsFormatException);
    final other = await a.createProject('Ailleurs');
    expect(await b.prepareMerge(await file(a, other)), isNull);
  });

  test('sauvegarde complète : absents ajoutés, différents à côté', () async {
    await a.createProject('Chalet');
    final all = (jsonDecode(jsonEncode(await a.exportAll())) as Map)
        .cast<String, Object?>();
    await b.updateProject(p, notes: 'Changé');
    final r = await b.importAll(all, copyName: (n) => '$n (copie)');
    expect(r, (added: 1, copies: 1, same: 0));
    expect(
      {for (final x in await b.watchProjects().first) x.name},
      {'Maison', 'Maison (copie)', 'Chalet'},
    );
    expect((await load(b)).project.notes, 'Changé');
    // Dans une application vide, tout revient à l'identique.
    final z = AppDatabase(NativeDatabase.memory());
    addTearDown(z.close);
    final c = ProjectRepository(z);
    expect(await c.importAll(all, copyName: (n) => n), (
      added: 2,
      copies: 0,
      same: 0,
    ));
    expect(await c.importAll(all, copyName: (n) => n), (
      added: 0,
      copies: 0,
      same: 2,
    ));
    // Une sauvegarde abîmée ne laisse rien derrière elle.
    ((all['projects']! as List).last as Map)['plans'] = 3;
    final w = AppDatabase(NativeDatabase.memory());
    addTearDown(w.close);
    await expectLater(
      ProjectRepository(w).importAll(all, copyName: (n) => n),
      throwsFormatException,
    );
    expect(await ProjectRepository(w).watchProjects().first, isEmpty);
  });

  test('étape de chantier : enregistrée puis retirée avec le projet', () async {
    final t = TaskRow(
      projectId: p,
      id: 'x',
      title: 'Appeler',
      stage: 'prepare',
      note: '',
      hidden: false,
    );
    await a.saveTask(t);
    await a.saveTask(t.copyWith(doneAt: Value(DateTime.utc(2026, 2))));
    expect((await load(a)).tasks['x']!.doneAt, isNotNull);
    await a.deleteProject(p);
    expect(await a.db.select(a.db.siteTasks).get(), isEmpty);
    expect(
      (await a.loadSettings()).keys.where((k) => k.startsWith('sync.')),
      isEmpty,
    );
  });
}
