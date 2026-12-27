import 'dart:io';

import 'package:allure_construction/application/settings.dart';
import 'package:allure_construction/l10n/app_localizations.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Captures pour les fiches des magasins, aux tailles exigées :
/// `ALLURE_STORE=dossier flutter test --enable-impeller --enable-flutter-gpu
/// test/app/store_shots_test.dart`. Maison fictive, écrans réels de
/// l'application. Sans dossier, rien n'est produit.
const _formats = {
  'android': (Size(432, 768), 2.5, TargetPlatform.android),
  'iphone': (Size(440, 956), 3.0, TargetPlatform.iOS),
  'ipad': (Size(1032, 1376), 2.0, TargetPlatform.iOS),
};

/// Rez-de-chaussée de 28 × 24 pi, quatre pièces meublées.
Plan _house(bool fr) {
  var p = Plan.empty;
  for (final (kit, x, y, w, d) in const [
    ('living', 0, 0, 16, 13),
    ('bedroom', 16, 0, 12, 13),
    ('kitchen', 0, 13, 16, 11),
    ('office', 16, 13, 12, 11),
  ]) {
    p = p.addRectangle(
      name: fr ? roomKit(kit).name.fr : roomKit(kit).name.en,
      length: ft(w),
      width: ft(d),
      height: ft(8),
      thickness: inch('9/2'),
      // Cotes intérieures : une épaisseur de mur s'ajoute entre deux pièces.
      origin: Pt(
        x == 0 ? rat(0) : (ft(x) + inch('9/2')).si,
        y == 0 ? rat(0) : (ft(y) + inch('9/2')).si,
      ),
    );
  }
  final ids = p.rooms.keys.toList();
  Wall between(int a, int b) => p.walls.values.firstWhere(
    (w) =>
        p.roomsOf(w.id).map((r) => r.id).toSet().containsAll([ids[a], ids[b]]),
  );
  Plan door(Wall w, Object at) => addOpeningAt(
    p,
    openingStyles.firstWhere((s) => s.id == 'swing'),
    w.id,
    ft(at).si,
    step: rat('1/100'),
  );
  for (final (a, b) in const [(0, 1), (0, 2), (2, 3)]) {
    p = door(between(a, b), 3);
  }
  for (final w in p.walls.values.toList()) {
    if (p.roomsOf(w.id).length != 1) continue;
    final front = p.start(w).y == rat(0) && p.end(w).y == rat(0);
    if (front && p.roomsOf(w.id).single.id == ids[0]) p = door(w, 13);
    p = p.addOpening(
      wallId: w.id,
      kind: OpeningKind.window,
      offset: ft(front ? 4 : '7/2'),
      width: ft(front ? 5 : 4),
      height: ft(4),
      sill: ft(3),
    );
  }
  for (final (i, kit) in const [
    (0, 'living'),
    (1, 'bedroom'),
    (2, 'kitchen'),
    (3, 'office'),
  ]) {
    p = furnishRoom(p, ids[i], roomKit(kit));
  }
  final roof = RoofSpec.standard(RoofType.gable);
  return p.updateShell(
    p.shell.copyWith(
      roof: () => roof,
      foundation: () => FoundationSpec.standard(FoundationType.crawl),
    ),
  );
}

/// La police système d'Apple n'existe pas ici : Roboto la remplace.
Future<void> _appleFonts() async {
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    final loader = FontLoader(family);
    for (final f in ['Regular', 'Bold']) {
      loader.addFont(
        File('assets/fonts/Roboto-$f.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
    }
    await loader.load();
  }
}

void main() {
  final folder = Platform.environment['ALLURE_STORE'];
  for (final lang in const ['fr', 'en']) {
    for (final MapEntry(key: device, value: (size, ratio, platform))
        in _formats.entries) {
      testWidgets('magasin $device $lang', skip: folder == null, (t) async {
        debugDefaultTargetPlatformOverride = platform;
        // Vraies ombres : l'essai les remplace sinon par des traits noirs.
        debugDisableShadows = false;
        final l = lookupAppLocalizations(Locale(lang));
        final fr = lang == 'fr';
        await t.runAsync(_appleFonts);
        late String project, plan;
        final h = await Harness.start(
          t,
          size: size,
          settings: AppSettings(language: lang),
          seed: (r) async {
            project = await r.createProject(
              fr ? 'Maison d’exemple' : 'Sample house',
            );
            plan = await r.createPlan(
              project,
              fr ? 'Niveau 1' : 'Level 1',
              plan: _house(fr),
            );
          },
        );
        t.view
          ..devicePixelRatio = ratio
          ..physicalSize = size * ratio;
        await h.settle();
        Directory('$folder/$device-$lang').createSync(recursive: true);
        Future<void> shot(String name) =>
            h.shot('$device-$lang/$name', folder: folder);
        Future<void> go(String path) async {
          GoRouter.of(t.element(find.byType(Scaffold).first))
              .go('/project/$project$path');
          await h.settle();
        }

        /// Attend la première lumière, la laisse s'affiner [fine] sans rien
        /// dessiner (une puce simulée y passerait son temps), puis dessine.
        Future<void> light(Duration fine) async {
          bool waits() => t
              .widgetList<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .any((p) => p.value == null);
          Future<void> rest(Duration d) =>
              t.runAsync(() => Future<void>.delayed(d));
          await t.pump();
          await rest(const Duration(seconds: 1));
          await t.pump();
          for (var i = 0; i < 300 && waits(); i++) {
            await rest(const Duration(milliseconds: 200));
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(waits(), isFalse);
          await rest(fine);
          for (var i = 0; i < 4; i++) {
            await t.pump(const Duration(milliseconds: 900));
          }
        }

        await go('/plan/$plan');
        await shot('2_plan');
        await h.tapText(l.view3d);
        await shot('3_piece_3d');
        await h.tapText(l.structureView);
        await shot('5_structure');
        await h.tap(find.byTooltip(l.materialsFromPlan));
        await shot('6_materiaux');
        await go('/house');
        await t.tap(find.text(fr ? 'Réel' : 'Real'));
        await light(const Duration(seconds: 15));
        await shot('1_maison');
        await t.tap(find.text(l.visitHouse));
        await t.pump();
        await light(const Duration(seconds: 60));
        await shot('4_visite');
        // Quitter le mode réel avant les écrans dessinés.
        await go('');
        await go('/house');
        await t.tap(find.text(fr ? 'Dessin' : 'Drawing'));
        await h.settle();
        await h.tap(find.byIcon(Icons.foundation).last);
        await shot('7_fondation');
        await h.stop();
        debugDefaultTargetPlatformOverride = null;
        debugDisableShadows = true;
      });
    }
  }
}
