# ADR 0001 — Architecture

Statut : accepté pour la V1. Contexte : SPEC.md, ROADMAP.md, ALLURE_SCAN.md.

## Décisions

1. **Moteur isolé.** `packages/allure_engine` est un paquet Dart pur, sans Flutter ni accès réseau, disque ou horloge. L'application en dépend, jamais l'inverse.
2. **Arithmétique rationnelle exacte.** Les grandeurs sont des `Rational` en SI (m, kg) avec dimension contrôlée. Un pied vaut exactement 381/1250 m. Les `double` sont refusés par `rat()`; un relevé d'écran ou de capteur passe par `fromDouble`, qui arrondit explicitement. Motif : `(3 * 0.1 / 0.3).ceil()` donne 2 en virgule flottante, donc une boîte de trop. Les racines carrées sont calculées en entiers, tronquées à 1e-12.
3. **Calculateurs déclaratifs.** Chaque calculateur décrit ses paramètres (`ParamSpec`) et une fonction pure. L'interface génère les formulaires à partir de cette description. Un résultat conserve entrées, formule, version, hypothèses, net, pertes, brut, emballage et achat. `version` augmente à chaque changement de formule.
4. **Aucune donnée fabricant inventée.** Un rendement propre au produit est facultatif et vide par défaut; sans lui, la ligne donne la quantité nette sans achat. Exception : 350 pi²/gal US, issu des cas de référence du ROADMAP, signalé comme valeur à remplacer.
5. **Plan = graphe.** Nœuds, murs et pièces forment un graphe planaire : un mur mitoyen existe une seule fois. Les coordonnées sont les axes des murs; les surfaces intérieures sont obtenues par décalage d'une demi-épaisseur.
6. **Documents immuables.** Chaque modification de plan crée une nouvelle valeur validée; annuler/rétablir et les révisions conservent les anciennes.
7. **Bilinguisme.** Les textes métier du moteur sont des paires `Bi(fr, en)`; ceux de l'interface sont dans des fichiers ARB.
8. **Application.** Riverpod, go_router, Drift/SQLite. Les documents (plan, estimation) sont stockés en JSON versionné dans des tables Drift.
9. **3D sans dépendance.** Les maillages viennent du moteur, à partir du plan; le rendu V1 utilise `CustomPainter`. Le choix d'un moteur 3D reste ouvert après essais sur appareils.

## Conséquences

- L'identifiant d'application `ca.allureconstruction.allure_construction` est provisoire (voir BRANDING.md).
- Les écrans doivent convertir explicitement les coordonnées tactiles.
- Les plans non orthogonaux ont des longueurs arrondies à 1e-12 m; les plans orthogonaux sont exacts.
