import 'dart:math';
import 'dart:ui' show ImageByteFormat;

import 'package:allure_construction/application/settings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Contraste de chaque texte visible : couleur déclarée contre le fond réel,
/// pris comme la couleur la plus fréquente autour des lettres. L'outil fourni
/// avec Flutter se trompe sur les lettres fines, dont il lit les bords fondus.
/// Les commandes inactives sont exemptées, comme dans les WCAG.
Future<List<String>> _contrast(WidgetTester t) async {
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  final size = t.view.physicalSize / t.view.devicePixelRatio;
  final pixels = (await t.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & t.view.physicalSize,
      pixelRatio: 1 / t.view.devicePixelRatio,
    );
    return (await image.toByteData(format: ImageByteFormat.rawStraightRgba))!;
  }))!;
  final screen = Offset.zero & size, bad = <String>[];
  for (final e in find.byType(RichText).hitTestable().evaluate()) {
    final box = e.renderObject! as RenderParagraph, text = box.text;
    final style = text.style, color = style?.color;
    final words = text.toPlainText().trim();
    // Une icône est aussi un texte, dans une police à part.
    if (color == null ||
        words.isEmpty ||
        style?.fontFamily == 'MaterialIcons' ||
        color.a < .5) {
      continue;
    }
    final rect = (box.localToGlobal(Offset.zero) & box.size).intersect(screen);
    if (rect.width < 4 || rect.height < 4) continue;
    final count = <int, int>{};
    for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
      for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
        final c = pixels.getUint32((y * size.width.toInt() + x) * 4) >> 8;
        count[c] = (count[c] ?? 0) + 1;
      }
    }
    if (count.isEmpty) continue;
    final most = count.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final back = Color(0xFF000000 | most);
    final a = Color.alphaBlend(color, back).computeLuminance();
    final b = back.computeLuminance();
    final ratio = (max(a, b) + .05) / (min(a, b) + .05);
    final px = box.textScaler.scale(style?.fontSize ?? 14);
    final bold = (style?.fontWeight ?? FontWeight.normal).value >= 700;
    final need = px >= 24 || (bold && px >= 18.66) ? 3.0 : 4.5;
    if (ratio < need) {
      bad.add('« $words » contraste ${ratio.toStringAsFixed(2)} < $need');
    }
  }
  return bad;
}

/// Chaque écran, sur plusieurs tailles, langues, thèmes et tailles de texte :
/// aucun débordement, cibles assez grandes, nommées et contrastées. Tous les
/// écrans fautifs sont listés d'un coup.
void main() {
  testWidgets('la mesure de contraste voit un texte trop pâle', (t) async {
    await t.runAsync(Harness.loadFonts);
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Roboto'),
        home: const Material(
          color: Colors.white,
          child: Column(
            children: [
              Text('Net', style: TextStyle(color: Colors.black)),
              Text('Pâle', style: TextStyle(color: Color(0xFFBBBBBB))),
            ],
          ),
        ),
      ),
    );
    expect(await _contrast(t), [startsWith('« Pâle » contraste 1.9')]);
  });

  for (final (name, size, scale, dark, settings) in [
    (
      'petit téléphone, texte à 200 %, français',
      const Size(360, 740),
      2.0,
      false,
      const AppSettings(language: 'fr'),
    ),
    (
      'très petit écran, anglais',
      const Size(320, 640),
      1.0,
      true,
      const AppSettings(language: 'en'),
    ),
    (
      'pliable ouvert, sombre, anglais',
      const Size(690, 830),
      1.0,
      true,
      const AppSettings(language: 'en'),
    ),
    (
      'tablette couchée, métrique, français',
      const Size(1200, 800),
      1.0,
      false,
      const AppSettings(language: 'fr', imperial: false),
    ),
  ]) {
    testWidgets(name, (t) async {
      final handle = t.ensureSemantics();
      t.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      final problems = <String>[];
      final report = FlutterError.onError;
      var where = '';
      FlutterError.onError = (d) =>
          problems.add('$where : ${d.exceptionAsString().split('\n').first}');
      late String project, plan;
      final h = await Harness.start(
        t,
        size: size,
        textScale: scale,
        settings: settings,
        seed: (r) async {
          (project, plan) = await seedHouse(r);
        },
      );
      Future<void> check(String at) async {
        where = at;
        await h.settle();
        for (final g in [
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          final e = await g.evaluate(t);
          if (!e.passed) problems.add('$at : ${e.reason}');
        }
        problems.addAll([for (final p in await _contrast(t)) '$at : $p']);
        await h.shot('qa_${size.width.toInt()}_$at');
      }

      Future<void> go(String at, String path) async {
        where = at;
        GoRouter.of(t.element(find.byType(Scaffold).first)).go(path);
        await check(at);
      }

      final base = '/project/$project';
      await check('accueil');
      await go('calcul', '/calc/paint');
      await go('reglages', '/settings');
      await go('projet', base);
      for (var i = 1; i < 4; i++) {
        where = 'onglet$i';
        await t.ensureVisible(find.byType(Tab).at(i));
        await t.pumpAndSettle();
        await t.tap(find.byType(Tab).at(i));
        await check('onglet$i');
      }
      await go('nouveau_calcul', '$base/estimate/new?calc=paint&plan=$plan');
      await go('niveaux', '$base/levels');
      await go('maison', '$base/house');
      for (final (icon, name) in const [
        (Icons.foundation, 'fondation'),
        (Icons.roofing, 'toit'),
      ]) {
        where = name;
        await h.tap(find.byIcon(icon).last);
        if (name == 'fondation') {
          await h.tap(find.byType(InkWell).hitTestable().at(1));
        }
        await check(name);
        await t.tapAt(const Offset(100, 90));
        await h.settle();
      }
      await go('plan', '$base/plan/$plan');
      await go('scan', '$base/plan/$plan/scan');
      FlutterError.onError = report;
      expect(problems.toSet().join('\n\n'), isEmpty);
      handle.dispose();
      await h.stop();
    });
  }
}
