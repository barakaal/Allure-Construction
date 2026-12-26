# Normes de rendu

Ces règles valent pour le studio Blender, la visionneuse et le mode réel de l'application. Marche à suivre : `skills/photorealistic-rendering`.

| Sujet | Règle |
|---|---|
| Espace de calcul | linéaire; textures de couleur en sRGB |
| Sortie | AgX, contraste de base. La couleur d'une matière n'est jamais modifiée pour l'image |
| Exposition | jour +2,25; nuit +1,15 (valeurs de `salon.py`) |
| Blancs | jour 6100 K; nuit 3300 K, teinte −20 (mesurés sur le mur blanc) |
| Aperçu | 640 × 400, 24 échantillons |
| Final | 1280 × 800 au moins, 96 échantillons au moins, débruité |
| Caméra | 1,30 à 1,60 m, 21 à 35 mm, verticales droites |
| Variantes | même caméra, même lumière, même exposition |
| Hasard | graines fixes : la même commande refait la même scène |

## Interdits
Bloom, vignette ou aberration ajoutés; lumière ambiante uniforme; occlusion multipliée dans la couleur; objet flottant; meuble en boîtes; texture sans taille réelle; surface brillante sans raison; retouche d'image pour cacher un défaut de scène.

## Inspection obligatoire
Ouvrir chaque image. La regarder en entier, puis à 100 % dans un coin sombre, sur un tissu et sur un reflet. Consigner l'anomalie et sa correction dans `TEST-REPORT.md`. Une image non regardée n'est pas livrée.

## Refaire les images
```bash
python3 -m venv .venv && .venv/bin/pip install bpy==5.2.6 numpy pillow   # Linux x86-64, Python 3.13
.venv/bin/python tool/studio/textures.py /tmp/tex
.venv/bin/python tool/studio/render.py /tmp/tex /tmp/vues --size 1280x800 --samples 96 \
  --shots jour:blanc:chene:salon,nuit:blanc:chene:salon,jour:sauge:chene:salon,jour:nuit:chene:salon,jour:blanc:noyer:salon,jour:blanc:gres:salon
```
`render.py` choisit OptiX, CUDA, HIP ou Metal s'il trouve une carte compatible, sinon le processeur. La branche carte graphique est écrite mais **non testée** : aucune carte n'était accessible.
