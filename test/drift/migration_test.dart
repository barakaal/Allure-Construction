import 'dart:convert';

import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'allure/generated/schema.dart';
import 'allure/generated/schema_v1.dart' as v1;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final verifier = SchemaVerifier(GeneratedHelper());

  test('de la version 1 à 2 : la structure est celle attendue', () async {
    final db = AppDatabase(await verifier.startAt(1));
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 2);
  });

  test('de la version 1 à 2 : chaque donnée reste intacte', () async {
    final schema = await verifier.schemaAt(1);
    final old = v1.DatabaseAtV1(schema.newConnection());
    const at = '2026-01-01T00:00:00.000Z';
    final plan = jsonEncode(
      Plan.empty
          .addRectangle(
            name: 'Salon',
            length: Quantity.of(12, Unit.foot),
            width: Quantity.of(10, Unit.foot),
            height: Quantity.of(8, Unit.foot),
            thickness: Quantity.of('9/2', Unit.inch),
          )
          .toJson(),
    );
    final result = jsonEncode(
      anyCalculator('paint')
          .run({'area': Quantity.of(100, Unit.squareFoot)})
          .toJson(),
    );
    const tables = {
      'projects': 'id, name, notes, delivery, created_at, updated_at',
      'plans': 'id, project_id, name, position, document, updated_at',
      'plan_revisions': 'id, plan_id, created_at, reason, document',
      'estimates':
          'id, project_id, name, calculator_id, params, result, updated_at',
      'quotes':
          'project_id, item_key, unit_price, supplier, taxable, quoted_at',
      'purchase_progress': 'project_id, item_key, bought, installed',
      'settings': '"key", value',
    };
    final rows = {
      'projects': ['p', 'Maison', 'Note', '25', at, at],
      'plans': ['l', 'p', 'RDC', 0, plan, at],
      'plan_revisions': ['r', 'l', at, 'Avant', plan],
      'estimates': ['e', 'p', 'Peinture', 'paint', '{}', result, at],
      'quotes': ['p', 'k', '49.99', 'S', 1, at],
      'purchase_progress': ['p', 'k', 3, 1],
      'settings': ['imperial', 'true'],
    };
    for (final t in tables.entries) {
      final values = rows[t.key]!;
      await old.customStatement(
        'INSERT INTO ${t.key} (${t.value}) '
        'VALUES (${List.filled(values.length, '?').join(',')})',
        values,
      );
    }
    Future<Object> dump(dynamic db) async => [
      for (final t in tables.entries)
        [
          for (final r
              in await db.customSelect('SELECT ${t.value} FROM ${t.key}').get())
            r.data,
        ],
    ];
    final before = await dump(old);
    await old.close();

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    expect(await dump(db), before);
    final b = (await ProjectRepository(db).loadProject('p'))!;
    expect(b.plans.single.plan.rooms, hasLength(1));
    expect(b.quotes['k']!.unitPrice, rat('49.99'));
    expect(b.tasks, isEmpty);
  });
}
