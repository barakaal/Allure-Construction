import 'dart:convert';
import 'dart:typed_data';

import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/presentation/site_view.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Plan room(Object length) => Plan.empty.addRectangle(
  name: 'Salon',
  length: Quantity.of(length, Unit.foot),
  width: Quantity.of(12, Unit.foot),
  height: Quantity.of(8, Unit.foot),
  thickness: Quantity.of('9/2', Unit.inch),
);

void main() {
  testWidgets('chantier : étapes du plan, dates, notes, ajout, retrait', (
    t,
  ) async {
    late String p;
    final h = await Harness.start(
      t,
      seed: (r) async {
        p = await r.createProject('Maison');
        await r.createPlan(p, 'RDC', plan: room(20));
        final b = (await r.loadProject(p))!;
        final board = siteEntries(b).singleWhere((e) => e.id == 'drywall');
        for (final i in board.items) {
          await r.saveProgress(
            p,
            i.key,
            bought: i.orderCount ?? 0,
            installed: 0,
          );
        }
        await r.saveTask(
          TaskRow(
            projectId: p,
            id: 'walls',
            title: '',
            stage: 'structure',
            note: 'Deux personnes',
            due: DateTime.utc(2020, 5, 4, 12),
            hidden: false,
          ),
        );
      },
    );
    Future<ProjectBundle> load() async =>
        h.run(() async => (await h.repo.loadProject(p))!);
    await h.tapText('Maison');
    await h.tapText('Chantier');
    // Rien de dessiné dehors : pas d'étape de terrasse.
    expect(siteEntries(await load()).map((e) => e.id), isNot(contains('deck')));
    await h.see(find.textContaining('En retard · 2020-05-04'));
    expect(find.textContaining('Deux personnes'), findsOneWidget);
    await h.shot('chantier');
    await h.see(find.text('Matériaux achetés'));

    final box = find.bySemanticsLabel('Ossature des murs');
    await h.tap(box.first);
    expect((await load()).tasks['walls']!.doneAt, isNotNull);
    await h.see(find.textContaining('Étapes faites : 1 sur'));

    // Retirer une étape, puis se raviser.
    await h.tapText('Peinture');
    await h.shot('chantier_etape');
    await h.tapText('Pas pour ce projet');
    expect((await load()).tasks['paint']!.hidden, isTrue);
    await h.tapText('Annuler');
    expect((await load()).tasks['paint']!.hidden, isFalse);

    // Une étape à soi, datée.
    await h.tap(find.byTooltip('Ajouter une étape : Finition'));
    await t.enterText(find.byType(TextField), 'Appeler le plombier');
    await h.tapText('OK');
    await h.tapText('Appeler le plombier');
    await h.tapText('Date prévue');
    await h.tapText('OK');
    final own = (await load()).tasks.values.singleWhere(
      (x) => x.title == 'Appeler le plombier',
    );
    expect((own.due != null, own.stage), (true, 'finish'));
    await h.stop();
  });

  testWidgets('réunir : même projet, choix en cas de désaccord', (t) async {
    late String p, plan;
    late List<int> file, all;
    final h = await Harness.start(
      t,
      seed: (r) async {
        p = await r.createProject('Maison');
        plan = await r.createPlan(p, 'RDC', plan: room(10));
        // L'autre appareil.
        final db = AppDatabase(NativeDatabase.memory());
        final other = ProjectRepository(db);
        await other.importProject(
          (jsonDecode(jsonEncode(await r.exportProject(p))) as Map).cast(),
        );
        await other.savePlan(plan, room(20));
        await other.createProject('Chalet');
        await other.saveTask(
          TaskRow(
            projectId: p,
            id: 'walls',
            title: '',
            stage: 'structure',
            note: 'Fini mardi',
            hidden: false,
          ),
        );
        file = utf8.encode(jsonEncode(await other.exportProject(p)));
        all = utf8.encode(jsonEncode(await other.exportAll()));
        await db.close();
        await r.savePlan(plan, room(30));
      },
    );
    Future<Plan> drawn() async =>
        (await h.run(() async => (await h.repo.loadPlan(plan))!)).plan;
    h.gateway.next = Uint8List.fromList(file);
    await h.tapText('Restaurer');
    expect(find.text('Réunir deux versions'), findsOneWidget);
    await h.tapText('Réunir');
    expect(find.text('1 changement reçu'), findsOneWidget);
    expect(find.text('Plan : RDC'), findsOneWidget);
    await h.shot('reunir');
    expect((await drawn()).toJson(), room(30).toJson());
    await h.tapText('Celle reçue');
    await h.tapText('Réunir');
    expect((await drawn()).toJson(), room(20).toJson());
    // Mon dessin remplacé est dans les révisions.
    await h.tapText('RDC');
    await h.menu('Révisions');
    expect(find.text('Avant la réunion de deux versions'), findsOneWidget);
    await h.shot('revisions');
    await h.tapText('Restaurer');
    await h.settle();
    expect((await drawn()).toJson(), room(30).toJson());

    // Relire le même fichier n'annule rien.
    await h.tap(find.byType(BackButton));
    await h.menu('Réunir une autre version');
    expect(find.textContaining('Rien à recevoir'), findsOneWidget);
    expect((await drawn()).toJson(), room(30).toJson());

    // Sauvegarde complète depuis les réglages.
    await h.tap(find.byType(BackButton));
    await h.tap(find.byTooltip('Réglages'));
    await h.reveal(find.textContaining('Aucune sauvegarde complète'));
    await h.shot('sauvegarde');
    await h.tapText('Tout sauvegarder');
    await h.reveal(find.textContaining('Dernière sauvegarde complète'));
    expect(
      h.gateway.shared.keys.single,
      matches(r'^allure-\d{4}-\d\d-\d\d\.allure\.json$'),
    );
    h.gateway.next = Uint8List.fromList(all);
    await h.tapText('Restaurer');
    expect(
      find.textContaining('Projets ajoutés : 1. Ajoutés à côté'),
      findsOneWidget,
    );
    await h.stop();
  });
}
