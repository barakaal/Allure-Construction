import 'package:allure_construction/data/repository.dart';
import 'package:allure_engine/allure_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  testWidgets('ambiances : visuel sans enregistrer, puis appliquer', (t) async {
    late String id;
    String? clipboard;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'Clipboard.setData') {
          clipboard = (c.arguments as Map)['text'] as String;
        }
        return c.method == 'Clipboard.getData' ? {'text': clipboard} : null;
      },
    );
    final h = await Harness.start(
      t,
      seed: (r) async {
        var plan = Plan.empty.addRectangle(
          name: 'Salon de Léa',
          length: ft(16),
          width: ft(13),
          height: ft(8),
          thickness: inch('9/2'),
        );
        plan = furnishRoom(plan, plan.rooms.keys.single, roomKit('living'));
        id = await r.createPlan(
          await r.createProject('Maison'),
          'RDC',
          plan: plan,
        );
      },
    );
    Future<Plan> saved() =>
        h.run(() async => (await h.repo.loadPlan(id))!.plan);
    final before = await saved(), room = before.rooms.keys.single;
    await h.tapText('Maison');
    await h.tapText('RDC');
    await h.tapText('3D');
    await h.tapText('Décor');
    await h.tapText('Idées d’ambiance');
    await h.tapText('Forêt');
    expect(find.text('Visuel indicatif, non enregistré'), findsOneWidget);
    await h.shot('ambiance');
    await h.see(find.textContaining('Fenêtres : 0 %'));
    expect((await saved()).toJson(), before.toJson());

    // Fermer sans appliquer : le plan revient.
    await t.tapAt(const Offset(200, 120));
    await h.settle();
    expect(find.text('Idées d’ambiance'), findsNothing);
    expect((await saved()).toJson(), before.toJson());

    // Appliquer : une seule modification, annulable; mesures intactes.
    await h.tapText('Décor');
    await h.tapText('Idées d’ambiance');
    await h.tapText('Forêt');
    await h.tapText('Appliquer');
    final after = await saved();
    expect(after.rooms[room]!.paint, 'BFD0C3');
    expect(measuredPart(after), measuredPart(before));
    await h.tap(find.byTooltip('Annuler'));
    expect((await saved()).toJson(), before.toJson());

    // Idée venue d'un assistant externe.
    await h.tapText('Décor');
    await h.tapText('Idées d’ambiance');
    await h.tapText('Demander à une IA');
    await h.shot('ia');
    await h.tapText('Copier la demande');
    expect(clipboard, isNot(contains('Léa')));
    expect(clipboard, contains('"R1"'));
    clipboard =
        '{"name":"Chalet","rooms":[{"room":"R1","wall_color":"AABBCC",'
        '"floor":"carpet","height":3,"why":"Doux."}]}';
    await h.tapText('Coller la réponse');
    expect(find.text('Chalet · proposée par une IA'), findsOneWidget);
    await h.reveal(find.textContaining('1 élément de la réponse'));
    await h.shot('ia_reponse');
    expect(find.textContaining('Le revêtement change dans'), findsOneWidget);
    expect((await saved()).toJson(), before.toJson());
    await h.tapText('Demander à une IA');
    clipboard = 'Désolé, je ne peux pas.';
    await h.tapText('Coller la réponse');
    expect(find.textContaining('Réponse illisible'), findsOneWidget);
    await h.stop();
  });
}
