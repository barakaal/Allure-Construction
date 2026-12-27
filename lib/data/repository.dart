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
    )..where((s) => s.key.equals('$_prices$id'))).go();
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

  Future<Map<String, Object?>> exportProject(String id) => db.transaction(
    () async {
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
        'prices': _historyJson(b.priceHistory),
        'choices': {for (final c in b.choices.entries) c.key: c.value.toJson()},
        'surveys': [for (final s in surveys) s.toJson()],
      };
    },
  );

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
    final choices = <String, ListChoices>{};
    final Map<String, List<PriceRecord>> prices;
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
        anyCalculator(e.calculatorId);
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
      // Absent des sauvegardes plus anciennes.
      for (final MapEntry(:key, :value)
          in ((j['choices'] ?? const {}) as Map).entries) {
        choices[planIds[key]!] = ListChoices.fromJson((value as Map).cast());
      }
      prices = _history(((j['prices'] ?? const {}) as Map).cast());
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
      for (final c in choices.entries) {
        await saveChoices(c.key, c.value);
      }
      if (prices.isNotEmpty) {
        await saveSetting('$_prices$id', jsonEncode(_historyJson(prices)));
      }
      return id;
    });
  }
}
