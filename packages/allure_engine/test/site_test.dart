import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

void main() {
  test('chaque calcul mène à une étape, et aucune étape n’est orpheline', () {
    final ids = {
      for (final c in [...catalog, ...planCalculators]) c.id,
      ...envelopeCalculators,
    };
    final used = {for (final s in siteSteps) ...s.from};
    expect(ids.difference(used), isEmpty);
    expect(used.difference(ids), isEmpty);
    expect({for (final s in siteSteps) s.id}, hasLength(siteSteps.length));
  });

  test('étapes selon le contenu, dans l’ordre du chantier', () {
    final ids = [
      for (final s in stepsFor({'paint', 'wall_framing'})) s.id,
    ];
    expect(ids, [
      'permits',
      'measures',
      'walls',
      'paint',
      'inspection',
      'papers',
    ]);
    final stages = [for (final s in siteSteps) s.stage.index];
    expect(stages, [...stages]..sort());
  });
}
