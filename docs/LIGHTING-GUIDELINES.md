# Lignes directrices d'éclairage

## Sources de la scène de validation
| Source | Type | Valeur |
|---|---|---|
| Ciel | modèle physique de Blender, sans disque | force 0,42; soleil à 38° |
| Soleil | directionnel, 0,9° | force 7,0; blanc chaud |
| Clair de lune | fond uniforme bleuté | force 0,55 |
| Lampadaire | point, rayon 2,8 cm | 34 W radiants, 2700 K |
| Lampe de table | point, rayon 2,8 cm | 20 W radiants, 2700 K |
| Suspension | globe opalin émissif | force 4,0, teinte de 2700 K |
| Fenêtres | portails | n'ajoutent pas de lumière, réduisent le bruit |

Watts radiants de Blender, pas consommation électrique. Aucun niveau en lux n'est annoncé : il faudrait les fichiers IES des luminaires.

## Jour, soir, nuit réglables
`bake.py` produit deux cartes de lumière **sans la couleur des surfaces** : jour et lampes. La visionneuse calcule :

`lumière = carte jour × gradateur² + carte lampes × gradateur²`

Le carré rend la course du gradateur régulière à l'œil. L'exposition et les blancs s'adaptent à la moyenne des deux panoramas de reflets, à 62 % pour la couleur : le soir reste chaud.

## Limites connues
- Le rebond est cuit avec des murs blancs et un sol de chêne. Changer de couleur ne change pas la lumière renvoyée. Les rendus Cycles, eux, sont exacts pour chaque variante.
- Les reflets viennent d'un seul point de la pièce, recalés sur ses murs. Un meuble ne se reflète pas à sa place exacte.
- Déplacer un meuble exige une nouvelle cuisson dans le studio. L'application, elle, recalcule sa lumière pour chaque plan.
