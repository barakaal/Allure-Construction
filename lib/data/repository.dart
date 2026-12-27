import 'dart:convert';
import 'dart:math';

import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart';

import 'database.dart';
import 'material_lists.dart';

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
  ProjectBundle({
    required this.project,
    required this.plans,
    required this.estimates,
    required this.quotes,
    required this.progress,
    this.choices = const {},
    this.priceHistory = const {},
    this.tasks = const {},
  });
  final ProjectRow project;
  final List<PlanRow> plans;
  final List<EstimateRow> estimates;
  final Map<String, PriceQuote> quotes;
  final Map<String, ProgressRow> progress;

  /// Réglages des listes automatiques, par plan.
  final Map<String, ListChoices> choices;

  /// Prix retenus dans le temps pour chaque article, du plus ancien au plus
  /// récent, avec leur origine.
  final Map<String, List<PriceRecord>> priceHistory;

  /// Étapes de chantier modifiées ou ajoutées, par identifiant.
  final Map<String, TaskRow> tasks;

  late final Map<String, Plan> drawn = {for (final p in plans) p.id: p.plan};
  late final Building house = _house(plans, drawn);

  /// Listes de matériaux : pour chaque plan, déduites du dessin; puis les
  /// calculs faits à la main.
  late final List<MaterialList> lists = [
    for (final p in plans)
      ...listsOf(
        p,
        drawn[p.id]!,
        house: house,
        stored: estimates,
        choices: choices[p.id] ?? const ListChoices(),
      ),
    for (final e in estimates)
      if (e.planId == null || drawn[e.planId]?.rooms.isEmpty != false)
        MaterialList(
          id: e.id,
          calculatorId: e.calculatorId,
          row: e,
          result: e.value,
          problem: e.staleReason,
        ),
  ];

  List<MaterialList> listsFor(String planId) => [
    for (final x in lists)
      if (x.plan?.id == planId) x,
  ];

  /// Articles à acheter; leurs sources sont des identifiants de liste.
  late final List<PurchaseItem> purchases = groupPurchases({
    for (final x in lists)
      if (x.included && x.result != null)
        x.id: x.result!.copyWith(lines: x.lines),
  });

  /// Vrai si un résultat ne peut pas être présenté comme validé.
  bool get isDraft =>
      estimates.any((e) => e.stale != null) ||
      plans.any(
        (p) => p.plan.rooms.values.any((r) => r.status == RoomStatus.draft),
      );
}

Building _house(List<PlanRow> rows, [Map<String, Plan>? drawn]) =>
    Building([for (final p in rows) (p.id, p.name, drawn?[p.id] ?? p.plan)]);

