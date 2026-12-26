---
name: furniture-and-decoration
description: Modéliser, choisir ou placer mobilier et décoration aux dimensions réelles, sièges, tables, luminaires, rideaux, tapis, plantes, livres, objets. À utiliser pour créer un objet, importer un modèle ou corriger un meuble qui ressemble à un assemblage de blocs.
license: MIT
---

# Mobilier et décoration

## Quand l'utiliser
Nouvel objet, import d'un modèle, meuble « en blocs », pièce sans vie.

## Règles
1. Dimensions réelles, notées dans le code ou la fiche de l'objet.
2. Aucune arête parfaitement vive : 1 à 3 mm d'arrondi pour le bois, 3 à 6 cm pour un meuble rembourré.
3. Le tissu se bombe, se pince aux coutures et s'affaisse. Une boîte arrondie n'est pas un coussin.
4. Les objets répétés varient : hauteur, épaisseur, angle, couleur. Graine fixe pour refaire la même scène.
5. Poser sur le support réel : tapis de 13 mm, dessus de table, tablette. Vérifier les pieds.
6. Un modèle importé : licence, échelle, nombre de triangles et matières contrôlés avant usage (`docs/ASSET-PIPELINE.md`).
7. Trois objets bien choisis valent mieux que douze.

## Documentation : dimensions d'usage (m)
| Objet | Dimensions |
|---|---|
| Canapé trois places | 2,00 à 2,30 × 0,85 à 1,00 × 0,75 à 0,90; assise à 0,42 ou 0,45 |
| Table basse | 1,00 à 1,30 × 0,55 à 0,70 × 0,35 à 0,45 |
| Table d'appoint | diamètre 0,40 à 0,50 × 0,50 à 0,60 |
| Lampadaire | 1,45 à 1,70 |
| Lampe de table | 0,45 à 0,65 |
| Bibliothèque | profondeur 0,28 à 0,35 |
| Livre | 0,19 à 0,29 de haut, 0,014 à 0,036 d'épaisseur |
| Coussin décoratif | 0,40 à 0,50 |

Usages courants du commerce, pas des normes. La fiche du fabricant prime.

## Exemples
Dans `tool/studio/salon.py` : `cushion` (dôme, plis, pincement, passepoil), `curtains` (plis irréguliers, anneaux), `plant` et `leaf` (nervures, repli, évitement des murs), `shelf` (livres variés), `lathe` (vases et pieds tournés). Dans l'application : `packages/allure_engine/lib/src/items.dart` et `items_more.dart`.

## Validation
- [ ] Silhouette reconnaissable en ombre chinoise.
- [ ] Hauteur d'assise et de plateau mesurées dans la scène.
- [ ] Gros plan : arrondis, coutures, contact au sol.
- [ ] Aucune feuille ni aucun rideau à travers un mur.
- [ ] Deux objets voisins ne sont jamais des copies exactes.
