import 'dart:io';

import 'package:allure_engine/allure_engine.dart';

/// Produit docs/AUDIT-REGLES.md à partir du code. À lancer depuis
/// packages/allure_engine : `dart run tool/rules_audit.dart`.
void main() =>
    File('../../docs/AUDIT-REGLES.md').writeAsStringSync(rulesAudit());

/// Fichiers du moteur qui interrogent le registre des règles.
List<String> rulesUsers() => [
  for (final f in Directory('lib/src').listSync().whereType<File>())
    if (!f.path.endsWith('regulation.dart') &&
        f.readAsStringSync().contains('ruleBook'))
      f.uri.pathSegments.last,
];

String rulesAudit() {
  const names = {
    'edition': 'édition',
    'effectiveFrom': 'date d’effet',
    'reference': 'référence',
    'validatedBy': 'personne',
    'validatedOn': 'date de vérification',
  };
  const natures = {
    RuleNature.obligation: 'Obligation',
    RuleNature.recommendation: 'Référence',
    RuleNature.hypothesis: 'Hypothèse',
    RuleNature.manufacturer: 'Fabricant',
  };
  final users = rulesUsers();
  // Articles cités par la vue Structure.
  final cited = <String>{
    for (final f in Directory('lib/src').listSync().whereType<File>())
      if (!f.path.endsWith('regulation.dart'))
        for (final m in RegExp(
          r'9\.\d+(\.\d+)+',
        ).allMatches(f.readAsStringSync()))
          m.group(0)!,
  }.toList()..sort();
  final rules = ruleBook.rules;
  final out = StringBuffer('''
# Audit des règles

Fichier produit par `dart run tool/rules_audit.dart` dans `packages/allure_engine`; ne pas le modifier à la main. Un essai échoue s'il ne correspond plus au code.

Audit interne du code : il montre ce que l'application affirme et ce qu'elle bloque. **Ce n'est pas un avis de conformité.** Aucun professionnel n'a encore validé ces règles.

## Résultat
- Règles inscrites : ${rules.length}. Vérifiées : ${rules.where((r) => r.validation == RuleValidation.verified).length}.
- Calculs du moteur qui dépendent d'une règle : ${users.isEmpty ? 'aucun' : users.join(', ')}.
- Une règle non vérifiée, incomplète ou hors de ses dates bloque le calcul qui la demanderait (`RuleBook.require`, essais dans `budget_test.dart`).
- Une vérification se consigne dans les réglages; elle exige une personne, une date, une édition, une référence et une date d'effet.

## Règles
| Règle | Territoire | Nature | Édition | Date d’effet | Référence | Statut | Manque |
|---|---|---|---|---|---|---|---|
''');
  for (final r in rules) {
    out.writeln(
      '| ${r.title.fr} | ${r.jurisdiction.fr} | ${natures[r.nature]} '
      '| ${r.edition ?? '—'} '
      '| ${r.effectiveFrom?.toIso8601String().substring(0, 10) ?? '—'} '
      '| ${r.reference ?? '—'} '
      '| ${r.validation == RuleValidation.verified ? 'Vérifiée' : 'Non vérifiée'} '
      '| ${r.missing.map((m) => names[m]).join(', ')} |',
    );
  }
  out.write('''

Pages officielles lues par extraits le $rulesRead.

## Articles cités dans la vue Structure
${cited.join(', ')} (Colombie-Britannique, code 2012).

Ils servent de repères affichés avec leur source et la mention « non validé ». Le nombre et la longueur des clous de la liste de matériaux partent de ces repères; ce sont des hypothèses modifiables, et non une exigence du Québec.

## À faire par une personne compétente
1. Confirmer pour chaque projet l'édition applicable et la période de transition.
2. Relire les articles cités dans l'édition en vigueur au lieu du chantier.
3. Relire `HYPOTHESES.md`, surtout les calculs marqués « Non certifié ».
''');
  return '$out';
}
