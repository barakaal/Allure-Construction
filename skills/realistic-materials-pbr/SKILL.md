---
name: realistic-materials-pbr
description: Créer ou corriger des matières physiquement plausibles, bois, tissu, céramique, plâtre, métal, verre, feuillage. Couleur de base, normale, rugosité, métal, relief, transmission, vernis. À utiliser pour toute nouvelle matière, une texture étirée ou répétée, ou une surface trop brillante.
license: MIT
---

# Matières PBR réalistes

## Quand l'utiliser
Nouvelle matière, texture étirée ou visiblement répétée, surface « plastique ». Pour une peinture murale : `paint-and-color-simulation`.

## Règles
1. **Coordonnées de texture en mètres.** Chaque texture déclare la taille réelle qu'elle couvre.
2. Couleur de base sans ombre ni lumière peinte. Éviter le noir et le blanc purs : rester environ entre 30 et 240 en sRGB.
3. Métal : 0 ou 1. Le laiton est un métal; la peinture dorée n'en est pas un.
4. La rugosité varie d'un endroit à l'autre; c'est elle qui fait vrai.
5. Le fil du bois suit la longueur de la pièce. Les lames d'un plancher viennent d'arbres différents.
6. Relief en mètres réels avant d'en tirer la normale : un joint de carrelage fait 1 à 2 mm, pas « force 0,8 ».
7. Couleur en sRGB; normale, rugosité et métal en données brutes. Normale en convention +Y (OpenGL).
8. Toute texture externe passe par la vérification de licence de `docs/ASSET-PIPELINE.md`.

## Documentation : points de départ
| Matière | Rugosité | Métal | Remarque |
|---|---|---|---|
| Plancher verni satiné | 0,35 à 0,50 | 0 | joints plus rugueux |
| Noyer de meuble huilé | 0,40 à 0,50 | 0 | pores creux de 0,04 mm |
| Lin, coton | 0,85 à 0,95 | 0 | léger velouté (sheen) |
| Bouclette, tapis | 0,94 à 0,96 | 0 | le relief porte le réalisme |
| Grès cérame mat | 0,30 à 0,45 | 0 | joint à 0,85 |
| Plâtre peint | selon le fini | 0 | grain de rouleau de 0,02 mm |
| Laiton brossé | 0,25 à 0,35 | 1 | |
| Métal noir | 0,40 | 1 | couleur jamais à 0 |
| Verre de fenêtre | 0 | 0 | mince : transparent et reflet de Fresnel |
| Feuille | 0,35 à 0,45 | 0 | translucide à 25 ou 30 % |
| Abat-jour, rideau | 0,90 | 0 | translucide à 45 ou 60 % |

Ce sont des points de départ à juger à l'œil, pas des mesures de laboratoire.

## Exemples
`tool/studio/textures.py` génère couleur, normale et rugosité raccordables : `planks` (lames décalées, trois arbres), `weave` (toile fil à fil), `tile` (grès et joint). `tool/studio/salon.py`, méthode `mat`, les branche.

## Validation
- [ ] Planche de 2 × 2 tuiles : ni couture ni motif qui saute aux yeux.
- [ ] Une dimension connue mesurée dans l'image (lame de 15 cm, carreau de 60 cm).
- [ ] Vue rasante : relief crédible, sans vagues.
- [ ] Vue sous lumière du jour et sous lampe.
- [ ] Après export glTF, les trois cartes sont présentes et la teinte est conservée.
