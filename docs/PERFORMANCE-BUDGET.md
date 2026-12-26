# Budget de performance

Les limites sont des objectifs du projet, pas des mesures. Les mesures sont dans la dernière colonne.

## Visionneuse web (une pièce)
| Sujet | Limite | Mesuré |
|---|---|---|
| Triangles | 200 000 | 104 036 à 115 396 dessinés selon la vue |
| Appels de dessin | 60 | 26 |
| Téléchargement | 10 Mo | environ 7,2 Mo avec la lumière finale de 2048 px, plus 0,7 Mo de code |
| Images par seconde en mouvement | 60, jamais sous 30 | **Non testé sur une vraie puce.** Bouton « Afficher les mesures » dans l'onglet Lumière |
| Images dessinées au repos | 0 | conforme (essai automatique) |

## Mode réel de l'application (Z Fold)
| Sujet | Limite | Mesuré le 2026-12-26 |
|---|---|---|
| Images par seconde, visite à hauteur d'yeux, rotation au doigt simulé 5 s | 60, jamais sous 30 | 48,3 en moyenne |
| Images par seconde, pièce vue d'en haut, même geste | 60, jamais sous 30 | 45,0 en moyenne |
| Images perdues | moins de 1 % | 0 sur 225 et 0 sur 218 |
| Mémoire graphique | 512 Mo | **625 Mo, au-dessus de l'objectif** (467 Mo avant les objets sculptés, écran différent) |
| Température de surface | sous 40 °C | 37,9 °C, avant les objets sculptés; à refaire |

Mesures prises sur le téléphone du propriétaire, projet d'une pièce meublée, avec `dumpsys SurfaceFlinger --timestats`. La cible de 60 n'est pas atteinte; le minimum instantané n'est pas mesuré, seule la moyenne l'est.
