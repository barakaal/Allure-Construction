---
name: paint-and-color-simulation
description: Simuler une peinture murale, choix de palette, finis mat à brillant, effet de l'éclairage sur la teinte, application mur par mur, comparaison avant et après. À utiliser pour tout configurateur de couleur ou quand une teinte rendue ne ressemble pas à l'échantillon.
license: MIT
---

# Simulation de peinture et de couleur

## Quand l'utiliser
Choix de couleur, fini, comparaison de variantes, ou écart entre échantillon et rendu.

## Règles
1. La couleur de base est celle de l'échantillon, convertie de sRGB à linéaire. On ne la retouche jamais pour compenser l'éclairage.
2. Le fini ne change que la rugosité du film, pas la teinte.
3. On peint des **surfaces nommées** (mur nord, mur est). Plinthes, plafond et moulures ne bougent pas.
4. Les variantes se comparent à caméra, lumière et exposition identiques.
5. Toujours annuler possible, et l'état de départ conservé pour l'avant/après.
6. Dire à l'utilisateur qu'un écran n'est pas un nuancier : essayer un échantillon réel avant d'acheter. Aucune promesse d'équivalence avec une marque sans donnée du fabricant.
7. Les quantités viennent du moteur déterministe (`allure_engine`), jamais de l'image.

## Documentation
| Fini | Rugosité | Usage courant |
|---|---|---|
| Mat | 0,75 | plafond, murs irréguliers |
| Velours | 0,55 | pièces de vie |
| Satiné | 0,38 | couloir, chambre d'enfant |
| Semi-brillant | 0,24 | cuisine, salle de bain, boiseries |
| Brillant | 0,10 | portes, accents; montre tous les défauts |

Correspondance de rendu choisie pour ce projet; les fabricants définissent leurs finis en unités de brillance, à demander si la précision compte.

Pièges : une couleur foncée assombrit toute la pièce (moins de rebond) et doit le faire; le plancher teinte le bas des murs; AgX désature les hautes lumières, donc un blanc cassé paraît plus neutre au soleil. Dans la visionneuse, le rebond est cuit avec des murs blancs : un mur foncé n'y assombrit pas le reste. Cycles fait foi.

## Exemples
- `tool/studio/web/catalog.js` : palettes et finis. `main.js` : toucher un mur, annuler, avant/après.
- `render.py --shots jour:blanc:chene:salon,jour:sauge:chene:salon,jour:nuit:chene:salon`.

## Validation
- [ ] Un seul mur change quand un seul mur est choisi (essai automatique dans `web/check.mjs`).
- [ ] Trois variantes côte à côte à exposition égale.
- [ ] Le reflet s'élargit de brillant à mat; la teinte à l'ombre ne change pas.
- [ ] Annuler rend exactement la couleur précédente.
