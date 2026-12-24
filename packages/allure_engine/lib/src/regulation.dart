import 'package:meta/meta.dart';

import 'text.dart';

enum RuleNature { obligation, recommendation, hypothesis, manufacturer }

enum RuleValidation { unverified, verified, superseded }

/// Règle ou référentiel réglementaire. Une règle non vérifiée peut être
/// affichée comme référence, jamais servir à un calcul.
@immutable
class RegulatoryRule {
  const RegulatoryRule({
    required this.id,
    required this.title,
    required this.jurisdiction,
    required this.nature,
    required this.scope,
    this.edition,
    this.effectiveFrom,
    this.effectiveTo,
    this.reference,
    this.url,
    this.validation = RuleValidation.unverified,
    this.validatedBy,
    this.validatedOn,
  });

  final String id;
  final Bi title, jurisdiction, scope;
  final RuleNature nature;
  final String? edition, reference, url, validatedBy;
  final DateTime? effectiveFrom, effectiveTo, validatedOn;
  final RuleValidation validation;

  /// Champs manquants empêchant l'activation.
  List<String> get missing => [
    if (edition == null) 'edition',
    if (effectiveFrom == null) 'effectiveFrom',
    if (reference == null) 'reference',
    if (validatedBy == null) 'validatedBy',
    if (validatedOn == null) 'validatedOn',
  ];

  bool isActiveOn(DateTime date) =>
      validation == RuleValidation.verified &&
      missing.isEmpty &&
      !date.isBefore(effectiveFrom!) &&
      (effectiveTo == null || date.isBefore(effectiveTo!));
}

/// Accès unique aux règles : refuse toute règle inactive.
class RuleBook {
  const RuleBook(this.rules);
  final List<RegulatoryRule> rules;

  RegulatoryRule require(String id, DateTime on) {
    final r = rules.where((r) => r.id == id && r.isActiveOn(on)).firstOrNull;
    if (r == null) {
      throw EngineException(
        'rule_not_active',
        Bi(
          'Règle « $id » non vérifiée ou non applicable : calcul bloqué.',
          'Rule “$id” is unverified or not applicable: calculation blocked.',
        ),
      );
    }
    return r;
  }
}

const _quebec = Bi('Québec', 'Quebec');
const _toVerify = Bi(
  'Édition, date d’effet et champ d’application à vérifier par un spécialiste.',
  'Edition, effective date and scope to be verified by a specialist.',
);

/// Référentiels à vérifier listés dans SPEC.md. Aucune exigence technique
/// n'est encodée : aucun calcul actuel ne dépend d'une règle réglementaire.
const ruleBook = RuleBook([
  RegulatoryRule(
    id: 'qc.rbq.construction.ch1',
    title: Bi(
      'Code de construction du Québec, chapitre I – Bâtiment',
      'Quebec Construction Code, Chapter I – Building',
    ),
    jurisdiction: _quebec,
    nature: RuleNature.obligation,
    scope: _toVerify,
  ),
  RegulatoryRule(
    id: 'ca.cnrc.cnb',
    title: Bi(
      'Code national du bâtiment (CNRC), édition applicable',
      'National Building Code (NRC), applicable edition',
    ),
    jurisdiction: Bi('Canada (modèle)', 'Canada (model code)'),
    nature: RuleNature.obligation,
    scope: _toVerify,
  ),
  RegulatoryRule(
    id: 'qc.energie',
    title: Bi(
      'Exigences d’efficacité énergétique applicables',
      'Applicable energy-efficiency requirements',
    ),
    jurisdiction: _quebec,
    nature: RuleNature.obligation,
    scope: _toVerify,
  ),
  RegulatoryRule(
    id: 'municipal',
    title: Bi(
      'Règlements et permis municipaux',
      'Municipal by-laws and permits',
    ),
    jurisdiction: Bi('Municipalité du chantier', 'Site municipality'),
    nature: RuleNature.obligation,
    scope: Bi(
      'À vérifier auprès de la municipalité avant les travaux.',
      'To be checked with the municipality before work begins.',
    ),
  ),
  RegulatoryRule(
    id: 'fabricant',
    title: Bi(
      'Guides d’installation des fabricants',
      'Manufacturer installation guides',
    ),
    jurisdiction: Bi('Selon le produit', 'Per product'),
    nature: RuleNature.manufacturer,
    scope: Bi(
      'Rendements, espacements et conditions propres à chaque produit.',
      'Coverage, spacing and conditions specific to each product.',
    ),
  ),
]);
