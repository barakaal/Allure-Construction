# Budget de performance

Les limites sont des objectifs du projet, pas des mesures. Les mesures sont dans la dernière colonne.

## Visionneuse web (une pièce)
| Sujet | Limite | Mesuré |
|---|---|---|
| Triangles | 200 000 | 115 396 dessinés |
| Appels de dessin | 60 | 26 |
| Téléchargement | 10 Mo | 7,18 Mo avec une lumière d'essai de 1024 px; à remesurer |
| Images par seconde en mouvement | 60, jamais sous 30 | **Non testé sur une vraie puce.** Bouton « Afficher les mesures » dans l'onglet Lumière |
| Images dessinées au repos | 0 | conforme (essai automatique) |

## Mode réel de l'application (Z Fold)
| Sujet | Limite | Mesuré le 2026-12-26 |
|---|---|---|
| Images par seconde | 60, jamais sous 30 | 35,3 en moyenne, usage libre observé 45 s; l'écran affiché n'est pas connu |
| Images perdues | moins de 1 % | 0 sur 1350 |
| Mémoire graphique | 512 Mo | 467 Mo |
| Température de surface | sous 40 °C | 37,9 °C |

La mesure du Z Fold est passive : elle ne prouve pas la fluidité du mode réel pendant une rotation. Un essai avec geste contrôlé reste à faire.
