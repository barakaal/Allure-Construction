# Architecture 3D

Décision : **l'application reste en Flutter**. Blender produit des images de référence, des cuissons de lumière et des objets hors ligne. Three.js sert à la démonstration web. Aucun des deux n'entre dans l'application.

| Couche | Application (Flutter) | Studio (hors application) |
|---|---|---|
| Logique métier, quantités, prix | `packages/allure_engine/lib/src/` : `takeoff.dart`, `structure_takeoff.dart`, `prices.dart` | aucune |
| Scène et géométrie | `real_scene.dart`, `shell.dart`, `carpentry.dart`, `roof.dart` | `tool/studio/salon.py` |
| Catalogue de matières | `catalog.dart`, `materials.dart` | `tool/studio/textures.py`, `web/catalog.js` |
| Objets | `items.dart`, `items_more.dart`, `furnish.dart` | méthodes de `salon.py` |
| Calcul de la lumière | `tracer.dart`, `real_mesh.dart`, `lib/application/real_bake.dart` | `bake.py`, `denoise.py` (Cycles) |
| Affichage | `lib/presentation/real_gpu.dart`, `shaders/` (flutter_gpu, Impeller) | `web/scene.js` (WebGL 2) |
| Interface | `lib/presentation/` | `web/index.html`, `web/main.js` |

Une couche n'appelle que celles du dessus. Le moteur métier ne dépend d'aucun affichage.

## Pourquoi ce choix
| Solution pour Flutter | Constat | Décision |
|---|---|---|
| `flutter_gpu` et lumière cuite sur l'appareil (en place) | net, tactile, hors ligne; interface encore expérimentale | **gardée** |
| WebView et Three.js | second moteur, plan à transmettre par messages, mémoire en double | démonstration web seulement |
| Filament (`thermion` et semblables) | bon rendu PBR, dépendance native lourde, lumière à recuire de toute façon | à réévaluer si `flutter_gpu` disparaît |
| Unity ou Unreal intégrés | taille, licence, deux applications en une | écartée |

Ce tableau est une analyse : aucune de ces solutions de rechange n'a été installée ni mesurée ici.

## Même principe des deux côtés
La lumière est calculée une fois, lentement, puis relue à chaque image. Tourner, zoomer ou changer une couleur ne recalcule rien.

- Application : lumière par cellules de surface, calculée sur le téléphone pour **le plan de l'utilisateur**.
- Studio : deux cartes de lumière (jour, lampes) cuites par Cycles pour **une scène fixe**.

## Repères
- Unités : mètres. Blender : Z vers le haut. glTF et Three.js : Y vers le haut, soit (x, y, z) → (x, z, −y).
- `allure_engine` garde ses fractions SI exactes; la conversion en décimal se fait à l'entrée du rendu.
- Jeu de coordonnées 0 : matière, en mètres divisés par la taille de la texture. Jeu 1 : lumière, de 0 à 1.
