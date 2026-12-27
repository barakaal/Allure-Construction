# Audit des règles

Fichier produit par `dart run tool/rules_audit.dart` dans `packages/allure_engine`; ne pas le modifier à la main. Un essai échoue s'il ne correspond plus au code.

Audit interne du code : il montre ce que l'application affirme et ce qu'elle bloque. **Ce n'est pas un avis de conformité.** Aucun professionnel n'a encore validé ces règles.

## Résultat
- Règles inscrites : 7. Vérifiées : 0.
- Calculs du moteur qui dépendent d'une règle : aucun.
- Une règle non vérifiée, incomplète ou hors de ses dates bloque le calcul qui la demanderait (`RuleBook.require`, essais dans `budget_test.dart`).
- Une vérification se consigne dans les réglages; elle exige une personne, une date, une édition, une référence et une date d'effet.

## Règles
| Règle | Territoire | Nature | Édition | Date d’effet | Référence | Statut | Manque |
|---|---|---|---|---|---|---|---|
| Code de construction du Québec, chapitre I – Bâtiment | Québec | Obligation | CNB 2020 (mod. Québec) | 2025-04-17 | B-1.1, r. 2 | Non vérifiée | personne, date de vérification |
| Code national du bâtiment (CNRC) | Canada (modèle) | Obligation | 2020 | — | — | Non vérifiée | date d’effet, référence, personne, date de vérification |
| Efficacité énergétique des petits bâtiments d’habitation, partie 11 | Québec | Obligation | — | 2012-08-30 | B-1.1, r. 2, partie 11 | Non vérifiée | édition, personne, date de vérification |
| Protection des débords de toit contre la glace | Québec | Obligation | — | — | B-1.1, r. 2, CNB 9.26.5.1 | Non vérifiée | édition, date d’effet, personne, date de vérification |
| Règlements et permis municipaux | Municipalité du chantier | Obligation | — | — | — | Non vérifiée | édition, date d’effet, référence, personne, date de vérification |
| Guides d’installation des fabricants | Selon le produit | Fabricant | — | — | — | Non vérifiée | édition, date d’effet, référence, personne, date de vérification |
| Code du bâtiment de la Colombie-Britannique | Colombie-Britannique | Référence | 2012 | 2012-12-20 | div. B, 9.23 | Non vérifiée | personne, date de vérification |

Pages officielles lues par extraits le 2026-12-27.

## Articles cités dans la vue Structure
9.23.10.6, 9.23.11.4, 9.23.3.4, 9.23.6.1, 9.23.9.4, 9.23.9.7 (Colombie-Britannique, code 2012).

Ils servent de repères affichés avec leur source et la mention « non validé ». Le nombre et la longueur des clous de la liste de matériaux partent de ces repères; ce sont des hypothèses modifiables, et non une exigence du Québec.

## À faire par une personne compétente
1. Confirmer pour chaque projet l'édition applicable et la période de transition.
2. Relire les articles cités dans l'édition en vigueur au lieu du chantier.
3. Relire `HYPOTHESES.md`, surtout les calculs marqués « Non certifié ».