const _choices = 'list.';
const _prices = 'prices.';
const _rule = 'rule.';
const _sync = 'sync.';
const _device = 'device';
const _backedUp = 'backup.last';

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

  Future<void> deleteProject(String id) => db.transaction(() async {
    await (db.delete(db.settings)..where(
          (s) => s.key.isInQuery(
            db.selectOnly(db.plans)
              ..addColumns([const Constant(_choices) + db.plans.id])
              ..where(db.plans.projectId.equals(id)),
          ),
        ))
        .go();
    await (db.delete(
      db.settings,
    )..where((s) => s.key.isIn(['$_prices$id', '$_sync$id']))).go();
    await (db.delete(db.projects)..where((p) => p.id.equals(id))).go();
  });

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
    final plans = await _plansOf(id);
    return ProjectBundle(
      project: project,
      plans: plans,
      choices: await _choicesOf(plans),
      priceHistory: await _historyOf(id),
      tasks: {
        for (final t in await (db.select(
          db.siteTasks,
        )..where((t) => t.projectId.equals(id))).get())
          t.id: t,
      },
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
          db.settings,
          db.siteTasks,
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
    await _refreshHouse(projectId, except: id);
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
      final project = (await loadPlan(id))?.projectId;
      await (db.delete(db.plans)..where((p) => p.id.equals(id))).go();
      await (db.delete(
        db.settings,
      )..where((s) => s.key.equals('$_choices$id'))).go();
      if (project != null) await _refreshHouse(project);
    },
  );

  /// Déplace les pièces du plan [from] sur l'étage [to], puis retire [from].
  /// L'état de [to] avant la réunion est archivé sous [revision].
  Future<void> joinPlan(
    String from,
    String to, {
    required String revision,
    required Bi reason,
  }) => db.transaction(() async {
    final a = await loadPlan(from), b = await loadPlan(to);
    if (a == null || b == null || a.projectId != b.projectId) return;
    await savePlan(to, joinPlans(b.plan, a.plan), revision: revision);
    await deletePlan(from, reason: reason);
  });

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
        if (linked.isNotEmpty) {
          final before = row.plan.rooms.keys.toSet();
          final within = Storeys.of(
            _house(await _plansOf(row.projectId)),
            id,
            plan,
          );
          for (final e in linked) {
            // Un calcul portant sur tout le plan suit les pièces ajoutées.
            final whole =
                before.isNotEmpty &&
                plan.rooms.isNotEmpty &&
                e.rooms.toSet().containsAll(before);
            await _write(
              e,
              plan,
              whole ? plan.rooms.keys.toList() : e.rooms,
              within,
            );
          }
        }
        await _refreshHouse(row.projectId, except: id);
        await _touch(row.projectId);
      });

  /// Réseaux et enveloppe dépendent des autres niveaux : leurs calculs
  /// enregistrés suivent quand la maison change.
  Future<void> _refreshHouse(String projectId, {String? except}) async {
    final rows = [
      for (final e in await (db.select(
        db.estimates,
      )..where((e) => e.projectId.equals(projectId))).get())
        if (e.planId != null &&
            e.planId != except &&
            (e.calculatorId.startsWith('net_') ||
                envelopeCalculators.contains(e.calculatorId)))
          e,
    ];
    if (rows.isEmpty) return;
    final plans = await _plansOf(projectId), house = _house(plans);
    for (final e in rows) {
      final plan = plans.where((p) => p.id == e.planId).firstOrNull?.plan;
      if (plan == null) continue;
      await _write(e, plan, e.rooms, Storeys.of(house, e.planId!, plan));
    }
  }

  Future<void> _write(
    EstimateRow e,
    Plan plan,
    List<String> rooms,
    Storeys? within,
  ) => (db.update(
    db.estimates,
  )..where((x) => x.id.equals(e.id))).write(_recompute(e, plan, rooms, within));

  EstimatesCompanion _recompute(
    EstimateRow e,
    Plan plan,
    List<String> rooms,
    Storeys? within,
  ) {
    try {
      final r = runOnPlan(
        anyCalculator(e.calculatorId),
        plan,
        rooms,
        e.inputs,
        within: within,
      );
      return EstimatesCompanion(
        roomIds: Value(jsonEncode(rooms)),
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
    final c = anyCalculator(calculatorId);
    final EstimateResult r;
    if (planId == null) {
      r = c.run(params);
    } else {
      final row = await loadPlan(planId);
      if (row == null) throw StateError('Plan $planId absent');
      final plan = row.plan;
      r = runOnPlan(
        c,
        plan,
        roomIds,
        params,
        within: Storeys.of(_house(await _plansOf(projectId)), planId, plan),
      );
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

  // ---- Listes automatiques

  Future<Map<String, ListChoices>> _choicesOf(List<PlanRow> plans) async {
    final rows =
        await (db.select(db.settings)..where(
              (s) => s.key.isIn([for (final p in plans) '$_choices${p.id}']),
            ))
            .get();
    return {
      for (final s in rows)
        s.key.substring(_choices.length): ListChoices.fromJson(_map(s.value)),
    };
  }

  Future<void> saveChoices(String planId, ListChoices c) =>
      saveSetting('$_choices$planId', jsonEncode(c.toJson()));

  // ---- Achats

  static Map<String, List<PriceRecord>> _history(Map<String, Object?> j) => {
    for (final e in j.entries)
      e.key: [
        for (final r in e.value! as List)
          PriceRecord.fromJson((r as Map).cast<String, Object?>()),
      ],
  };

  static Map<String, Object?> _historyJson(Map<String, List<PriceRecord>> h) =>
      {
        for (final e in h.entries) e.key: [for (final r in e.value) r.toJson()],
      };

  Future<Map<String, List<PriceRecord>>> _historyOf(String projectId) async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals('$_prices$projectId'))).getSingleOrNull();
    return row == null ? {} : _history(_map(row.value));
  }

  /// Prix gardés par article : de quoi suivre une variation sans gonfler la
  /// base.
  static const historyLimit = 40;

  /// Enregistre plusieurs prix d'un coup, chacun avec son origine; les prix
  /// remplacés restent dans l'historique.
  Future<void> saveQuotes(
    String projectId,
    Map<String, (PriceQuote, String)> quotes,
  ) => db.transaction(() async {
    if (quotes.isEmpty) return;
    final history = await _historyOf(projectId);
    final old = {
      for (final q in await (db.select(
        db.quotes,
      )..where((x) => x.projectId.equals(projectId))).get())
        q.itemKey: q.value,
    };
    for (final MapEntry(:key, value: (q, source)) in quotes.entries) {
      await _setQuote(projectId, key, q);
      final list = [...?history[key]];
      // Prix saisi avant que l'historique existe.
      final before = old[key];
      if (list.isEmpty && before != null) {
        list.add(PriceRecord(before, savedAt: before.date));
      }
      list.add(PriceRecord(q, savedAt: _now(), source: source));
      history[key] = list.length > historyLimit
          ? list.sublist(list.length - historyLimit)
          : list;
    }
    await saveSetting('$_prices$projectId', jsonEncode(_historyJson(history)));
  });

  Future<void> saveQuote(
    String projectId,
    String itemKey,
    PriceQuote? q, {
    String source = '',
  }) => q == null
      ? _setQuote(projectId, itemKey, null)
      : saveQuotes(projectId, {itemKey: (q, source)});

  Future<void> _setQuote(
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

  // ---- Suivi de chantier

  Future<void> saveTask(TaskRow t) =>
      db.into(db.siteTasks).insertOnConflictUpdate(t);

  Future<void> deleteTask(String projectId, String id) => (db.delete(
    db.siteTasks,
  )..where((t) => t.projectId.equals(projectId) & t.id.equals(id))).go();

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

  // ---- Journal d'essais du scan, propre à l'appareil et non à un projet

  static const _trial = 'trial.';

  Stream<List<ScanTrial>> watchTrials() =>
      (db.select(
        db.settings,
      )..where((s) => s.key.like('$_trial%'))).watch().map(
        (rows) =>
            [for (final s in rows) ScanTrial.fromJson(_map(s.value))]
              ..sort((a, b) => b.at.compareTo(a.at)),
      );

  /// Reprendre une même mesure remplace son essai au lieu de le doubler.
  Future<void> saveTrial(ScanTrial t) =>
      saveSetting('$_trial${t.id}', jsonEncode(t.toJson()));

  Future<void> deleteTrial(String id) =>
      (db.delete(db.settings)..where((s) => s.key.equals('$_trial$id'))).go();

  // ---- Vérification des règles, propre à l'appareil

  Map<String, RuleReview> _reviews(Iterable<SettingRow> rows) => {
    for (final s in rows)
      s.key.substring(_rule.length): RuleReview.fromJson(_map(s.value)),
  };

  Stream<Map<String, RuleReview>> watchReviews() => (db.select(
    db.settings,
  )..where((s) => s.key.like('$_rule%'))).watch().map(_reviews);

  Future<Map<String, RuleReview>> loadReviews() async => _reviews(
    await (db.select(db.settings)..where((s) => s.key.like('$_rule%'))).get(),
  );

  Future<void> saveReview(RuleReview r) =>
      saveSetting('$_rule${r.ruleId}', jsonEncode(r.toJson()));

  Future<void> deleteReview(String ruleId) => (db.delete(
    db.settings,
  )..where((s) => s.key.equals('$_rule$ruleId'))).go();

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

  /// Sauvegarde de tous les projets : une liste de sauvegardes de projet.
  static const allSchema = 'allure.backup';

  /// Identifiant au hasard de cette installation : il distingue les versions
  /// d'un projet et ne dit rien de l'appareil ni de son propriétaire.
  Future<String> _deviceId() async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals(_device))).getSingleOrNull();
    if (row != null) return row.value;
    final id = newId().substring(0, 12);
    await saveSetting(_device, id);
    return id;
  }

  Future<SyncState> _syncOf(String id) async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals('$_sync$id'))).getSingleOrNull();
    return row == null ? {} : syncStateFromJson(_map(row.value));
  }

  Future<void> _saveSync(String id, SyncState s) =>
      saveSetting('$_sync$id', jsonEncode(syncStateToJson(s)));

  Future<Map<String, Object?>> _content(String id) async {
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
      'tasks': [for (final t in b.tasks.values) t.toJson()],
      'prices': _historyJson(b.priceHistory),
      'choices': {for (final c in b.choices.entries) c.key: c.value.toJson()},
      'surveys': [for (final s in surveys) s.toJson()],
    };
  }

  /// Contenu du projet, avec de quoi le réunir plus tard à une autre version.
  Future<Map<String, Object?>> exportProject(String id) =>
      db.transaction(() async {
        final j = await _content(id);
        final state = stampChanges(
          await _syncOf(id),
          _Content.read(j).records,
          await _deviceId(),
        );
        await _saveSync(id, state);
        return {...j, 'sync': syncStateToJson(state)};
      });

  Future<Map<String, Object?>> exportAll() => db.transaction(() async {
    final all = {
      'schema': allSchema,
      'version': backupVersion,
      'projects': [
        for (final p in await db.select(db.projects).get())
          await exportProject(p.id),
      ],
    };
    return all;
  });

  /// Note que l'utilisateur a partagé une sauvegarde complète. L'application
  /// ne peut pas savoir si le fichier a bien été gardé.
  Future<void> markBackup() =>
      saveSetting(_backedUp, _now().toUtc().toIso8601String());

  Stream<DateTime?> watchBackup() =>
      (db.select(db.settings)..where((s) => s.key.equals(_backedUp)))
          .watchSingleOrNull()
          .map((s) => s == null ? null : DateTime.tryParse(s.value));

  static void _checkSchema(Map<String, Object?> j) {
    if (j['schema'] != backupSchema) {
      throw const FormatException('Ce fichier n’est pas un projet Allure');
    }
    if (j['version'] != backupVersion) {
      throw FormatException('Version non prise en charge : ${j['version']}');
    }
  }

  /// Restaure une sauvegarde comme **nouveau** projet : rien n'est écrasé.
  /// Tout le contenu est relu et validé avant l'écriture. Le projet garde son
  /// identité si elle est libre, pour pouvoir être réuni à d'autres versions.
  Future<String> importProject(Map<String, Object?> j, {String? name}) =>
      db.transaction(() async {
        _checkSchema(j);
        final original = _Content.read(j);
        final keep = await _isFree(original);
        var c = keep ? original : _Content.read(j, fresh: true);
        if (name != null) {
          c = c.withProject(c.project.copyWith(name: name));
        }
        final state = keep ? _stateIn(j) : null;
        // Un fichier retouché se restaure, mais sans son historique.
        if (state != null &&
            original.records.entries.every(
              (e) => state[e.key]?.hash == syncHash(e.value),
            )) {
          await _saveSync(c.project.id, state);
        }
        await _insert(c);
        return c.project.id;
      });

  static SyncState? _stateIn(Map<String, Object?> j) {
    final s = j['sync'];
    if (s == null) return null;
    try {
      return syncStateFromJson((s as Map).cast());
    } on Error catch (e) {
      throw FormatException('Fichier illisible : $e');
    }
  }

  /// Vrai si aucun identifiant du fichier n'est déjà pris ni mal formé.
  Future<bool> _isFree(_Content c) async {
    final id = RegExp(r'^[0-9a-f]{32}$');
    final ids = {
      for (final p in c.plans) p.id,
      for (final r in c.revisions) r.id,
      for (final e in c.estimates) e.id,
      for (final s in c.surveys) s.id,
    };
    if (![c.project.id, ...ids].every(id.hasMatch)) return false;
    Future<bool> none(TableInfo<Table, Object?> t, Iterable<String> x) async {
      final column = t.columnsByName['id']! as Column<String>;
      final n = countAll();
      final q = db.selectOnly(t)
        ..addColumns([n])
        ..where(column.isIn(x));
      return (await q.getSingle()).read(n) == 0;
    }

    return await none(db.projects, [c.project.id]) &&
        await none(db.plans, [for (final p in c.plans) p.id]) &&
        await none(db.planRevisions, [for (final r in c.revisions) r.id]) &&
        await none(db.estimates, [for (final e in c.estimates) e.id]) &&
        await none(db.surveys, [for (final s in c.surveys) s.id]);
  }

  Future<void> _insert(_Content c) async {
    await db.into(db.projects).insert(c.project);
    await db.batch((b) {
      b
        ..insertAll(db.plans, c.plans)
        ..insertAll(db.planRevisions, c.revisions)
        ..insertAll(db.estimates, c.estimates)
        ..insertAll(db.quotes, c.quotes)
        ..insertAll(db.purchaseProgress, c.progress)
        ..insertAll(db.siteTasks, c.tasks)
        ..insertAll(db.surveys, c.surveys);
    });
    for (final x in c.choices.entries) {
      await saveChoices(x.key, x.value);
    }
    if (c.prices.isNotEmpty) {
      await saveSetting(
        '$_prices${c.project.id}',
        jsonEncode(_historyJson(c.prices)),
      );
    }
  }

  /// Restaure une sauvegarde complète. Un projet déjà présent et identique
  /// est laissé tel quel; s'il diffère, la version du fichier s'ajoute à côté,
  /// sous le nom que donne [copyName]. Rien n'est écrasé.
  Future<({int added, int copies, int same})> importAll(
    Map<String, Object?> j, {
    required String Function(String name) copyName,
  }) {
    if (j['schema'] != allSchema || j['version'] != backupVersion) {
      throw const FormatException('Sauvegarde non reconnue');
    }
    final projects = <Map<String, Object?>>[];
    try {
      for (final p in j['projects']! as List) {
        projects.add((p as Map).cast());
      }
    } on Error catch (e) {
      throw FormatException('Fichier illisible : $e');
    }
    return db.transaction(() async {
      var added = 0, copies = 0, same = 0;
      for (final p in projects) {
        _checkSchema(p);
        final c = _Content.read(p);
        if (await loadProject(c.project.id) == null) {
          await importProject(p);
          added++;
        } else if (syncHash(c.records) ==
            syncHash(_Content.read(await _content(c.project.id)).records)) {
          same++;
        } else {
          await importProject(p, name: copyName(c.project.name));
          copies++;
        }
      }
      return (added: added, copies: copies, same: same);
    });
  }

  // ---- Réunion de deux versions

  /// Prépare la réunion avec le fichier [j]; n'écrit rien. `null` si le
  /// projet n'est pas sur cet appareil.
  Future<ProjectMerge?> prepareMerge(Map<String, Object?> j) =>
      db.transaction(() async {
        _checkSchema(j);
        final theirs = _Content.read(j), id = theirs.project.id;
        if (await loadProject(id) == null) return null;
        final mine = _Content.read(await _content(id));
        final device = await _deviceId();
        final records = mine.records;
        final plan = planSync(
          mine: records,
          myState: stampChanges(await _syncOf(id), records, device),
          theirs: theirs.records,
          // Une sauvegarde d'avant la réunion n'a pas d'historique : chaque
          // différence sera montrée comme un conflit.
          theirState:
              _stateIn(j) ??
              {
                for (final e in theirs.records.entries)
                  e.key: SyncStamp(syncHash(e.value), const {'file': 1}),
              },
          device: device,
          join: _join,
        );
        return ProjectMerge._(id, plan, records, theirs.records, device, {
          for (final e in theirs.estimates) e.id: e.result,
        });
      });

  /// Les prix relevés de part et d'autre se complètent.
  static Object? _join(String key, Object? a, Object? b) {
    if (!key.startsWith('price/')) return null;
    final all = <String, Map<String, Object?>>{
      for (final r in [...a! as List, ...b! as List])
        syncHash(r): (r as Map).cast(),
    };
    final list = all.entries.toList()
      ..sort((x, y) {
        final c = PriceRecord.fromJson(x.value).savedAt
            .compareTo(PriceRecord.fromJson(y.value).savedAt);
        return c != 0 ? c : x.key.compareTo(y.key);
      });
    return [
      for (final e
          in list.length > historyLimit
              ? list.sublist(list.length - historyLimit)
              : list)
        e.value,
    ];
  }

  /// Applique la réunion en une seule transaction. Tout plan remplacé est
  /// d'abord archivé sous [revision] : aucun dessin n'est perdu.
  Future<void> applyMerge(
    ProjectMerge m, {
    Set<String> theirs = const {},
    required String revision,
    required Bi orphan,
  }) => db.transaction(() async {
    final id = m.projectId;
    final now = _Content.read(await _content(id)).records;
    if (syncHash(now) != syncHash(m._mine)) {
      throw StateError('Le projet a changé pendant la réunion');
    }
    final r = m.plan.resolve(theirs, m._device);
    final kept = {
      for (final c in m.plan.conflicts)
        if (!theirs.contains(c.key)) c.key: c.theirs,
    };
    Map<String, dynamic> json(Object? v) => (v! as Map).cast();
    Iterable<MapEntry<String, Object?>> of(String kind) => [
      for (final e in r.write.entries)
        if (e.key.startsWith('$kind/'))
          MapEntry(e.key.substring(kind.length + 1), e.value),
    ];
    Future<void> archive(String plan, String document) => db
        .into(db.planRevisions)
        .insert(
          PlanRevisionsCompanion.insert(
            id: newId(),
            planId: plan,
            createdAt: _now(),
            reason: revision,
            document: document,
          ),
        );

    if (r.write['project'] case final Map<Object?, Object?> p) {
      await updateProject(
        id,
        name: p['name']! as String,
        notes: p['notes']! as String,
        delivery: decodeRational(p['delivery']! as String),
      );
    }
    for (final MapEntry(key: plan, :value) in of('plan')) {
      if (value == null) {
        await deletePlan(plan, reason: orphan);
        continue;
      }
      final v = json(value), old = await loadPlan(plan);
      final row = PlanRow(
        id: plan,
        projectId: id,
        name: v['name'] as String,
        position: v['position'] as int,
        document: v['document'] as String,
        updatedAt: _now(),
      );
      if (old != null && old.document != row.document) {
        await archive(plan, old.document);
      }
      await db.into(db.plans).insertOnConflictUpdate(row);
    }
    // La version écartée d'un plan reste consultable, elle aussi.
    for (final e in kept.entries) {
      if (e.key.startsWith('plan/') && e.value != null) {
        final plan = e.key.substring(5);
        final document = json(e.value)['document'] as String;
        final here = await loadPlan(plan);
        if (here != null && here.document != document) {
          await archive(plan, document);
        }
      }
    }
    final plans = {for (final p in await _plansOf(id)) p.id};
    for (final MapEntry(:key, :value) in of('estimate')) {
      if (value == null) {
        await deleteEstimate(key);
        continue;
      }
      final e = EstimateRow.fromJson({
        ...json(value),
        'id': key,
        'projectId': id,
        'result': m._results[key],
        'stale': null,
        'updatedAt': _now().millisecondsSinceEpoch,
      });
      await db
          .into(db.estimates)
          .insertOnConflictUpdate(
            plans.contains(e.planId) || e.planId == null
                ? e
                : e.copyWith(
                    planId: const Value(null),
                    stale: Value(jsonEncode(orphan.toJson())),
                  ),
          );
    }
    for (final MapEntry(:key, :value) in of('quote')) {
      await _setQuote(
        id,
        key,
        value == null
            ? null
            : QuoteRow.fromJson({
                ...json(value),
                'projectId': id,
                'itemKey': key,
              }).value,
      );
    }
    for (final MapEntry(:key, :value) in of('progress')) {
      if (value == null) {
        await (db.delete(
          db.purchaseProgress,
        )..where((p) => p.projectId.equals(id) & p.itemKey.equals(key))).go();
      } else {
        await saveProgress(
          id,
          key,
          bought: json(value)['bought'] as int,
          installed: json(value)['installed'] as int,
        );
      }
    }
    for (final MapEntry(:key, :value) in of('task')) {
      value == null
          ? await deleteTask(id, key)
          : await saveTask(
              TaskRow.fromJson({...json(value), 'projectId': id, 'id': key}),
            );
    }
    for (final MapEntry(:key, :value) in of('choice')) {
      if (value == null) {
        await (db.delete(
          db.settings,
        )..where((s) => s.key.equals('$_choices$key'))).go();
      } else if (plans.contains(key)) {
        await saveChoices(key, ListChoices.fromJson(json(value)));
      }
    }
    for (final MapEntry(:key, :value) in of('revision')) {
      if (value != null && plans.contains(json(value)['planId'])) {
        await db
            .into(db.planRevisions)
            .insertOnConflictUpdate(
              RevisionRow.fromJson({...json(value), 'id': key}),
            );
      }
    }
    for (final MapEntry(:key, :value) in of('survey')) {
      if (value != null) {
        await db
            .into(db.surveys)
            .insertOnConflictUpdate(
              SurveyRow.fromJson({...json(value), 'id': key, 'projectId': id}),
            );
      }
    }
    final prices = await _historyOf(id);
    for (final MapEntry(:key, :value) in of('price')) {
      value == null
          ? prices.remove(key)
          : prices[key] = _history({key: value})[key]!;
    }
    await saveSetting('$_prices$id', jsonEncode(_historyJson(prices)));

    // Les résultats se recalculent : ils ne voyagent jamais comme vérité.
    final rows = await _plansOf(id), house = _house(rows);
    for (final e in await (db.select(
      db.estimates,
    )..where((e) => e.projectId.equals(id))).get()) {
      final plan = rows.where((p) => p.id == e.planId).firstOrNull?.plan;
      if (plan != null) {
        await _write(e, plan, e.rooms, Storeys.of(house, e.planId!, plan));
      }
    }
    await _saveSync(id, r.state);
    await _touch(id);
  });
}

