# Chaîne des ressources

## Provenance et licence, avant tout téléchargement
| Source | Licence habituelle | Usage commercial | Attribution | À vérifier |
|---|---|---|---|---|
| Poly Haven | CC0 | oui | non exigée | rien de particulier |
| ambientCG | CC0 | oui | non exigée | rien de particulier |
| BlenderKit | Royalty Free ou CC0, selon la ressource | selon la fiche | selon la fiche | la redistribution du fichier source est restreinte en Royalty Free |
| Sketchfab | propre à chaque modèle | non si « NC » | oui en CC BY | refuser NC, ND et « Editorial » |
| Poly Pizza | CC0 ou CC BY 3.0 | oui | oui en CC BY | auteur à citer |

Rappel général : **la page de la ressource fait foi, à lire le jour du téléchargement.** Ces sites n'étaient pas accessibles pendant la rédaction; leurs conditions actuelles n'ont donc pas été relues.

Le dépôt est public : n'y déposer un fichier source que si sa licence permet la redistribution. Toute ressource externe reçoit une ligne ici :

| Ressource | Source et lien | Auteur | Licence | Date de lecture | Fichiers |
|---|---|---|---|---|---|
| *(aucune à ce jour)* | | | | | |

## Limites de téléchargement
Textures en 2K, 1K pour un petit objet. Jamais de 8K ni d'EXR 16K. Modèle de plus de 100 000 triangles : le simplifier avant de l'ajouter.

## Du studio au web
1. `textures.py` : couleur, normale, rugosité.
2. `bake.py --part piece` : scène, dépliage de la lumière, cuisson, débruitage, `brut_salon.glb`.
3. `bake.py --part panoramas` : reflets et paysage. Peut tourner en même temps.
4. `web/pack.mjs` : doublons fusionnés, WebP, meshopt.
5. `npm run build`, puis `check.mjs` sur le résultat.

```bash
.venv/bin/python tool/studio/bake.py /tmp/tex /tmp/cuisson --part piece --size 2048 --samples 128
.venv/bin/python tool/studio/bake.py /tmp/tex /tmp/cuisson --part panoramas --samples 48
cd tool/studio/web && npm ci && node pack.mjs /tmp/cuisson /tmp/tex dist && npm run build && node check.mjs dist /tmp/captures
```
`dist/` n'est pas versionné : il se refait. Pour l'ouvrir : `npx serve dist` ou tout serveur local.

## Pièges déjà rencontrés
- `dedup` fusionne des matières identiques et perd leur nom : garder `keepUniqueNames`.
- glTF n'exporte que Principled : relier la sortie avant l'export (rideaux, feuilles, abat-jour).
- Le module `bpy` de PyPI n'a ni Draco ni meshopt : compresser avec gltf-transform.
- `import bmesh` doit suivre `import bpy`.
- Le compositeur demande EGL : `denoise.py` s'en passe.
