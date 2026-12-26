# Catalogue des matières

Toutes ces matières sont **générées par programme** (`tool/studio/textures.py`). Aucune image externe, donc aucune licence ni attribution à suivre.

| Matière | Clé | Taille réelle | Pixels | Rugosité | Usage |
|---|---|---|---|---|---|
| Chêne, lames de 15 cm | `oak` | 2,4 m | 2048 | carte, autour de 0,42 | sol |
| Noyer, lames de 15 cm | `walnut` | 2,4 m | 2048 | carte, autour de 0,42 | sol |
| Grès 60 × 60 cm, joint de 3 mm environ | `tile` | 2,4 m | 2048 | carte, 0,34 et joint 0,84 | sol |
| Noyer de meuble | `furniture` | 1,2 m | 1024 | carte, 0,40 à 0,48 | mobilier, cadre |
| Toile de lin | `linen` | 0,24 m | 1024 | 0,88 | canapé, rideaux, coussins, abat-jour |
| Bouclette | `boucle` | 0,30 m | 1024 | 0,94 | coussin, terreau |
| Velours côtelé | `rug` | 0,40 m | 1024 | 0,96 | tapis |
| Plâtre peint au rouleau | `plaster` | 1,2 m | 1024 | selon le fini | murs, plafond, terre cuite |
| Feuille nervurée | `leaf` | 1 feuille | 1024 | 0,36 à 0,42 | plantes |

Sans texture : laiton (`#B58F55`, métal, 0,28), métal noir (`#1B1A19`, métal, 0,42), céramique émaillée (`#D8D2C6`, 0,28), boiserie (`#F0EDE6`, 0,32), verre mince.

## Peintures
| Nom | sRGB | Fini de départ |
|---|---|---|
| Blanc lin | `#EDE8DF` | velours |
| Sauge | `#8E9C84` | velours |
| Bleu nuit | `#2F4256` | velours (Cycles : 0,45) |

Finis : mat 0,75; velours 0,55; satiné 0,38; semi-brillant 0,24; brillant 0,10. Ce ne sont pas des couleurs de fabricant.

## Ajouter une matière
1. Ajouter sa taille réelle dans `SIZES` et sa recette dans `make`.
2. Vérifier une planche de 2 × 2 tuiles.
3. La brancher par `Studio.mat`, puis l'inscrire ici.
4. Pour une texture externe : d'abord `ASSET-PIPELINE.md`.
