---
name: architectural-interior-design
description: Aménager une pièce résidentielle crédible en 3D, proportions, circulation, implantation des meubles, styles et harmonie des couleurs. À utiliser avant de placer un objet, de composer une vue ou de juger qu'une pièce « sonne faux ».
license: MIT
---

# Aménagement intérieur résidentiel

## Quand l'utiliser
Nouvelle pièce, nouveau style, ou pièce existante qui paraît vide, encombrée ou hors d'échelle. Pour les objets eux-mêmes : `furniture-and-decoration`. Pour la peinture : `paint-and-color-simulation`.

## Règles
1. Travailler en mètres réels. Jamais d'échelle « à l'œil ».
2. Partir du plan de l'utilisateur. Ne jamais déplacer un mur, une porte ou une fenêtre pour embellir une image.
3. Ordre : ouvertures et circulation, meuble principal, tapis, meubles secondaires, luminaires, rideaux, objets.
4. Un point focal par pièce (fenêtre, foyer, œuvre, bibliothèque). Le meuble principal lui répond.
5. Rien ne flotte, rien ne se croise : un objet touche son support à moins de 1 mm près.
6. Les valeurs ci-dessous sont des **usages de design, pas des normes**. Une exigence de code du bâtiment demande juridiction, édition, date, référence et statut de validation (voir `CLAUDE.md`).

## Documentation : repères d'usage
| Élément | Repère |
|---|---|
| Passage principal | 0,90 m; secondaire 0,60 m |
| Canapé à table basse | 0,40 à 0,45 m |
| Table basse | hauteur de l'assise ou 5 cm plus bas; environ la moitié à 2/3 de la longueur du canapé |
| Tapis de salon | au moins les pieds avant des sièges dessus |
| Tringle | 10 à 20 cm au-dessus de la fenêtre, dépasse de 20 à 35 cm de chaque côté |
| Rideau | s'arrête à 1 ou 2 cm du sol |
| Œuvre | centre à environ 1,50 m du sol; 15 à 25 cm au-dessus d'un dossier |
| Suspension au-dessus d'une table basse | dessous à 1,70 m ou plus si l'on passe dessous |
| Répartition des couleurs | environ 60 % dominante, 30 % secondaire, 10 % accent |

Styles : choisir **une** famille et s'y tenir (contemporain chaleureux, scandinave, classique, industriel, champêtre). Deux essences de bois au plus, une seule finition de métal dominante.

## Exemples
- `tool/studio/salon.py`, fonction `build` : pièce de 5,2 × 4,4 × 2,5 m, canapé de 2,16 m dos au mur est, tapis de 1,75 × 2,55 m, œuvre centrée sur le canapé.
- Dans l'application : `packages/allure_engine/lib/src/furnish.dart` pour les ensembles de pièces.

## Validation
- [ ] Vue de dessus : passage principal libre, porte ouvrable.
- [ ] Vue à hauteur d'œil (1,30 à 1,60 m) : verticales droites, sol visible, point focal lisible.
- [ ] Chaque meuble comparé à une dimension connue (porte de 2,03 m, assise de 0,43 m).
- [ ] Aucun objet flottant ni croisé, vérifié de près sous deux angles.
- [ ] Le plan de l'utilisateur est inchangé.
