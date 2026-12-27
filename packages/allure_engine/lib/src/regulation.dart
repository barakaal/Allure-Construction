import 'package:meta/meta.dart';

import 'text.dart';

enum RuleNature { obligation, recommendation, hypothesis, manufacturer }

enum RuleValidation { unverified, verified, superseded }

/// Jour où les pages liées ont été cherchées et lues par extraits.
const rulesRead = '2026-12-27';

/// Page officielle d'une référence, dans chaque langue quand elle existe.
@immutable
class RuleLink {
  const RuleLink(this.label, this.url);
  final Bi label, url;
}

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
    this.links = const [],
    this.validation = RuleValidation.unverified,
    this.validatedBy,
    this.validatedOn,
  });

  final String id;
  final Bi title, jurisdiction, scope;
  final RuleNature nature;
  final String? edition, reference, validatedBy;

  /// Pages officielles où lire ou chercher le texte.
  final List<RuleLink> links;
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

  /// La même règle, vérifiée selon ce que consigne [r]. Rien n'est complété à
  /// sa place : une vérification sans auteur ou sans édition est refusée.
  RegulatoryRule reviewed(RuleReview r) => RegulatoryRule(
    id: id,
    title: title,
    jurisdiction: jurisdiction,
    nature: nature,
    scope: scope,
    links: links,
    edition: r.edition,
    reference: r.reference,
    effectiveFrom: r.effectiveFrom,
    effectiveTo: r.effectiveTo,
    validatedBy: r.by,
    validatedOn: r.on,
    validation: RuleValidation.verified,
  );

  bool isActiveOn(DateTime date) =>
      validation == RuleValidation.verified &&
      missing.isEmpty &&
      !date.isBefore(effectiveFrom!) &&
      (effectiveTo == null || date.isBefore(effectiveTo!));
}

/// Vérification d'une règle par une personne nommée. L'application consigne ce
/// qu'on lui déclare; elle ne vérifie rien elle-même.
@immutable
class RuleReview {
  RuleReview({
    required this.ruleId,
    required String by,
    required this.on,
    required String edition,
    required String reference,
    required this.effectiveFrom,
    this.effectiveTo,
    this.note = '',
  }) : by = _filled(by, 'by', 'Vérifié par', 'Verified by'),
       edition = _filled(edition, 'edition', 'Édition', 'Edition'),
       reference = _filled(reference, 'reference', 'Référence', 'Reference') {
    if (effectiveTo != null && !effectiveTo!.isAfter(effectiveFrom)) {
      throw const EngineException(
        'out_of_range',
        Bi(
          'La fin d’effet doit suivre la date d’effet.',
          'The end date must follow the effective date.',
        ),
        field: 'effectiveTo',
      );
    }
  }

  factory RuleReview.fromJson(Map<String, Object?> j) => RuleReview(
    ruleId: j['rule']! as String,
    by: j['by']! as String,
    on: DateTime.parse(j['on']! as String),
    edition: j['edition']! as String,
    reference: j['reference']! as String,
    effectiveFrom: DateTime.parse(j['from']! as String),
    effectiveTo: j['to'] == null ? null : DateTime.parse(j['to']! as String),
    note: j['note'] as String? ?? '',
  );

  static String _filled(String v, String field, String fr, String en) {
    final t = v.trim();
    if (t.isNotEmpty) return t;
    throw EngineException(
      'missing_param',
      Bi('« $fr » est requis.', '“$en” is required.'),
      field: field,
    );
  }

  final String ruleId, by, edition, reference, note;
  final DateTime on, effectiveFrom;
  final DateTime? effectiveTo;

  Map<String, Object?> toJson() => {
    'rule': ruleId,
    'by': by,
    'on': on.toIso8601String(),
    'edition': edition,
    'reference': reference,
    'from': effectiveFrom.toIso8601String(),
    if (effectiveTo != null) 'to': effectiveTo!.toIso8601String(),
    if (note.isNotEmpty) 'note': note,
  };
}

/// Accès unique aux règles : refuse toute règle inactive.
class RuleBook {
  const RuleBook(this.rules);
  final List<RegulatoryRule> rules;

