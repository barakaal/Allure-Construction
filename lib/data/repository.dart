import 'dart:convert';
import 'dart:math';

import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart';

import 'database.dart';

String newId() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

Map<String, Object?> _map(String json) =>
    (jsonDecode(json) as Map).cast<String, Object?>();

extension PlanRowX on PlanRow {
  Plan get plan => Plan.fromJson(_map(document));
}

extension RevisionRowX on RevisionRow {
  Plan get plan => Plan.fromJson(_map(document));
}

extension EstimateRowX on EstimateRow {
  EstimateResult get value => EstimateResult.fromJson(_map(result));
  Map<String, Object?> get inputs => Params.decodeValues(_map(params));
  List<String> get rooms => roomIds == null
      ? const []
      : (jsonDecode(roomIds!) as List).cast<String>();
}

extension StaleX on EstimateRow {
  /// Raison pour laquelle le résultat enregistré est périmé.
  Bi? get staleReason => stale == null ? null : Bi.fromJson(_map(stale!));
}

extension QuoteRowX on QuoteRow {
  PriceQuote get value => PriceQuote(
    unitPrice: decodeRational(unitPrice),
    supplier: supplier,
    date: quotedAt,
    per: per == null ? null : Unit.values.byName(per!),
    taxable: taxable,
  );
}

/// Contenu complet d'un projet, pour l'affichage et les exports.
class ProjectBundle {
  const ProjectBundle({
    required this.project,
    required this.plans,
    required this.estimates,
    required this.quotes,
    required this.progress,
  });
  final ProjectRow project;
  final List<PlanRow> plans;
  final List<EstimateRow> estimates;
  final Map<String, PriceQuote> quotes;
  final Map<String, ProgressRow> progress;

  List<PurchaseItem> get purchases => groupPurchases({
    for (final e in estimates) '${e.name}\u0000${e.id}': e.value,
  });

  /// Vrai si un résultat ne peut pas être présenté comme validé.
  bool get isDraft =>
      estimates.any((e) => e.stale != null) ||
      plans.any(
        (p) => p.plan.rooms.values.any((r) => r.status == RoomStatus.draft),
      );
}

class ProjectRepository {
  ProjectRepository(this.db, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() _now;

  // ---- Projets

  Stream<List<ProjectRow>> watchProjects() => (db.select(
    db.projects,
  )..orderBy([(p) => OrderingTerm.desc(p.updatedAt)])).watch();

  Future<String> createProject(String name) async {
    final id = newId();
    await db
        .into(db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: name,
            createdAt: _now(),
            updatedAt: _now(),
          ),
        );
    return id;
  }

  Future<void> updateProject(
    String id, {
    String? name,
    String? notes,
    Rational? delivery,
  }) => (db.update(db.projects)..where((p) => p.id.equals(id))).write(
    ProjectsCompanion(
      name: Value.absentIfNull(name),
      notes: Value.absentIfNull(notes),
      delivery: Value.absentIfNull(
        delivery == null ? null : encodeRational(delivery),
      ),
      updatedAt: Value(_now()),
    ),
  );

  Future<void> deleteProject(String id) =>
      (db.delete(db.projects)..where((p) => p.id.equals(id))).go();

  Future<void> _touch(String projectId) => updateProject(projectId);

  Future<ProjectBundle?> loadProject(String id) => db.transaction(() async {
    final project = await (db.select(
      db.projects,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (project == null) return null;
    final quotes = await (db.select(
      db.quotes,
    )..where((q) => q.projectId.equals(id))).get();
    final progress = await (db.select(
      db.purchaseProgress,
    )..where((q) => q.projectId.equals(id))).get();
    return ProjectBundle(
      project: project,
      plans: await _plansOf(id),
      estimates:
          await (db.select(db.estimates)
                ..where((e) => e.projectId.equals(id))
                ..orderBy([(e) => OrderingTerm(expression: e.rowId)]))
              .get(),
      quotes: {for (final q in quotes) q.itemKey: q.value},
      progress: {for (final p in progress) p.itemKey: p},
    );
  });

  /// Émet l'état initial puis à chaque modification touchant un projet.
  Stream<ProjectBundle?> watchProject(String id) => db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          db.projects,
          db.plans,
          db.estimates,
          db.quotes,
          db.purchaseProgress,
        },
      )
      .watch()
      .asyncMap((_) => loadProject(id));

  // ---- Plans

  Future<List<PlanRow>> _plansOf(String projectId) =>
      (db.select(db.plans)
            ..where((p) => p.projectId.equals(projectId))
            ..orderBy([(p) => OrderingTerm(expression: p.position)]))
          .get();