/// Réunion prête à être montrée, puis appliquée.
class ProjectMerge {
  ProjectMerge._(
    this.projectId,
    this.plan,
    this._mine,
    SyncRecords theirs,
    this._device,
    this._results,
  ) : _names = {
        for (final r in [theirs, _mine])
          for (final e in r.entries)
            if (e.value case {'name': final String n}) e.key: n,
      };
  final String projectId;
  final SyncPlan plan;
  final SyncRecords _mine;
  final String _device;
  final Map<String, String> _names;

  /// Derniers résultats reçus, gardés seulement pour un calcul sans plan.
  final Map<String, String> _results;

  /// Nom du plan ou du calcul désigné par [key], s'il en a un.
  String? nameOf(String key) => _names[key];
}

/// Contenu d'un fichier de projet, entièrement relu et validé.
class _Content {
  const _Content({
    required this.project,
    required this.plans,
    required this.revisions,
    required this.estimates,
    required this.quotes,
    required this.progress,
    required this.tasks,
    required this.surveys,
    required this.choices,
    required this.prices,
  });

  /// Lève [FormatException] si quoi que ce soit est illisible. [fresh] :
  /// donner de nouveaux identifiants à tout.
  factory _Content.read(Map<String, Object?> j, {bool fresh = false}) {
    String remap(String old) => fresh ? newId() : old;
    try {
      List<T> rows<T>(String key, T Function(Map<String, dynamic>) f) => [
        for (final m in j[key]! as List) f((m as Map).cast<String, dynamic>()),
      ];
      final planIds = <String, String>{};
      final was = ProjectRow.fromJson((j['project']! as Map).cast());
      final id = remap(was.id), project = was.copyWith(id: id);
      decodeRational(project.delivery);
      final plans = rows('plans', (m) {
        final p = PlanRow.fromJson(m);
        p.plan;
        return p.copyWith(id: planIds[p.id] = remap(p.id), projectId: id);
      });
      return _Content(
        project: project,
        plans: plans,
        revisions: rows('revisions', (m) {
          final r = RevisionRow.fromJson(m);
          r.plan;
          return r.copyWith(id: remap(r.id), planId: planIds[r.planId]!);
        }),
        estimates: rows('estimates', (m) {
          final e = EstimateRow.fromJson(m);
          e
            ..value
            ..inputs
            ..rooms;
          anyCalculator(e.calculatorId);
          return e.copyWith(
            id: remap(e.id),
            projectId: id,
            planId: Value(e.planId == null ? null : planIds[e.planId]!),
          );
        }),
        quotes: rows('quotes', (m) {
          final q = QuoteRow.fromJson(m);
          q.value;
          return q.copyWith(projectId: id);
        }),
        progress: rows(
          'progress',
          (m) => ProgressRow.fromJson(m).copyWith(projectId: id),
        ),
        // Les trois suivants manquent aux sauvegardes plus anciennes.
        tasks: j['tasks'] == null
            ? const []
            : rows('tasks', (m) {
                final t = TaskRow.fromJson(m);
                SiteStage.values.byName(t.stage);
                return t.copyWith(projectId: id);
              }),
        choices: {
          for (final MapEntry(:key, :value)
              in ((j['choices'] ?? const {}) as Map).entries)
            planIds[key]!: ListChoices.fromJson((value as Map).cast()),
        },
        prices: ProjectRepository._history(
          ((j['prices'] ?? const {}) as Map).cast(),
        ),
        surveys: rows('surveys', (m) {
          final s = SurveyRow.fromJson(m);
          Survey.fromJson(_map(s.document));
          return s.copyWith(id: remap(s.id), projectId: id);
        }),
      );
    } on FormatException {
      rethrow;
    } on EngineException catch (e) {
      throw FormatException('Contenu invalide : ${e.message.fr}');
    } on Error catch (e) {
      throw FormatException('Fichier illisible : $e');
    }
  }