  RuleBook withReviews(Map<String, RuleReview> reviews) => RuleBook([
    for (final r in rules)
      if (reviews[r.id] case final x?) r.reviewed(x) else r,
  ]);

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
const _quebecCode = RuleLink(
  Bi('Texte du règlement, par article', 'Regulation text, by section'),
  Bi(
    'https://www.legisquebec.gouv.qc.ca/fr/document/rc/B-1.1,%20r.%202',
    'https://www.legisquebec.gouv.qc.ca/en/document/cr/B-1.1,%20r.%202',
  ),
);

/// Référentiels de SPEC.md et sources citées par l'application, avec leurs
/// pages officielles. Aucune exigence technique n'est encodée : aucun calcul
/// ne dépend d'une règle réglementaire. Éditions et dates viennent des pages
/// liées, lues le [rulesRead] par extraits; aucune n'est validée.
final ruleBook = RuleBook([
  RegulatoryRule(
    id: 'qc.rbq.construction.ch1',
    title: const Bi(
      'Code de construction du Québec, chapitre I – Bâtiment',
      'Quebec Construction Code, Chapter I – Building',
    ),
    jurisdiction: _quebec,
    nature: RuleNature.obligation,
    edition: 'CNB 2020 (mod. Québec)',
    effectiveFrom: DateTime.utc(2025, 4, 17),
    reference: 'B-1.1, r. 2',
    scope: const Bi(
      'La Régie du bâtiment annonce une période transitoire avec l’édition précédente : faites confirmer celle de votre projet.',
      'The Régie du bâtiment announces a transition period with the previous edition: have the one for your project confirmed.',
    ),
    links: const [
      _quebecCode,
      RuleLink(
        Bi('Code complet, gratuit (CNRC)', 'Full code, free (NRC)'),
        Bi(
          'https://publications-cnrc.canada.ca/fra/voir/objet/?id=3f0b1427-3adc-452d-a3d5-067e1db52750',
          'https://nrc-publications.canada.ca/eng/view/object/?id=fbb47c66-fcda-4d5b-a045-882dfa80ab0e',
        ),
      ),
      RuleLink(
        Bi('Explications de la RBQ', 'RBQ explanations (French)'),
        Bi.same(
          'https://www.rbq.gouv.qc.ca/domaines-dintervention/batiment/la-reglementation/chapitre-batiment-du-code-de-construction/chapitre-batiment-du-code-de-construction-du-quebec-incluant-le-cnb-2020/',
        ),
      ),
    ],
  ),
  const RegulatoryRule(
    id: 'ca.cnrc.cnb',
    title: Bi(
      'Code national du bâtiment (CNRC)',
      'National Building Code (NRC)',
    ),
    jurisdiction: Bi('Canada (modèle)', 'Canada (model code)'),
    nature: RuleNature.obligation,
    edition: '2020',
    scope: Bi(
      'Modèle : il ne s’applique que tel qu’adopté par chaque province.',
      'Model code: it applies only as adopted by each province.',
    ),
    links: [
      RuleLink(
        Bi('Code complet, gratuit (CNRC)', 'Full code, free (NRC)'),
        Bi(
          'https://publications-cnrc.canada.ca/fra/voir/objet/?id=2dccbff0-9027-4f1d-9c8b-63d0f9713863',
          'https://nrc-publications.canada.ca/eng/view/object/?id=515340b5-f4e0-4798-be69-692e4ec423e8',
        ),
      ),
    ],
  ),
  RegulatoryRule(
    id: 'qc.energie',
    title: const Bi(
      'Efficacité énergétique des petits bâtiments d’habitation, partie 11',
      'Energy efficiency of small residential buildings, Part 11',
    ),
    jurisdiction: _quebec,
    nature: RuleNature.obligation,
    reference: 'B-1.1, r. 2, partie 11',
    effectiveFrom: DateTime.utc(2012, 8, 30),
    scope: const Bi(
      'Selon la RBQ : logements seulement, 3 étages et 600 m² au plus. Les autres bâtiments relèvent du chapitre I.1.',
      'According to the RBQ: dwellings only, at most 3 storeys and 600 m². Other buildings fall under Chapter I.1.',
    ),
    links: const [
      RuleLink(
        Bi('Explications de la RBQ', 'RBQ explanations (French)'),
        Bi.same(
          'https://www.rbq.gouv.qc.ca/domaines-dintervention/efficacite-energetique/la-reglementation/petits-batiments-dhabitation/',
        ),
      ),
      _quebecCode,
    ],
  ),
  const RegulatoryRule(
    id: 'qc.debords',
    title: Bi(
      'Protection des débords de toit contre la glace',
      'Eave protection against ice',
    ),
    jurisdiction: _quebec,
    nature: RuleNature.obligation,
    reference: 'B-1.1, r. 2, CNB 9.26.5.1',
    scope: Bi(
      'Lu par extrait d’un document de l’APCHQ : 900 mm le long de la pente et 300 mm passé la face intérieure du mur, avec des exceptions. Départs modifiables de la membrane de toit.',
      'Read from an excerpt of an APCHQ document: 900 mm up the slope and 300 mm past the inner wall face, with exceptions. Editable starting values for the roof membrane.',
    ),
    links: [_quebecCode],
  ),
  const RegulatoryRule(
    id: 'municipal',
    title: Bi(
      'Règlements et permis municipaux',
      'Municipal by-laws and permits',
    ),
    jurisdiction: Bi('Municipalité du chantier', 'Site municipality'),
    nature: RuleNature.obligation,
    scope: Bi(
      'Chaque municipalité a les siens : trouvez la vôtre, puis demandez ses règlements et sa profondeur de gel avant les travaux.',
      'Each municipality has its own: find yours, then ask for its by-laws and frost depth before work begins.',
    ),
    links: [
      RuleLink(
        Bi('Trouver ma municipalité', 'Find my municipality (French)'),
        Bi.same(
          'https://www.quebec.ca/gouvernement/portrait-quebec/repertoire-municipalites',
        ),
      ),
    ],
  ),
  const RegulatoryRule(
    id: 'fabricant',
    title: Bi(
      'Guides d’installation des fabricants',
      'Manufacturer installation guides',
    ),
    jurisdiction: Bi('Selon le produit', 'Per product'),
    nature: RuleNature.manufacturer,
    scope: Bi(
      'Aucun site ne les réunit tous. Le recueil du CNRC donne les produits évalués et leurs conditions de pose.',
      'No single site has them all. The NRC registry lists assessed products and their installation conditions.',
    ),
    links: [
      RuleLink(
        Bi('Chercher un produit évalué', 'Search assessed products'),
        Bi(
          'https://cnrc.canada.ca/fr/certifications-evaluations-normes/centre-canadien-materiaux-construction/publications-ccmc/recueil/extranet/liste.html',
          'https://nrc.canada.ca/en/certifications-evaluations-standards/canadian-construction-materials-centre/ccmc-publications/registry/extranet/list.html',
        ),
      ),
    ],
  ),
  RegulatoryRule(
    id: 'bc.code',
    title: const Bi(
      'Code du bâtiment de la Colombie-Britannique',
      'British Columbia Building Code',
    ),
    jurisdiction: const Bi('Colombie-Britannique', 'British Columbia'),
    nature: RuleNature.recommendation,
    edition: '2012',
    effectiveFrom: DateTime.utc(2012, 12, 20),
    reference: 'div. B, 9.23',
    scope: const Bi(
      'Édition citée par la vue Structure pour le clouage. Le lien mène à l’édition 2024 : les articles ont pu changer.',
      'Edition cited by the Structure view for nailing. The link leads to the 2024 edition: sections may have changed.',
    ),
    links: const [
      RuleLink(
        Bi('Édition 2024, gratuite (anglais)', '2024 edition, free'),
        Bi.same(
          'https://www2.gov.bc.ca/gov/content/industry/construction-industry/building-codes-standards/bc-codes/2024-bc-codes',
        ),
      ),
    ],
  ),
]);
