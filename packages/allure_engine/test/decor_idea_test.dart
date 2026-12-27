import 'dart:convert';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

Quantity ft(Object v) => Quantity.of(v, Unit.foot);

Plan house() {
  var p = Plan.empty.addRectangle(
    name: 'Chambre de Léa',
    length: ft(16),
    width: ft(13),
    height: ft(8),
    thickness: Quantity.of('9/2', Unit.inch),
  );
  p = furnishRoom(p, p.rooms.keys.single, roomKit('living'));
  p = p.addRectangle(
    name: 'Bain',
    length: ft(9),
    width: ft(7),
    height: ft(8),
    thickness: Quantity.of('9/2', Unit.inch),
    origin: Pt(rat(10), rat(0)),
  );
  return furnishRoom(p, p.rooms.keys.last, roomKit('bathroom'));
}

void main() {
  final plan = house(), rooms = plan.rooms.keys.toList();

  test('aucune ambiance ne touche aux mesures ni aux dimensions 3D', () {
    for (final m in decorMoods) {
      final p = moodIdea(plan, m, rooms).applyTo(plan);
      expect(measuredPart(p), measuredPart(plan), reason: m.id);
      expect(jsonEncode(p.toJson()), isNot(jsonEncode(plan.toJson())));
      expect([for (final c in checkDimensions(p)) c.ok], everyElement(isTrue));
      for (final r in rooms) {
        final a = RoomTakeoff.of(plan, plan.rooms[r]!);
        final b = RoomTakeoff.of(p, p.rooms[r]!);
        expect(b.floorArea, a.floorArea);
      }
    }
  });

  test('choix expliqués par des faits du plan, toujours les mêmes', () {
    final a = moodIdea(plan, decorMoods.first, rooms);
    final b = moodIdea(plan, decorMoods.first, rooms);
    final living = a.rooms[rooms.first]!, bath = a.rooms[rooms.last]!;
    expect(
      [for (final w in living.why) w.fr],
      [for (final w in b.rooms[rooms.first]!.why) w.fr],
    );
    // Aucune fenêtre dessinée : ton clair.
    expect(living.paint, decorMoods.first.light);
    expect(living.why[1].fr, contains('0 %'));
    expect(bath.floor, decorMoods.first.wetFloor);
    expect(bath.why.last.fr, contains('carrelage'));
    for (final m in decorMoods) {
      for (final c in [m.light, m.deep, ...m.colors.values]) {
        expect(c, matches(r'^[0-9A-F]{6}$'));
      }
      expect(floorFinishes.keys, containsAll([m.floor, m.wetFloor]));
      expect(m.colors.keys, containsAll(DecorRole.values));
    }
  });

  test('plancher de famille différente : signalé', () {
    final idea = moodIdea(plan, decorMoods.first, rooms);
    expect(idea.newFloors(plan), isNot(contains('Chambre de Léa')));
    expect(const DecorIdea(Bi('', ''), {}).newFloors(plan), isEmpty);
    expect(
      DecorIdea(const Bi('', ''), {
        rooms.first: const RoomLook(floor: 'carpet'),
      }).newFloors(plan),
      ['Chambre de Léa'],
    );
  });

  test('constats : objets qui se chevauchent, pièce sans lumière', () {
    final sofa = plan.items.values.firstWhere((i) => i.type == 'sofa');
    final p = plan.addItem(
      newItem(itemType('coffee_table'), plan).copyWith(at: sofa.at),
    );
    final notes = decorNotes(p, rooms.first);
    expect(notes.any((n) => n.items.contains(sofa.id)), isTrue);
    expect(notes.any((n) => n.text.fr.contains('éclairage')), isFalse);
  });

  group('IA', () {
    test('demande : mesures et numéros, aucun nom', () {
      final q = ideaRequest(plan, rooms, lang: 'fr', wish: 'chalet');
      expect(q, isNot(contains('Léa')));
      expect(q, isNot(contains('Bain')));
      expect(q, contains('"R2"'));
      expect(q, contains('chalet'));
      for (final id in [...rooms, ...plan.items.keys]) {
        expect(id.length < 4 || !q.contains(id), isTrue);
      }
    });

    test('réponse : seules les apparences connues passent', () {
      final r = readIdea('''Voici :
```json
{"name":"Chalet","rooms":[
 {"room":"R1","wall_color":"#aabbcc","floor":"walnut",
  "colors":{"fabric":"112233","walls":"000000","wood":"bleu"},
  "why":"Chaud.","length":99,"walls":[1,2]},
 {"room":"R9","wall_color":"000000"}],
 "delete":true}
```''', rooms);
      final look = r.idea.rooms[rooms.first]!;
      expect((look.paint, look.floor), ('AABBCC', 'walnut'));
      expect(look.colors, {DecorRole.fabric: '112233'});
      expect(r.ignored, 6);
      final p = r.idea.applyTo(plan);
      expect(measuredPart(p), measuredPart(plan));
      expect(p.rooms[rooms.first]!.paint, 'AABBCC');
    });

    test('réponses inutilisables : refusées', () {
      for (final s in [
        '',
        'Bonjour',
        '{',
        '[]',
        '{"rooms":3}',
        '{"rooms":[]}',
        '{"rooms":[{"room":"R1","floor":"lava"}]}',
        '{"rooms":[{"room":"R1"}]}',
        '{${' ' * maxIdeaLength}}',
      ]) {
        expect(() => readIdea(s, rooms), throwsFormatException, reason: s);
      }
    });
  });
}
