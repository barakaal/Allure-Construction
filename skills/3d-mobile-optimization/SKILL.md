---
name: 3d-mobile-optimization
description: Rendre une scène 3D fluide et légère sur téléphone et navigateur, maillages, niveaux de détail, compression glTF, textures, mémoire graphique, qualité adaptative, essais Android, iOS et web. À utiliser quand ça saccade, chauffe, pixelise, ou avant toute livraison interactive.
license: MIT
---

# Optimisation 3D mobile

## Quand l'utiliser
Livraison interactive, saccades, chauffe, image pixelisée en mouvement. Limites chiffrées : `docs/PERFORMANCE-BUDGET.md`.

## Règles
1. **Mesurer d'abord**, sur l'appareil réel. Un émulateur ou SwiftShader ne dit rien de la fluidité.
2. La lumière coûteuse est calculée une fois (cuite), puis relue. Aucune ombre dynamique pour un décor fixe.
3. Regrouper par matière : le nombre d'appels de dessin suit le nombre de matières, pas d'objets.
4. Dessiner seulement quand quelque chose change. Au repos, zéro image.
5. Pendant le geste, baisser la finesse; à l'arrêt, une image nette. Ne jamais revenir à un autre style de rendu.
6. La 3D suit le doigt, toujours.
7. Tester la perte du contexte graphique et l'absence de puce compatible : message clair ou repli, jamais d'écran noir.

## Documentation
| Levier | Usage |
|---|---|
| meshopt | choix par défaut du web : décodeur léger, intégré |
| Draco | fichier un peu plus petit, décodeur plus lourd; pas dans l'application Flutter |
| WebP | téléchargement léger, **aucun gain de mémoire graphique** |
| KTX2 | gain de mémoire graphique de 4 à 8 fois; demande l'outil `ktx`, absent ici |
| 16 bits pour les coordonnées de lumière | obligatoire dès une carte de 1024 px |
| LOD | utile au-delà d'une pièce; objets lointains sous 1 % de l'écran |

Mémoire d'une texture non compressée : largeur × hauteur × 4 octets × 1,33 avec mipmaps. Une 2048² pèse 22 Mo sur la puce, quel que soit le poids du fichier.

## Exemples
```bash
cd tool/studio/web && npm ci
node pack.mjs <cuisson> <textures> dist && npm run build && node check.mjs dist /tmp/captures
flutter test --enable-impeller --enable-flutter-gpu test/app/gpu_test.dart
adb -s <appareil> shell dumpsys SurfaceFlinger --timestats -clear -enable   # puis -dump
```
Dans l'application : `lib/presentation/real_gpu.dart`, `packages/allure_engine/lib/src/real_mesh.dart`.

## Validation
- [ ] Images par seconde, images perdues, mémoire et température relevées sur un vrai téléphone, geste en cours.
- [ ] Triangles, appels et textures sous le budget.
- [ ] Geste continu de 30 s sans retour au mode croquis.
- [ ] Image nette moins de 300 ms après l'arrêt.
- [ ] Ce qui n'a pas été essayé (iOS, autre puce) est écrit « Non testé ».
