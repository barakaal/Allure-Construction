import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:allure_construction/application/settings.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/platform/scan_bridge.dart';
import 'package:allure_construction/presentation/plan_panel.dart';
import 'package:allure_construction/presentation/plan_painter.dart';
import 'package:allure_construction/presentation/web_page.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

void main() {
  testWidgets('une référence ouvre sa page officielle dans l’application', (
    t,
  ) async {
    final h = await Harness.start(t);
    await h.tap(find.byTooltip('Réglages'));
    await h.tapText('Trouver ma municipalité');
    expect(find.byType(WebPage), findsOneWidget);
    expect(find.text('www.quebec.ca'), findsOneWidget);
    // Sans vue web, comme dans cet essai, le navigateur prend le relais.
    await h.tapText('Ouvrir dans le navigateur');
    expect(
      h.gateway.opened.single.path,
      '/gouvernement/portrait-quebec/repertoire-municipalites',
    );
    await h.tap(find.byTooltip('Fermer'));
    expect(find.text('Trouver ma municipalité'), findsOneWidget);
    await h.stop();
  });

  testWidgets('calcul rapide hors ligne puis enregistrement et restauration', (
    t,
  ) async {
    final h = await Harness.start(t);
    await h.tapText('Calcul rapide');
    await h.tapText('Revêtement de sol');
    expect(
      find.text('Remplissez les champs requis pour voir le résultat.'),
      findsOneWidget,
    );
    await h.enter('area', '120');
    await h.enter('boxCoverage', '20');
    await h.settle();
    expect(find.text('7 boîtes'), findsOneWidget);

    await h.enter('area', 'douze');
    await h.settle();
    expect(find.textContaining('Valeur non reconnue'), findsOneWidget);
    expect(find.text('7 boîtes'), findsNothing);
    await h.enter('area', '120');
    await h.settle();

    await h.tap(find.byTooltip('Enregistrer dans un projet'));
    await h.tapText('Nouveau projet');
    await t.enterText(find.byType(TextField).last, 'Chalet');
    await h.tapText('OK');
    await h.tapText('OK');
    final projects = await h.run(() => h.repo.watchProjects().first);
    expect(projects.single.name, 'Chalet');

    // Sauvegarde, suppression, restauration.
    await h.tap(find.byType(BackButton));
    await h.tapText('Projets');
    await h.tapText('Chalet');
    await h.menu('Sauvegarde du projet');
    final file = h.gateway.shared.entries.single;
    expect(file.key, 'Chalet.allure.json');
    await h.menu('Supprimer');
    await h.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    expect(find.text('Aucun projet pour l’instant.'), findsOneWidget);
    h.gateway.next = file.value;
    await h.tapText('Restaurer');
    await h.tapText('Achats');
    expect(find.text('7 boîtes'), findsOneWidget);
    await h.stop();
  });

  testWidgets('fichier de restauration invalide refusé', (t) async {
    final h = await Harness.start(t);
    h.gateway.next = utf8.encode('[1');
    await h.tapText('Restaurer');
    expect(find.textContaining('Fichier refusé'), findsOneWidget);
    await h.stop();
  });

  testWidgets(
    'dessiner une pièce, la modifier, annuler; matériaux recalculés',
    (t) async {
      late String project;
      final h = await Harness.start(
        t,
        seed: (r) async => project = await r.createProject('P'),
      );
      await h.tapText('P');
      await h.tapText('Nouveau plan');
      await h.tapText('OK');
      await h.tapText('Ajouter une pièce');
      await h.enter('length', '10');
      await h.enter('width', "12'");
      await h.tapText('OK');
      expect(find.textContaining('120 pi²'), findsWidgets);
      await h.tapText('Détails');

      // Porte sur le premier mur.
      await h.tapText('Mur 1');
      await h.tap(
        find.descendant(
          of: find.byType(PlanPanel),
          matching: find.text('Porte'),
        ),
      );
      await h.enter('offset', '2');
      await h.enter('width', '36');
      await h.enter('height', '84');
      await h.tapText('OK');
      expect(find.textContaining("3' × 7'"), findsOneWidget);

      // Longueur modifiée, puis annulée et rétablie.
      await h.tapText('Longueur intérieure (Pièce 1)');
      await h.enter('l', '15');
      await h.tapText('OK');
      expect(find.text("15'"), findsOneWidget);
      await h.tap(find.byTooltip('Annuler'));
      expect(find.text("10'"), findsOneWidget);
      await h.tap(find.byTooltip('Rétablir'));
      expect(find.text("15'"), findsOneWidget);

      // Cote verrouillée : erreur affichée dans la boîte, plan intact.
      await h.tapText('Verrouiller la cote confirmée');
      await h.tapText('Longueur intérieure (Pièce 1)');
      await h.enter('l', '16');
      await h.tapText('OK');
      expect(
        find.textContaining('verrouillée serait modifiée'),
        findsOneWidget,
      );
      await h.tapText('Annuler');

      final b = (await h.run(() => h.repo.loadProject(project)))!;
      final plan = b.plans.single.plan;
      expect(RoomTakeoff.of(plan, plan.rooms.values.single).floorArea, sf(180));
      expect(plan.openings.values.single.width, ft(3).si);
      final revisions = await h.run(
        () => h.repo.watchRevisions(b.plans.single.id).first,
      );
      expect(revisions.length, 1, reason: 'une seule révision par séance');
      await h.stop();
    },
  );

  testWidgets('glisser un mur sur le dessin déplace la géométrie, aimantée', (
    t,
  ) async {
    late (String, String) ids;
    final h = await Harness.start(
      t,
      size: const Size(1100, 800),
      seed: (r) async => ids = await seedHouse(r),
    );
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    await h.tapText('Salon');
    await h.tapText('Mur 1');
    final before = (await h.run(() => h.repo.loadPlan(ids.$2)))!;
    final canvas = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PlanPainter,
    );
    final p = (t.widget(canvas) as CustomPaint).painter! as PlanPainter;
    final drawn = p.scene.plan;
    final south = drawn.wallsOf(drawn.rooms.values.first).first;
    final a = toOffset(drawn.start(south)), b = toOffset(drawn.end(south));
    // Entre le coin et la fenêtre; un pied vers l'extérieur.
    await t.timedDragFrom(
      t.getTopLeft(canvas) + p.view.toScreen(Offset.lerp(a, b, .15)!),
      Offset(0, ft(1).si.toDouble() * p.view.scale),
      const Duration(milliseconds: 300),
    );
    await h.settle();
    final row = (await h.run(() => h.repo.loadProject(ids.$1)))!;
    final plan = row.plans.single;
    expect(plan.document, isNot(before.document));
    final side = plan.plan;
    final grown =
        side.sideLength(
          side.rooms.keys.first,
          side.wallsOf(side.rooms.values.first)[1].id,
        ) -
        ft(12);
    // L'élément suit exactement le doigt, sans retard.
    expect(grown, ft(1));
    // Les matériaux liés ont suivi, sans nouveau calcul.
    expect(row.estimates.length, 3);
    expect(
      row.estimates.first.value.lines.first.net > sf(16 * 12 + 12 * 10),
      isTrue,
    );
    await h.stop();
  });

  testWidgets('relevé au ruban : brouillon, puis confirmation', (t) async {
    late (String, String) ids;
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        ids = (p, await r.createPlan(p, 'RDC'));
      },
    );
    await h.tapText('P');
    await h.tapText('RDC');
    await h.menu('Allure Scan (relevé)');
    expect(
      find.textContaining('Mesure par caméra indisponible'),
      findsOneWidget,
    );
    for (final s in ['10', '12', '9.9', '12']) {
      await h.tapText('Ajouter un côté');
      await h.enter('length', s);
      await h.tapText('OK');
    }
    await h.see(find.text('Erreur de fermeture : 1 3/16"'));
    await h.see(find.textContaining('dépasse la tolérance'));
    await h.tapText('Répartir l’écart de fermeture');
    await h.tapText('Créer une pièce brouillon');
    var plan = (await h.run(() => h.repo.loadPlan(ids.$2)))!;
    expect(plan.document, contains('"status":"draft"'));
    await h.tapText('Détails');
    await h.tapText('Pièce 1');
    await h.tapText('Confirmer les dimensions');
    plan = (await h.run(() => h.repo.loadPlan(ids.$2)))!;
    expect(plan.document, isNot(contains('"status":"draft"')));
    await h.stop();
  });

  testWidgets('relevé par caméra simulé : recalage puis brouillon', (t) async {
    const channel = MethodChannel(ScanBridge.channelName);
    var calls = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'capabilities') {
        return {'support': 'roomCapture', 'device': 'fixture'};
      }
      expect((call.arguments as Map)['mode'], 'guidedPoints');
      if (calls++ == 0) throw PlatformException(code: 'permission_denied');
      return {
        'schema': 'allure.capture',
        'version': 1,
        'source': 'fixture',
        'device': 'fixture',
        'quality': 'limited',
        'corners': [
          [0.0, 0.0],
          [3.0, 0.0],
          [3.0, 2.0],
          [0.0, 2.0],
        ],
        'returnPoint': [0.0, 0.0],
        'height': 2.0,
      };
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    late (String, String) ids;
    final h = await Harness.start(
      t,
      settings: const AppSettings(language: 'fr', imperial: false),
      seed: (r) async {
        final p = await r.createProject('P');
        ids = (p, await r.createPlan(p, 'RDC'));
      },
    );
    await h.tapText('P');
    await h.tapText('RDC');
    await h.menu('Allure Scan (relevé)');
    await h.see(find.textContaining('Mesures par caméra indicatives'));
    expect(find.text('Numériser la pièce (LiDAR)'), findsOneWidget);
    await h.tapText('Pointer les coins à la caméra');
    expect(find.textContaining('Accès à la caméra refusé'), findsOneWidget);
    await h.tapText('Pointer les coins à la caméra');
    await h.see(find.textContaining('Suivi spatial limité'));
    // Le premier côté mesure en réalité 3,3 m : tout le relevé est recalé.
    await h.see(find.text('Côtés mesurés par caméra'));
    await h.tap(find.byIcon(Icons.straighten).first);
    await h.enter('real', '3,3');
    await h.tapText('OK');
    await h.see(find.text('Longueur de référence'));
    await h.tapText('Créer une pièce brouillon');
    expect(find.byType(SnackBar), findsNothing);
    final plan = (await h.run(() => h.repo.loadPlan(ids.$2)))!.plan;
    final room = plan.rooms.values.single;
    expect(room.status, RoomStatus.draft);
    expect(room.provenance, Provenance.fixture);
    expect(room.ceilingHeight, rat('22/10'));
    expect(RoomTakeoff.of(plan, room).floorArea.si, rat('726/100'));
    await h.stop();
  });

  testWidgets('deux points, portes relevées et journal d’essais', (t) async {
    const channel = MethodChannel(ScanBridge.channelName);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capabilities') {
        return {'support': 'guidedPoints', 'device': 'fixture'};
      }
      final args = call.arguments as Map;
      const head = {
        'schema': 'allure.capture',
        'version': 1,
        'source': 'fixture',
        'device': 'fixture',
        'quality': 'normal',
      };
      // Tous les textes de l'écran natif sont fournis.
      expect(
        (args['labels'] as Map).keys,
        containsAll(['firstPoint', 'openingLow', 'closeFirst', 'takePoint']),
      );
      if (args['mode'] == 'twoPoints') return {...head, 'distance': 3.03};
      return {
        ...head,
        'corners': [
          [0.0, 0.0],
          [4.0, 0.0],
          [4.0, 3.0],
          [0.0, 3.0],
        ],
        'returnPoint': [0.02, 0.0],
        'height': 2.4,
        'openings': [
          {
            'kind': 'door',
            'a': [1.0, 0.0],
            'b': [1.9, 0.0],
            'sill': 0.0,
            'height': 2.0,
          },
          {
            'kind': 'window',
            'a': [4.0, 1.0],
            'b': [4.0, 2.2],
            'sill': 0.9,
            'height': 1.2,
          },
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late (String, String) ids;
    final h = await Harness.start(
      t,
      settings: const AppSettings(language: 'fr', imperial: false),
      seed: (r) async {
        final p = await r.createProject('P');
        ids = (p, await r.createPlan(p, 'RDC'));
      },
    );
    await h.tapText('P');
    await h.tapText('RDC');
    await h.menu('Allure Scan (relevé)');
    await h.tapText('Mesurer une distance (deux points)');
    // La longueur au ruban corrigée remplace l'essai, sans le doubler.
    for (final tape in ['2', '3']) {
      await h.tap(find.text('Distance mesurée : 3,03 m'));
      await h.enter('real', tape);
      await h.tapText('OK');
    }
    await h.see(find.text('Ajouté au journal d’essais'));
    await h.tapText('Pointer les coins à la caméra');
    await h.tap(find.byTooltip('Journal d’essais'));
    final trials = await h.run(() => h.repo.watchTrials().first);
    expect(
      {for (final x in trials) x.kind},
      {TrialKind.distance, TrialKind.closure},
    );
    expect(trials.length, 2);
    await h.see(find.textContaining('Erreur maximale : 30 mm (1 %)'));
    await h.see(find.textContaining('Erreur maximale : 20 mm'));
    await h.tapText('Partager le tableau (CSV)');
    expect(
      utf8.decode(h.gateway.shared['allure-scan-essais.csv']!),
      contains(';3000;3030;30;1;ok'),
    );
    await h.tap(find.byTooltip('Supprimer').first);
    expect((await h.run(() => h.repo.watchTrials().first)).length, 1);
    await h.tap(find.byType(BackButton));
    await h.tapText('Créer une pièce brouillon');
    final plan = (await h.run(() => h.repo.loadPlan(ids.$2)))!.plan;
    expect(
      {for (final o in plan.openings.values) o.kind},
      {OpeningKind.door, OpeningKind.window},
    );
    await h.stop();
  });

  testWidgets('mesure ratée : notée comme échec, annulation ignorée', (
    t,
  ) async {
    const channel = MethodChannel(ScanBridge.channelName);
    final messenger = t.binding.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capabilities') {
        return {'support': 'guidedPoints', 'device': 'fixture'};
      }
      if (calls++ == 0) return null;
      throw PlatformException(code: 'failed');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final h = await Harness.start(
      t,
      seed: (r) async => r.createPlan(await r.createProject('P'), 'RDC'),
    );
    await h.tapText('P');
    await h.tapText('RDC');
    await h.menu('Allure Scan (relevé)');
    await h.tapText('Mesurer une distance (deux points)');
    expect(await h.run(() => h.repo.watchTrials().first), isEmpty);
    await h.tapText('Mesurer une distance (deux points)');
    final [x] = await h.run(() => h.repo.watchTrials().first);
    expect((x.failed, x.device), (true, 'fixture'));
    await h.stop();
  });

  testWidgets('comparer un relevé : accepter un changement', (t) async {
    late (String, String) ids;
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        ids = (
          p,
          await r.createPlan(
            p,
            'RDC',
            plan: Plan.empty.addRectangle(
              name: 'Salon',
              length: ft(10),
              width: ft(12),
              height: ft(8),
              thickness: inch(4),
            ),
          ),
        );
      },
    );
    await h.tapText('P');
    await h.tapText('RDC');
    await h.menu('Allure Scan (relevé)');
    for (final s in ['11', '12', '11', '12']) {
      await h.tapText('Ajouter un côté');
      await h.enter('length', s);
      await h.tapText('OK');
    }
    await h.tapText('Comparer à une pièce existante');
    await h.see(find.text('Déplacer le côté 2 vers l’extérieur'));
    expect(find.text("1'"), findsOneWidget);
    final apply = find.widgetWithText(
      FilledButton,
      'Appliquer les changements acceptés',
    );
    await h.reveal(apply);
    expect(
      t.widget<FilledButton>(apply).onPressed,
      isNull,
      reason: 'aucune décision',
    );
    await h.tapText('Accepter');
    await h.tap(apply);
    final row = (await h.run(() => h.repo.loadPlan(ids.$2)))!;
    final plan = row.plan;
    expect(
      formatRational(
        RoomTakeoff.of(
          plan,
          plan.rooms.values.single,
        ).floorArea.inUnit(Unit.squareFoot),
        decimals: 0,
      ),
      '132',
    );
    expect(
      (await h.run(() => h.repo.watchRevisions(ids.$2).first)).single.reason,
      'Avant intégration d’un relevé',
    );
    await h.stop();
  });

  testWidgets('comparer les quincailleries du Québec', (t) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        await r.saveEstimate(
          projectId: p,
          name: 'Gypse',
          calculatorId: 'drywall',
          params: {'area': sf(300)},
        );
      },
    );
    await h.tapText('P');
    await h.tapText('Achats');
    expect(find.textContaining('Canac · indicatif'), findsWidgets);
    for (final s in ['BMR', 'Patrick Morin', 'Réno-Dépôt', 'RONA']) {
      expect(find.textContaining('$s · '), findsWidgets, reason: s);
    }
    // Magasin préféré : ses prix passent d'abord, puis on revient.
    final bmr = find.ancestor(
      of: find.textContaining(RegExp(r'^BMR · \d+/')),
      matching: find.byType(ChoiceChip),
    );
    await h.tap(bmr);
    expect(find.textContaining('BMR · indicatif'), findsWidgets);
    await h.tap(bmr);
    expect(find.textContaining('BMR · indicatif'), findsNothing);
    // Prix d'un magasin retenu pour un article.
    await h.tap(find.byTooltip('Utiliser le prix de Patrick Morin').first);
    expect(find.text('Patrick Morin'), findsNothing);
    expect(find.textContaining('Patrick Morin'), findsWidgets);
    // Un magasin sans prix relevé s'ouvre en recherche.
    await h.tap(find.byType(TextButton).first);
    await h.tap(find.widgetWithText(ActionChip, 'Réno-Dépôt').last);
    expect(
      h.gateway.opened.last.queryParameters['q'],
      allOf(contains('site:renodepot.com'), isNot(contains('canac'))),
    );
    await h.stop();
  });

  testWidgets('prix, taxes et suivi des achats', (t) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        await r.saveEstimate(
          projectId: p,
          name: 'Sol',
          calculatorId: 'floor_covering',
          params: {'area': sf(120), 'boxCoverage': sf(20)},
        );
      },
    );
    await h.tapText('P');
    await h.tapText('Achats');
    // Prix indicatif de la région : 7 boîtes de 20 pi² à 1,99 $ le pi².
    expect(find.textContaining('Canac · indicatif'), findsOneWidget);
    expect(find.text('278,60\u00a0\$'), findsNWidgets(2));
    expect(find.textContaining('confirmez avant d’acheter'), findsOneWidget);
    // Une autre province change le détaillant et les taxes.
    await h.tap(find.byTooltip('Région des prix'));
    await h.tapText('Nouvelle-Écosse');
    await h.tapText('Combler les prix manquants par ces prix');
    await t.tapAt(const Offset(180, 20));
    await h.settle();
    expect(find.textContaining('TVH (14'), findsOneWidget);
    expect(find.textContaining('TVQ'), findsNothing);
    await h.tap(find.byTooltip('Région des prix'));
    await h.tapText('Québec');
    await t.tapAt(const Offset(180, 20));
    await h.settle();
    expect(find.textContaining('1 article sans prix'), findsOneWidget);
    await h.tapText('Ajouter un prix');
    await t.enterText(find.byType(TextField).first, '50,00');
    await h.tapText('OK');
    expect(find.text('350,00\u00a0\$'), findsNWidgets(2));
    expect(find.text('17,50\u00a0\$'), findsOneWidget);
    expect(find.text('34,91\u00a0\$'), findsOneWidget);
    expect(find.text('402,41\u00a0\$'), findsOneWidget);
    await h.tap(find.byTooltip('Augmenter : Acheté'));
    await h.tap(find.byTooltip('Augmenter : Acheté'));
    expect(find.text('Reste à acheter : 5'), findsOneWidget);
    await h.tap(find.byTooltip('Augmenter : Installé'));
    await h.tap(find.byTooltip('Diminuer : Acheté'));
    expect(find.text('1'), findsNWidgets(2));
    await h.stop();
  });

  testWidgets('demande de prix : partager, relire, confirmer', (t) async {
    final h = await Harness.start(
      t,
      seed: (r) async {
        final p = await r.createProject('P');
        await r.saveEstimate(
          projectId: p,
          name: 'Sol',
          calculatorId: 'floor_covering',
          params: {'area': sf(120), 'boxCoverage': sf(20)},
        );
      },
    );
    await h.tapText('P');
    await h.tapText('Achats');
    await h.tapText('Partager le tableau de prix');
    final sheet = utf8.decode(h.gateway.shared['P-prix.csv']!);
    // Le prix indicatif part avec sa page d'origine.
    expect(sheet, contains('Canac'));
    expect(sheet, contains('https://www.canac.ca/'));
    final rows = parseCsv(sheet).rows;
    rows[1]
      ..[3] = 'emballage'
      ..[4] = '52,25'
      ..[5] = 'Fournisseur local'
      ..[6] = '2026-12-20'
      ..[8] = '';
    rows.add([...rows[1]]..[0] = 'inconnu');
    h.gateway.next = utf8.encode(toCsv(rows, separator: ';'));
    await h.tapText('Lire un tableau rempli');
    expect(find.text('1 prix lu, 1 ligne refusée'), findsOneWidget);
    expect(find.textContaining('Ligne 3 : article absent'), findsOneWidget);
    // Rien n'est écrit avant la confirmation.
    await h.tapText('Annuler');
    expect(find.textContaining('Canac · indicatif'), findsOneWidget);
    await h.tapText('Lire un tableau rempli');
    await h.tapText('Utiliser ces prix');
    expect(
      find.textContaining('Fournisseur local · 2026-12-20'),
      findsOneWidget,
    );
    // Le prix remplacé reste dans l'historique.
    await h.tap(find.widgetWithText(TextButton, '365,75\u00a0\$'));
    await t.enterText(find.byType(TextField).first, '49,00');
    await h.tapText('OK');
    await h.tap(find.widgetWithText(TextButton, '343,00\u00a0\$'));
    expect(find.text('Historique des prix'), findsOneWidget);
    expect(
      find.text('2026-12-20 · 52,25\u00a0\$ · Fournisseur local'),
      findsOneWidget,
    );
    await h.tapText('Annuler');
    h.gateway.next = utf8.encode('a;b\n1;2');
    await h.tapText('Lire un tableau rempli');
    expect(find.textContaining('pas un tableau de prix'), findsOneWidget);
    await h.stop();
  });

  testWidgets('consigner puis retirer la vérification d’une règle', (t) async {
    final h = await Harness.start(t);
    await h.tap(find.byTooltip('Réglages'));
    await h.reveal(find.text('Référentiels à vérifier'));
    final button = find.text('Consigner une vérification');
    expect(find.textContaining('Vérifiée par'), findsNothing);
    await h.tap(button.first);
    await h.tapText('OK');
    expect(find.text('« Vérifié par » est requis.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('by')), 'A. Exemple, arch.');
    await t.enterText(find.byKey(const ValueKey('from')), '2026-02-31');
    await h.tapText('OK');
    expect(find.text('Date attendue : AAAA-MM-JJ'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('from')), '2025-04-17');
    await h.tapText('OK');
    expect(find.textContaining('Vérifiée par A. Exemple'), findsOneWidget);
    await h.tapText('Retirer la vérification');
    expect(find.textContaining('Vérifiée par'), findsNothing);
    await h.stop();
  });

  testWidgets(
    'sous-sol : le plan donne les longueurs, l’utilisateur le béton',
    (t) async {
      late String project;
      final h = await Harness.start(
        t,
        seed: (r) async {
          project = await r.createProject('P');
          await r.createPlan(
            project,
            'Bas',
            plan: Plan.empty.addRectangle(
              name: 'Cave',
              length: ft(28),
              width: ft(24),
              height: ft(8),
              thickness: Quantity.of(8, Unit.inch),
            ),
          );
        },
      );
      await h.tapText('P');
      await h.tapText('Bas');
      await h.tap(find.byTooltip('Matériaux du plan'));
      await h.tapText('Sous-sol : semelles, murs et dalle');
      // Rien n'est supposé : l'épaisseur est demandée.
      final card = find.widgetWithText(
        ExpansionTile,
        'Sous-sol : semelles, murs et dalle',
      );
      await h.reveal(card);
      expect(
        find.descendant(of: card, matching: find.textContaining('requis')),
        findsOneWidget,
      );
      await h.tap(find.descendant(of: card, matching: find.text('Compléter')));
      expect(find.byKey(const ValueKey('param-length')), findsNothing);
      for (final (k, v) in const [
        ('thickness', '8'),
        ('footingWidth', '20'),
        ('footingHeight', '8'),
        ('slab', '4'),
      ]) {
        await h.reveal(find.byKey(ValueKey('param-$k')));
        await h.enter(k, v);
      }
      await h.tap(find.byTooltip('Enregistrer'));
      await h.tapText('OK');
      late EstimateResult r;
      await t.runAsync(() async {
        final b = (await h.repo.loadProject(project))!;
        r = b.lists.singleWhere((x) => x.calculatorId == 'foundation').result!;
      });
      // Axe : 2 × (28 + 24) + 4 × 8 po; dalle de 672 pi².
      Quantity po(int v) => Quantity.of(v, Unit.inch);
      expect(r.line('concrete.slab').net, ft(28) * ft(24) * po(4));
      expect(r.line('concrete.footing').net, ft('320/3') * po(20) * po(8));
      await h.stop();
    },
  );

  testWidgets('vérifier 2D et 3D depuis le plan', (t) async {
    final h = await Harness.start(t, seed: seedHouse);
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    await h.menu('Vérifier 2D et 3D');
    expect(find.text('La 3D a les dimensions du plan'), findsOneWidget);
    expect(find.textContaining('Plus grand écart : 0 mm'), findsOneWidget);
    await h.stop();
  });

  testWidgets('exports PDF et CSV', (t) async {
    final h = await Harness.start(t, seed: seedHouse);
    await h.tapText('Maison Tremblay');
    for (final s in ['Exporter en CSV', 'Exporter en PDF']) {
      await h.menu(s);
      for (
        var i = 0;
        i < 20 && h.gateway.shared.length < (s.contains('CSV') ? 1 : 2);
        i++
      ) {
        await h.settle();
      }
    }
    final csv = utf8.decode(h.gateway.shared['Maison Tremblay.csv']!);
    expect(
      csv,
      contains('Plancher;Plancher flottant;pi²;312;10;343,2;20;18;360;'),
    );
    final pdf = h.gateway.shared['Maison Tremblay.pdf']!;
    expect(ascii.decode(pdf.sublist(0, 5)), '%PDF-');
    if (Platform.environment['ALLURE_PDF'] case final out?) {
      File(out).writeAsBytesSync(pdf);
    }
    await h.stop();
  });

  testWidgets('anglais et métrique, réglages conservés', (t) async {
    final h = await Harness.start(
      t,
      settings: const AppSettings(language: 'fr'),
    );
    await h.tap(find.byTooltip('Réglages'));
    await h.tapText('English');
    await h.tapText('Metric');
    final saved = AppSettings.fromMap(await h.run(() => h.repo.loadSettings()));
    expect(saved.language, 'en');
    expect(saved.imperial, isFalse);
    await h.tap(find.byType(BackButton));
    await h.tapText('Quick calc');
    await h.tapText('Paint & primer');
    await h.enter('area', '10');
    await h.settle();
    expect(find.text('2.33 L'), findsOneWidget);
    await h.stop();
  });

  group('accessibilité', () {
    for (final dark in [false, true]) {
      testWidgets(
        'cibles, libellés et contrastes (${dark ? 'sombre' : 'clair'})',
        (t) async {
          final handle = t.ensureSemantics();
          t.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          final h = await Harness.start(t, seed: seedHouse);
          Future<void> check(String where) async {
            for (final g in [
              androidTapTargetGuideline,
              labeledTapTargetGuideline,
              textContrastGuideline,
            ]) {
              await expectLater(
                t,
                meetsGuideline(g),
                reason: '$where : ${g.description}',
              );
            }
          }

          await check('accueil');
          await h.tapText('Maison Tremblay');
          await check('plans');
          await h.tapText('Matériaux');
          await check('matériaux');
          await h.tapText('Achats');
          await check('achats');
          await h.tapText('Plans');
          await h.tapText('Rez-de-chaussée');
          await check('éditeur');
          handle.dispose();
          await h.stop();
        },
      );
    }

    testWidgets('texte à 200 % sans débordement', (t) async {
      final h = await Harness.start(
        t,
        size: const Size(360, 740),
        textScale: 2,
        seed: seedHouse,
      );
      await h.tapText('Calcul rapide');
      await h.tapText('Gypse');
      await h.enter('area', '300');
      await h.settle();
      expect(t.takeException(), isNull);
      await h.stop();
    });
  });

  testWidgets('vue 3D : finition et structure', (t) async {
    final h = await Harness.start(t, seed: seedHouse);
    await h.tapText('Maison Tremblay');
    await h.tapText('Rez-de-chaussée');
    await h.tapText('3D');
    expect(t.takeException(), isNull);
    await h.tapText('Structure');
    expect(find.textContaining('non certifiés'), findsOneWidget);
    await h.tap(find.byTooltip('Tourner à droite'));
    expect(t.takeException(), isNull);
    await h.stop();
  });
}
