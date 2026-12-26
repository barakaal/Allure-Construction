# Marche à suivre 3D

| # | Étape | Fait quand |
|---|---|---|
| 1 | Besoins | usage, vue, appareil cible et variantes écrits |
| 2 | Skills | `SKILLS.md` lu, les deux ou trois utiles ouverts |
| 3 | Dépendances | versions vérifiées; rien d'installé en double |
| 4 | Dimensions et unités | mètres; dimensions réelles notées |
| 5 | Scène | coque fermée, ouvertures, caméra |
| 6 | Objets | créés, ou importés avec licence inscrite |
| 7 | Matières | taille réelle déclarée, planche regardée |
| 8 | Éclairage | jour et nuit, sources explicables |
| 9 | Caméras | hauteur d'œil, verticales droites |
| 10 | Aperçu | 640 × 400, moins d'une minute |
| 11 | Inspection visuelle | image ouverte, défauts écrits |
| 12 | Corrections | chaque défaut corrigé dans la scène, pas dans l'image |
| 13 | Performance | mesurée contre `PERFORMANCE-BUDGET.md` |
| 14 | Rendu final | temps et appareil notés |
| 15 | Interactions | `check.mjs`, essais Flutter, puis vrai téléphone |
| 16 | Documentation | `TEST-REPORT.md` et `STATUS.md` à jour |

Revenir à l'étape 10 après chaque correction. **Un rendu n'est jamais terminé sans inspection visuelle.**

## Avec Blender ouvert (MCP)
1. Ouvrir Blender, onglet « MCP for Blender », démarrer le serveur. Il n'écoute que `localhost`.
2. Garder `BLENDER_MCP_SAFE_MODE=1` et `DISABLE_TELEMETRY=true`.
3. Ne jamais cocher « Allow Remote Connections », ni ouvrir le port 9876 sur le routeur ou un tunnel public.
4. Enregistrer une copie du fichier avant de laisser un agent le modifier.

## Machines
Vérifier la configuration réelle avant tout calcul lourd : processeur, carte, mémoire, disque libre. Un partage réseau sert au stockage et aux sauvegardes, pas au calcul. Demander avant toute modification du réseau, toute dépense et toute opération destructive.
