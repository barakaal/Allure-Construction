import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

@DataClassName('ProjectRow')
class Projects extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Livraison en CAD, décimal exact.
  TextColumn get delivery => text().withDefault(const Constant('0'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Un plan par niveau; [document] est le JSON versionné du moteur.
@DataClassName('PlanRow')
class Plans extends Table {
  TextColumn get id => text()();
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  IntColumn get position => integer()();
  TextColumn get document => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RevisionRow')
class PlanRevisions extends Table {
  TextColumn get id => text()();
  TextColumn get planId =>
      text().references(Plans, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get reason => text()();
  TextColumn get document => text()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('EstimateRow')
class Estimates extends Table {
  TextColumn get id => text()();
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get calculatorId => text()();

  /// Paramètres saisis (JSON).
  TextColumn get params => text()();

  /// Si présent, l'estimation est recalculée à chaque changement du plan.
  TextColumn get planId =>
      text().nullable().references(Plans, #id, onDelete: KeyAction.setNull)();
  TextColumn get roomIds => text().nullable()();
  TextColumn get result => text()();

  /// Message si le dernier recalcul a échoué : [result] est alors périmé.
  TextColumn get stale => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('QuoteRow')
class Quotes extends Table {
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get itemKey => text()();
  TextColumn get unitPrice => text()();
  TextColumn get supplier => text()();
  TextColumn get per => text().nullable()();
  BoolColumn get taxable => boolean()();
  DateTimeColumn get quotedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {projectId, itemKey};
}

/// Suivi de chantier simple : quantités achetées et installées.
@DataClassName('ProgressRow')
class PurchaseProgress extends Table {
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get itemKey => text()();
  IntColumn get bought => integer().withDefault(const Constant(0))();
  IntColumn get installed => integer().withDefault(const Constant(0))();
  @override
  Set<Column> get primaryKey => {projectId, itemKey};
}

@DataClassName('SurveyRow')
class Surveys extends Table {
  TextColumn get id => text()();
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();
  TextColumn get document => text()();
  DateTimeColumn get createdAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}

/// Suivi de chantier : une étape proposée dont l'état a changé, ou une étape
/// ajoutée par l'utilisateur.
@DataClassName('TaskRow')
class SiteTasks extends Table {
  TextColumn get projectId =>
      text().references(Projects, #id, onDelete: KeyAction.cascade)();

  /// Identifiant de l'étape proposée, ou identifiant propre.
  TextColumn get id => text()();

  /// Vide pour une étape proposée : son titre suit la langue.
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get stage => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get due => dateTime().nullable()();
  DateTimeColumn get doneAt => dateTime().nullable()();

  /// Vrai si l'étape proposée ne concerne pas ce projet.
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();
  @override
  Set<Column> get primaryKey => {projectId, id};
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Projects,
    Plans,
    PlanRevisions,
    Estimates,
    Quotes,
    PurchaseProgress,
    Surveys,
    Settings,
    SiteTasks,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'allure'));

  /// Toute évolution exige une migration testée et un schéma exporté dans
  /// `drift_schemas/`.
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // 2 : suivi de chantier. Une table s'ajoute, rien d'autre ne change.
      if (from < 2) await m.createTable(siteTasks);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
