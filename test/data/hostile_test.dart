import 'dart:convert';
import 'dart:math';

import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un fichier reçu peut être abîmé ou malveillant. Quoi qu'il contienne : il
/// est refusé proprement sans rien écrire, ou bien le projet obtenu s'ouvre.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<ProjectRepository> fresh() async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    return ProjectRepository(db);
  }

  Future<String> sample() async {
    final r = await fresh();
    final p = await r.createProject('Maison');
    var plan = Plan.empty.addRectangle(
      name: 'Salon',
      length: Quantity.of(16, Unit.foot),
      width: Quantity.of(12, Unit.foot),
      height: Quantity.of(8, Unit.foot),
      thickness: Quantity.of('9/2', Unit.inch),
    );
    plan = furnishRoom(plan, plan.rooms.keys.single, roomKit('living'));
    final id = await r.createPlan(p, 'RDC', plan: plan);
    await r.saveEstimate(
      projectId: p,
      name: 'Sol',
      calculatorId: 'floor_covering',
      params: {'boxCoverage': Quantity.of(20, Unit.squareFoot)},
      planId: id,
      roomIds: plan.rooms.keys.toList(),
    );
    await r.saveQuote(
      p,
      'k',
      PriceQuote(unitPrice: rat(5), supplier: 'S', date: DateTime.utc(2026)),
    );
    return jsonEncode(await r.exportProject(p));
  }

  /// Abîme un endroit au hasard, y compris dans les documents imbriqués.
  Object? damage(Object? v, Random random) {
    const poison = <Object?>[
      null, true, -1, 0, 1e308, 9007199254740993, '', '1/0', '-1', 'NaN', //
      '1e999999', '../../x', "'; DROP TABLE projects;--", <Object?>[],
      <String, Object?>{}, 'wall', '=1+1', '2026-13-45',
    ];
    if (v is String && v.startsWith('{')) {
      return jsonEncode(damage(jsonDecode(v), random));
    }
    if (v is Map && v.isNotEmpty && random.nextInt(12) > 0) {
      final k = v.keys.elementAt(random.nextInt(v.length));
      final copy = {...v};
      if (random.nextInt(8) == 0) {
        copy.remove(k);
      } else {
        copy[k] = damage(v[k], random);
      }
      return copy;
    }
    if (v is List && v.isNotEmpty && random.nextInt(12) > 0) {
      final i = random.nextInt(v.length);
      return [for (final (n, x) in v.indexed) n == i ? damage(x, random) : x];
    }
    return poison[random.nextInt(poison.length)];
  }

  for (final seed in [1, 2, 3]) {
    test('300 fichiers abîmés, tirage $seed', () async {
      final random = Random(seed), text = await sample();
      final r = await fresh();
      final problems = <String>{};
      var refused = 0, accepted = 0;
      for (var n = 0; n < 300; n++) {
        final file = damage(jsonDecode(text), random);
        if (file is! Map) continue;
        final before = (await r.watchProjects().first).length;
        final watch = Stopwatch()..start();
        String? id;
        try {
          id = await r.importProject(file.cast());
        } on FormatException {
          refused++;
          expect((await r.watchProjects().first).length, before);
        } catch (e, s) {
          problems.add('import : $e\n${'$s'.split('\n').take(4).join('\n')}');
        }
        if (id == null) continue;
        accepted++;
        try {
          final b = (await r.loadProject(id))!;
          for (final p in b.plans) {
            finishMesh(p.plan);
            for (final x in p.plan.rooms.values) {
              RoomTakeoff.of(p.plan, x);
            }
          }
          await r.prepareMerge(await r.exportProject(id));
          // Le même fichier, relu comme une autre version : accepté ou refusé,
          // sans erreur imprévue.
          try {
            await r.prepareMerge(file.cast());
          } on FormatException {
            // Refus attendu.
          }
        } catch (e, s) {
          problems.add('ouvert : $e\n${'$s'.split('\n').take(4).join('\n')}');
        }
        await r.deleteProject(id);
        expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      }
      expect(problems.join('\n\n'), isEmpty);
      expect(refused, greaterThan(20));
      expect(accepted, greaterThan(20));
    });
  }
}
