---
name: architectural-lighting
description: Éclairer un intérieur ou un extérieur de façon plausible, soleil et ciel, orientation, lumière indirecte, luminaires, température de couleur, jour, fin du jour et nuit, gradation. À utiliser pour toute mise en lumière ou une scène trop sombre, plate, orange ou surexposée.
license: MIT
---

# Éclairage architectural

## Quand l'utiliser
Mise en lumière jour ou nuit, choix de luminaires, gradation. Détails de production : `docs/LIGHTING-GUIDELINES.md`.

## Règles
1. Chaque lumière a une source visible ou explicable : fenêtre, soleil, ampoule. Aucune lampe invisible pour « aider ».
2. Le soleil vient d'une direction compatible avec l'orientation du plan. Sans orientation connue, le dire et choisir.
3. Le soleil a une taille (0,5 à 1°) : ombre nette au contact, douce au loin.
4. Une ampoule est petite (rayon d'environ 3 cm), placée dans son abat-jour, à une température réelle : 2700 K pour l'ambiance, 3000 à 4000 K pour le travail.
5. On règle l'exposition et la balance des blancs comme un photographe. On ne change pas la couleur des ampoules pour corriger l'image.
6. La lumière s'additionne. Cuire jour et lampes séparément permet de tout grader ensuite.
7. La nuit, les fenêtres sont sombres et reflètent la pièce.

## Documentation
| Ambiance | Soleil et ciel | Lampes | Exposition | Blancs |
|---|---|---|---|---|
| Jour | ciel physique, soleil à 38° | éteintes | +2,25 | 6100 K |
| Fin du jour | 35 % | 80 % | adaptée | intermédiaire |
| Nuit | clair de lune faible, bleuté | 34 W, 20 W et globe | +1,15 | 3300 K, teinte −20 |

Ces watts sont des **puissances radiantes Blender**, pas la consommation d'une ampoule. Pour des lux ou un calcul d'éclairement, il faut un fichier photométrique IES du fabricant; sans lui, ne jamais annoncer un niveau d'éclairement.

Trois niveaux dans une pièce de vie : ambiance (suspension), appoint (lampes), accent (tableau, étagère).

## Exemples
- `tool/studio/salon.py`, méthodes `light` et `lamps`.
- `tool/studio/bake.py` : cartes « jour » et « lampe » séparées; `web/scene.js`, méthode `light`, les additionne et adapte l'œil.

## Validation
- [ ] Les ombres pointent toutes à l'opposé de leur source.
- [ ] Mur blanc mesuré près d'une lampe : rouge ≥ vert ≥ bleu, sans dominante rose ni verte.
- [ ] Halo crédible au-dessus et au-dessous de chaque abat-jour.
- [ ] Jour, fin du jour et nuit lisibles sans toucher aux matières.
- [ ] Aucune fuite de lumière aux coins, plinthes et portes.
