import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:allure_construction/presentation/item_library.dart';
import 'package:allure_construction/app.dart';
import 'package:allure_construction/application/providers.dart';
import 'package:allure_construction/application/settings.dart';
import 'package:allure_construction/data/database.dart';
import 'package:allure_construction/data/repository.dart';
import 'package:allure_construction/export/file_gateway.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeGateway extends FileGateway {
  final shared = <String, Uint8List>{};
  Uint8List? next;

  @override
  Future<void> share(
    BuildContext c,
    String name,
    String mime,
    Uint8List b,
  ) async => shared[name] = b;
  @override
  Future<Uint8List?> pick() async => next;

  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

class Harness {
  Harness(this.tester, this.db, this.gateway);
  final WidgetTester tester;
  final AppDatabase db;
  final FakeGateway gateway;
  ProjectRepository get repo => ProjectRepository(db);

  static bool _fonts = false;

  /// Charge les vraies polices pour que les mises en page soient réalistes.
  static Future<void> loadFonts() async {
    if (_fonts) return;
    _fonts = true;
    final root = Platform.environment['FLUTTER_ROOT'];
    Future<ByteData> read(String p) async =>
        ByteData.sublistView(await File(p).readAsBytes());
    await (FontLoader('Roboto')
          ..addFont(read('assets/fonts/Roboto-Regular.ttf'))
          ..addFont(read('assets/fonts/Roboto-Bold.ttf')))
        .load();
    if (root != null) {
      await (FontLoader('MaterialIcons')..addFont(
            read(
              '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ),
          ))
          .load();
    }
  }

  static Future<Harness> start(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(language: 'fr'),
    Size size = const Size(400, 860),
    double textScale = 1,
    Future<void> Function(ProjectRepository)? seed,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    lastItemCategory = ItemCategory.kitchen;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase(NativeDatabase.memory());
    final gateway = FakeGateway();
    await tester.runAsync(() async {
      await loadFonts();
      await seed?.call(ProjectRepository(db));
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          initialSettingsProvider.overrideWithValue(settings),
          fileGatewayProvider.overrideWithValue(gateway),
        ],
        child: const AllureApp(),
      ),
    );
    final h = Harness(tester, db, gateway);
    await h.settle();
    return h;
  }

  /// Laisse SQLite et les animations se terminer.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 5),
      );
    }
  }

  /// Fait défiler jusqu'à [f] puis vérifie qu'il est unique.
  Future<void> see(Finder f) async {
    await reveal(f);
    expect(f, findsOneWidget);
  }

  Future<void> reveal(Finder f) async {
    // Les listes sont construites à la demande : défiler jusqu'à l'élément.
    if (f.evaluate().isEmpty) {
      final grids = find.byType(GridView);
      final lists = grids.evaluate().isEmpty ? find.byType(ListView) : grids;
      if (lists.evaluate().isNotEmpty) {
        // `first` : les champs de texte contiennent aussi un `Scrollable`.
        final list = find
            .descendant(of: lists.last, matching: find.byType(Scrollable))
            .first;
        tester.state<ScrollableState>(list).position.jumpTo(0);
        await tester.pump();
        await tester.scrollUntilVisible(f, 80, scrollable: list);
      }
    }
    // Seulement les défilements verticaux : `ensureVisible` décalerait aussi
    // les onglets, ce qu'aucun utilisateur ne fait en touchant un élément.
    final element = f.evaluate().single;
    for (
      var s = Scrollable.maybeOf(element, axis: Axis.vertical);
      s != null;
      s = Scrollable.maybeOf(s.context, axis: Axis.vertical)
    ) {
      await s.position.ensureVisible(element.renderObject!, alignment: 0.5);
    }
    // Barres d'outils : un défilement horizontal que l'utilisateur fait aussi.
    if (find
        .ancestor(of: f, matching: find.byType(SingleChildScrollView))
        .evaluate()
        .isNotEmpty) {
      await Scrollable.maybeOf(
        element,
        axis: Axis.horizontal,
      )?.position.ensureVisible(element.renderObject!, alignment: 0.5);
    }
    await tester.pump();
  }

  Future<void> tap(Finder f) async {
    await reveal(f);
    await tester.tap(f);
    await settle();
  }

  /// Image de l'écran, pour contrôle à l'œil : `ALLURE_SHOTS=<dossier>`.
  Future<void> shot(String name, {String? folder}) async {
    folder ??= Platform.environment['ALLURE_SHOTS'];
    if (folder == null) return;
    await tester.runAsync(() async {
      final view = tester.binding.renderViews.first;
      // Seul accès à l'image complète, boîtes de dialogue comprises.
      // ignore: invalid_use_of_protected_member
      final layer = view.layer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
      final png = await image.toByteData(format: ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> menu(String entry) async {
    await tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.more_vert),
      ),
    );
    await tapText(entry);
  }

  Future<void> tapText(String s) =>
      tap(find.text(s).evaluate().isEmpty ? find.text(s) : find.text(s).last);

  Future<void> enter(String key, String value) async {
    final f = find.byKey(ValueKey('param-$key')).last;
    await reveal(f);
    await tester.enterText(f, value);
    await tester.pump();
  }

  Future<void> stop() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<T> run<T>(Future<T> Function() f) async =>
      (await tester.runAsync(f)) as T;
}

Quantity ft(Object v) => Quantity.of(v, Unit.foot);
Quantity inch(Object v) => Quantity.of(v, Unit.inch);
Quantity sf(Object v) => Quantity.of(v, Unit.squareFoot);

/// Projet de démonstration : deux pièces, porte mitoyenne, fenêtres.
Future<(String, String)> seedHouse(ProjectRepository repo) async {
  final project = await repo.createProject('Maison Tremblay');
  var p = Plan.empty.addRectangle(
    name: 'Salon',
    length: ft(16),
    width: ft(12),
    height: ft(8),
    thickness: inch('9/2'),
  );
  final [south, east, ...] = p.walls.keys.toList();
  p = p
      .addAdjacent(
        wallId: east,
        name: 'Chambre',
        depth: ft(10),
        thickness: inch('9/2'),
      )
      .addOpening(
        wallId: east,
        kind: OpeningKind.door,
        offset: ft(2),
        width: inch(32),
        height: inch(80),
        sill: ft(0),
      )
      .addOpening(
        wallId: south,
        kind: OpeningKind.window,
        offset: ft(5),
        width: ft(5),
        height: ft(4),
        sill: ft(3),
      );
  final plan = await repo.createPlan(project, 'Rez-de-chaussée', plan: p);
  final rooms = p.rooms.keys.toList();
  await repo.saveEstimate(
    projectId: project,
    name: 'Plancher',
    calculatorId: 'floor_covering',
    params: {'boxCoverage': sf(20)},
    planId: plan,
    roomIds: rooms,
  );
  await repo.saveEstimate(
    projectId: project,
    name: 'Peinture',
    calculatorId: 'paint',
    params: {'canSize': Quantity.of('3.78', Unit.litre)},
    planId: plan,
    roomIds: rooms,
  );
  await repo.saveEstimate(
    projectId: project,
    name: 'Ossature',
    calculatorId: 'wall_framing',
    params: {},
    planId: plan,
    roomIds: rooms,
  );
  return (project, plan);
}
