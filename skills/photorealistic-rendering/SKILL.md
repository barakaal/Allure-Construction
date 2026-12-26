---
name: photorealistic-rendering
description: Produire et contrôler un rendu photoréaliste d'architecture avec Cycles, EEVEE, le mode réel de l'application ou Three.js. Tracé de chemins, illumination globale, bruit, gestion des couleurs, cadrage. À utiliser pour tout rendu final ou pour diagnostiquer une image qui fait « ordinateur ».
license: MIT
---

# Rendu photoréaliste

## Quand l'utiliser
Rendu final, réglage d'exposition, bruit, image plate ou artificielle. Les outils Blender détaillés sont dans `.agents/skills/blender-rendering`.

## Règles
1. La lumière d'abord, les matières ensuite, les effets en dernier. Pas de bloom, vignette, aberration ni netteté ajoutée pour cacher un défaut.
2. Illumination globale réelle : au moins 6 rebonds diffus en intérieur. Jamais de lumière ambiante uniforme pour « déboucher » les ombres.
3. L'occlusion ambiante vient du calcul de lumière. Ne pas la multiplier dans la couleur.
4. Rendu en linéaire, sortie AgX. Régler l'exposition, jamais la couleur des matières, pour éclaircir une image.
5. Aperçu à 1/4 des pixels avant tout rendu final.
6. **Un rendu n'est jamais terminé sans que l'image ait été ouverte et regardée**, en entier puis à 100 %.
7. Rendre compte du temps mesuré et de l'appareil utilisé. Ne jamais estimer une performance sans la mesurer.

## Documentation
| Réglage Cycles | Aperçu | Final |
|---|---|---|
| Échantillons | 20 à 32 | 96 à 256, adaptatif, seuil 0,015 |
| Débruitage | OpenImageDenoise, albédo et normale | idem |
| Rebonds | 12 au total, 8 diffus, 4 brillants | idem |
| Écrêtage indirect | 6 | 6 à 10 |
| Caustiques | non | non, vitres en verre mince |
| Vue | AgX, Base Contrast | idem |

Caméra : 1,30 à 1,60 m du sol, 21 à 35 mm, verticales droites par décalage d'objectif (`shift_y`), pas par inclinaison. Fenêtres : placer des portails, sinon le bruit double.

| Symptôme | Cause habituelle | Correction |
|---|---|---|
| Gris, sans contraste | exposition trop basse compensée ailleurs | exposition, puis soleil et ciel |
| Tout orange le soir | balance des blancs laissée au jour | 3000 à 3500 K, ampoules à 2700 K |
| Points brillants | caustiques, petite source | écrêtage indirect, verre mince |
| Trait de lumière près d'une porte | coque ouverte | fermer la coque, ne pas retoucher l'image |
| Plastique partout | rugosité uniforme | `realistic-materials-pbr` |

## Exemples
```bash
python tool/studio/textures.py /tmp/tex
python tool/studio/render.py /tmp/tex /tmp/vues --size 640x400 --samples 24     # aperçu
python tool/studio/render.py /tmp/tex /tmp/vues --size 1280x800 --samples 96 \
  --shots jour:blanc:chene:salon,nuit:blanc:chene:salon
```
Images de référence : `docs/renders/`.

## Validation
- [ ] Image ouverte en entier puis à 100 % sur trois zones : coin sombre, tissu, reflet.
- [ ] Pas de bruit, de tache de débruitage ni de fuite de lumière.
- [ ] Ombres de contact sous chaque pied de meuble.
- [ ] Blanc d'un mur ni bleu ni rose; hautes lumières non brûlées hors source.
- [ ] Temps, taille, échantillons et appareil notés dans `docs/TEST-REPORT.md`.
