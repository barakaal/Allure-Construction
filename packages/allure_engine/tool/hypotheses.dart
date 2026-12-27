import 'dart:io';

import 'package:allure_engine/allure_engine.dart';

/// Produit docs/HYPOTHESES.md à partir du catalogue : la revue ne peut pas
/// s'écarter du code. À lancer depuis packages/allure_engine.
void main() =>
    File('../../docs/HYPOTHESES.md').writeAsStringSync(hypothesesDoc());

String _value(ParamSpec p) => switch (p.initial) {
  null => 'aucune',
  final Quantity q => () {
    final u = p.kind == ParamKind.quantity
        ? (p.fallback! as (String, Unit)).$2
        : p.kind == ParamKind.percent
        ? Unit.percent
        : Unit.each;
    final v = formatRational(q.inUnit(u), decimals: 3, separator: ',');
    return u == Unit.each ? v : '$v ${u.symbol('fr')}';
  }(),
  final bool b => b ? 'oui' : 'non',
  final Object o => p.choices[o]?.fr ?? '$o',
};

String hypothesesDoc() {
  const sources = {
    ParamSource.hypothesis: 'Hypothèse modifiable',
    ParamSource.manufacturer: 'Fiche du fabricant',
    ParamSource.approvedPlan: 'Plan approuvé',
  };
  final all = [
    ...catalog,
    for (final c in planCalculators)
      if (!catalog.contains(c)) c,
  ];
  final out = StringBuffer('''
# Revue des hypothèses des calculateurs

Fichier produit par `dart run tool/hypotheses.dart` dans `packages/allure_engine`; ne pas le modifier à la main. Un essai échoue s'il ne correspond plus au code.

**Portée.** Chaque valeur de départ, supposition et limite est affichée à l'utilisateur et modifiable. Cette liste a été relue contre SPEC.md et le code. **Aucun professionnel ne l'a validée.** Les calculs « non certifiés » touchent la structure, les fondations ou les réseaux : ils comptent ce qu'un plan approuvé décrit, sans rien dimensionner.

${all.length} calculateurs, dont ${all.where((c) => c.status == ResultStatus.nonCertified).length} non certifiés.
''');
  for (final f in Family.values) {
    final group = all.where((c) => c.family == f);
    if (group.isEmpty) continue;
    out.write('\n## ${f.label.fr}\n');
    for (final c in group) {
      out.write(
        '\n### ${c.name.fr} (`${c.id}`, version ${c.version})\n'
        '${c.status == ResultStatus.nonCertified ? '\n**Non certifié.**\n' : ''}',
      );
      final given = [
        for (final p in c.params)
          if (sources[p.source] case final s?) (p, s),
      ];
      if (given.isNotEmpty) {
        out.write('\n| Valeur | Départ | Origine attendue |\n|---|---|---|\n');
        for (final (p, s) in given) {
          out.write(
            '| ${p.label.fr}${p.optional ? ' (facultatif)' : ''} | ${_value(p)} | $s |\n',
          );
        }
      }
      final notes = _notes(c);
      if (notes.isNotEmpty) {
        out.write('\n${notes.map((n) => '- ${n.fr}\n').join()}');
      }
    }
  }
  return '$out';
}

/// Suppositions et limites énoncées par le calcul lui-même.
Set<Bi> _notes(Calculator c) {
  final Computed r;
  try {
    r = c.compute(
      Params.validate(c.params, {
        for (final p in c.params)
          p.key:
              p.initial ??
              (p.kind == ParamKind.count
                  ? Quantity.count(2)
                  : Quantity.of(p.key == 'footingWidth' ? 2 : 1, p.imperial)),
      }),
    );
  } on EngineException {
    // Réservé aux plans : ses avis dépendent du dessin.
    return {
      const Bi(
        'Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.',
        'Computed from a plan only; its notices appear with the result.',
      ),
    };
  }
  return {
    for (final l in r.lines) ...l.assumptions,
    // Les équivalences chiffrées ne sont pas des hypothèses.
    for (final w in r.warnings)
      if (!w.fr.startsWith('Équivalent')) w,
  };
}