  final ProjectRow project;
  final List<PlanRow> plans;
  final List<RevisionRow> revisions;
  final List<EstimateRow> estimates;
  final List<QuoteRow> quotes;
  final List<ProgressRow> progress;
  final List<TaskRow> tasks;
  final List<SurveyRow> surveys;
  final Map<String, ListChoices> choices;
  final Map<String, List<PriceRecord>> prices;

  _Content withProject(ProjectRow p) => _Content(
    project: p,
    plans: plans,
    revisions: revisions,
    estimates: estimates,
    quotes: quotes,
    progress: progress,
    tasks: tasks,
    surveys: surveys,
    choices: choices,
    prices: prices,
  );

  /// Un enregistrement par élément à réunir. Les résultats de calcul et les
  /// heures d'écriture n'en font pas partie : ils se déduisent du reste.
  ///
  /// Ajouter un champ ici exige d'augmenter `backupVersion`.
  SyncRecords get records {
    Map<String, Object?> pick(Map<String, Object?> m, List<String> keys) => {
      for (final k in keys) k: m[k],
    };
    return {
      'project': pick(project.toJson(), ['name', 'notes', 'delivery']),
      for (final p in plans)
        'plan/${p.id}': pick(p.toJson(), ['name', 'position', 'document']),
      for (final r in revisions)
        'revision/${r.id}': pick(r.toJson(), [
          'planId',
          'createdAt',
          'reason',
          'document',
        ]),
      for (final e in estimates)
        'estimate/${e.id}': pick(e.toJson(), [
          'name',
          'calculatorId',
          'params',
          'planId',
          'roomIds',
        ]),
      for (final q in quotes)
        'quote/${q.itemKey}': pick(q.toJson(), [
          'unitPrice',
          'supplier',
          'per',
          'taxable',
          'quotedAt',
        ]),
      for (final p in progress)
        'progress/${p.itemKey}': pick(p.toJson(), ['bought', 'installed']),
      for (final t in tasks)
        'task/${t.id}': pick(t.toJson(), [
          'title',
          'stage',
          'note',
          'due',
          'doneAt',
          'hidden',
        ]),
      for (final s in surveys)
        'survey/${s.id}': pick(s.toJson(), ['document', 'createdAt']),
      for (final c in choices.entries) 'choice/${c.key}': c.value.toJson(),
      for (final p in prices.entries)
        'price/${p.key}': [for (final r in p.value) r.toJson()],
    };
  }
}