  Future<PlanRow?> loadPlan(String id) =>
      (db.select(db.plans)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<String> createPlan(
    String projectId,
    String name, {
    Plan plan = Plan.empty,
  }) => db.transaction(() async {
    final id = newId();
    final existing = await _plansOf(projectId);
    await db
        .into(db.plans)
        .insert(
          PlansCompanion.insert(
            id: id,
            projectId: projectId,
            name: name,
            position: existing.isEmpty ? 0 : existing.last.position + 1,
            document: jsonEncode(plan.toJson()),
            updatedAt: _now(),
          ),
        );
    await _touch(projectId);
    return id;
  });

  Future<void> renamePlan(String id, String name) => (db.update(
    db.plans,
  )..where((p) => p.id.equals(id))).write(PlansCompanion(name: Value(name)));

  /// Supprime un plan. Les estimations liées sont conservées, périmées.
  Future<void> deletePlan(String id, {required Bi reason}) => db.transaction(
    () async {
      await (db.update(db.estimates)..where((e) => e.planId.equals(id))).write(
        EstimatesCompanion(stale: Value(jsonEncode(reason.toJson()))),
      );
      await (db.delete(db.plans)..where((p) => p.id.equals(id))).go();
    },
  );

  /// Enregistre le plan et recalcule, dans la même transaction, toutes les
  /// estimations qui en dépendent. [revision] archive d'abord l'état actuel.
  Future<void> savePlan(String id, Plan plan, {String? revision}) =>
      db.transaction(() async {
        final row = await loadPlan(id);
        if (row == null) return;
        if (revision != null) {
          await db
              .into(db.planRevisions)
              .insert(
                PlanRevisionsCompanion.insert(
                  id: newId(),
                  planId: id,
                  createdAt: _now(),
                  reason: revision,
                  document: row.document,
                ),
              );
        }
        await (db.update(db.plans)..where((p) => p.id.equals(id))).write(
          PlansCompanion(
            document: Value(jsonEncode(plan.toJson())),
            updatedAt: Value(_now()),
          ),
        );
        final linked = await (db.select(
          db.estimates,
        )..where((e) => e.planId.equals(id))).get();
        for (final e in linked) {
          await (db.update(
            db.estimates,
          )..where((x) => x.id.equals(e.id))).write(_recompute(e, plan));
        }
        await _touch(row.projectId);
      });

  EstimatesCompanion _recompute(EstimateRow e, Plan plan) {
    try {
      final r = runOnPlan(
        calculatorById(e.calculatorId),
        plan,
        e.rooms,
        e.inputs,
      );
      return EstimatesCompanion(
        result: Value(jsonEncode(r.toJson())),
        stale: const Value(null),
        updatedAt: Value(_now()),
      );
    } on EngineException catch (x) {
      return EstimatesCompanion(
        stale: Value(jsonEncode(x.message.toJson())),
        updatedAt: Value(_now()),
      );
    }
  }

  Stream<List<RevisionRow>> watchRevisions(String planId) =>
      (db.select(db.planRevisions)
            ..where((r) => r.planId.equals(planId))
            ..orderBy([
              (r) => OrderingTerm.desc(r.createdAt),
              (r) => OrderingTerm.desc(r.rowId),
            ]))
          .watch();

  // ---- Estimations

  /// Calcule puis enregistre. Lève [EngineException] sans rien écrire si les
  /// entrées sont refusées.
  Future<String> saveEstimate({
    String? id,
    required String projectId,
    required String name,
    required String calculatorId,
    required Map<String, Object?> params,
    String? planId,
    List<String> roomIds = const [],
  }) => db.transaction(() async {
    final c = calculatorById(calculatorId);
    final EstimateResult r;
    if (planId == null) {
      r = c.run(params);
    } else {
      final row = await loadPlan(planId);
      if (row == null) throw StateError('Plan $planId absent');
      r = runOnPlan(c, row.plan, roomIds, params);
    }
    final key = id ?? newId();
    final values = EstimatesCompanion(
      id: Value(key),
      projectId: Value(projectId),
      name: Value(name),
      calculatorId: Value(calculatorId),
      params: Value(jsonEncode(Params.encodeValues(params))),
      planId: Value(planId),
      roomIds: Value(planId == null ? null : jsonEncode(roomIds)),
      result: Value(jsonEncode(r.toJson())),
      stale: const Value(null),
      updatedAt: Value(_now()),
    );
    if (id == null) {
      await db.into(db.estimates).insert(values);
    } else {
      await (db.update(
        db.estimates,
      )..where((e) => e.id.equals(id))).write(values);
    }
    await _touch(projectId);
    return key;
  });

  Future<void> deleteEstimate(String id) =>
      (db.delete(db.estimates)..where((e) => e.id.equals(id))).go();

  // ---- Achats

  Future<void> saveQuote(
    String projectId,
    String itemKey,
    PriceQuote? q,
  ) async {
    if (q == null) {
      await (db.delete(db.quotes)..where(
            (x) => x.projectId.equals(projectId) & x.itemKey.equals(itemKey),
          ))
          .go();
      return;
    }
    await db
        .into(db.quotes)
        .insertOnConflictUpdate(
          QuotesCompanion.insert(
            projectId: projectId,
            itemKey: itemKey,
            unitPrice: encodeRational(q.unitPrice),
            supplier: q.supplier,
            per: Value(q.per?.name),
            taxable: q.taxable,
            quotedAt: q.date,
          ),
        );
  }

  Future<void> saveProgress(
    String projectId,
    String itemKey, {
    required int bought,
    required int installed,
  }) => db
      .into(db.purchaseProgress)
      .insertOnConflictUpdate(
        PurchaseProgressCompanion.insert(
          projectId: projectId,
          itemKey: itemKey,
          bought: Value(max(0, bought)),
          installed: Value(installed.clamp(0, max(0, bought))),
        ),
      );

  // ---- Relevés

  Future<void> saveSurvey(String projectId, Survey s) => db
      .into(db.surveys)
      .insertOnConflictUpdate(
        SurveysCompanion.insert(
          id: s.id,
          projectId: projectId,
          document: jsonEncode(s.toJson()),
          createdAt: s.startedAt,
        ),
      );

  // ---- Réglages

  Future<Map<String, String>> loadSettings() async => {
    for (final s in await db.select(db.settings).get()) s.key: s.value,
  };

  Future<void> saveSetting(String key, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  // ---- Sauvegarde

  static const backupSchema = 'allure.project';
  static const backupVersion = 1;

  Future<Map<String, Object?>> exportProject(String id) =>
      db.transaction(() async {
        final b = await loadProject(id);
        if (b == null) throw StateError('Projet $id absent');
        final revisions = await (db.select(
          db.planRevisions,
        )..where((r) => r.planId.isIn([for (final p in b.plans) p.id]))).get();
        final surveys = await (db.select(
          db.surveys,
        )..where((s) => s.projectId.equals(id))).get();
        final quotes = await (db.select(
          db.quotes,
        )..where((q) => q.projectId.equals(id))).get();
        return {
          'schema': backupSchema,
          'version': backupVersion,
          'project': b.project.toJson(),
          'plans': [for (final p in b.plans) p.toJson()],
          'revisions': [for (final r in revisions) r.toJson()],
          'estimates': [for (final e in b.estimates) e.toJson()],
          'quotes': [for (final q in quotes) q.toJson()],
          'progress': [for (final p in b.progress.values) p.toJson()],
          'surveys': [for (final s in surveys) s.toJson()],
        };
      });

  /// Restaure une sauvegarde comme **nouveau** projet : rien n'est écrasé.
  /// Tout le contenu est relu et validé avant l'écriture.
  Future<String> importProject(Map<String, Object?> j) {
    if (j['schema'] != backupSchema) {
      throw const FormatException('Ce fichier n’est pas un projet Allure');
    }
    if (j['version'] != backupVersion) {
      throw FormatException('Version non prise en charge : ${j['version']}');
    }
    final id = newId();
    final ProjectRow project;
    final List<PlanRow> plans;
    final List<RevisionRow> revisions;
    final List<EstimateRow> estimates;
    final List<QuoteRow> quotes;
    final List<ProgressRow> progress;
    final List<SurveyRow> surveys;
    try {
      List<T> rows<T>(String key, T Function(Map<String, dynamic>) f) => [
        for (final m in j[key]! as List) f((m as Map).cast<String, dynamic>()),
      ];
      final planIds = <String, String>{};
      project = ProjectRow.fromJson((j['project']! as Map).cast())
          .copyWith(id: id);
      decodeRational(project.delivery);
      plans = rows('plans', (m) {
        final p = PlanRow.fromJson(m);
        p.plan;
        return p.copyWith(id: planIds[p.id] = newId(), projectId: id);
      });
      revisions = rows('revisions', (m) {
        final r = RevisionRow.fromJson(m);
        r.plan;
        return r.copyWith(id: newId(), planId: planIds[r.planId]!);
      });
      estimates = rows('estimates', (m) {
        final e = EstimateRow.fromJson(m);
        e
          ..value
          ..inputs
          ..rooms;
        calculatorById(e.calculatorId);
        return e.copyWith(
          id: newId(),
          projectId: id,
          planId: Value(e.planId == null ? null : planIds[e.planId]!),
        );
      });
      quotes = rows('quotes', (m) {
        final q = QuoteRow.fromJson(m);
        q.value;
        return q.copyWith(projectId: id);
      });
      progress = rows(
        'progress',
        (m) => ProgressRow.fromJson(m).copyWith(projectId: id),
      );
      surveys = rows('surveys', (m) {
        final s = SurveyRow.fromJson(m);
        Survey.fromJson(_map(s.document));
        return s.copyWith(id: newId(), projectId: id);
      });
    } on FormatException {
      rethrow;
    } on EngineException catch (e) {
      throw FormatException('Contenu invalide : ${e.message.fr}');
    } on Error catch (e) {
      throw FormatException('Fichier illisible : $e');
    }
    return db.transaction(() async {
      await db.into(db.projects).insert(project);
      await db.batch((b) {
        b
          ..insertAll(db.plans, plans)
          ..insertAll(db.planRevisions, revisions)
          ..insertAll(db.estimates, estimates)
          ..insertAll(db.quotes, quotes)
          ..insertAll(db.purchaseProgress, progress)
          ..insertAll(db.surveys, surveys);
      });
      return id;
    });
  }
}
