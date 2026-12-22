# Roadmap et critères de sortie
0. Inspecter outils/dépôt, écrire ADR architecture, créer squelette, CI et tests. Sortie: build ou blocage documenté.
1. Moteur unités, géométrie, quantités, pertes, emballages, catalogue initial. Sortie: tests unitaires des cas de référence et limites.
2. Calcul rapide et projets locaux; formulaires, résultats explicables, sauvegarde, export CSV. Sortie: test parcours hors ligne et restauration.
3. Plan 2D: murs, pièces, ouvertures, faces, cotations, annuler/rétablir. Sortie: modification du plan recalcule les résultats sans doublons.
4. Étendre calculateurs: sous-sol, béton, isolation, toiture, extérieur, inventaires techniques. Sortie: tests par famille et revue des hypothèses.
5. Référentiel réglementaire versionné et vérifié, prix manuels/catalogues autorisés, taxes paramétrables, PDF. Sortie: traçabilité de chaque règle et prix.
6. 3D géométrique: extrusion des murs, ouvertures, matériaux, vues structure/finition. Sortie: correspondance dimensionnelle avec 2D sur iOS/Android.
7. Suivi chantier, achats, révisions, synchronisation facultative, sauvegarde. Sortie: tests migrations, conflits et restauration.
8. IA décorative et suggestions explicables; jamais source de vérité du métré. Sortie: séparation visuel indicatif/plan mesuré.
9. QA, performance, accessibilité, sécurité, confidentialité, publication après accord. Sortie: tests appareils, audit règles, documentation.
## Cas de référence
Pièce 10x12 pi, hauteur 8 pi, porte 3x7 pi, fenêtre 3x4 pi: sol/plafond 120 pi², périmètre 44 pi, murs bruts 352 pi², murs nets une face 319 pi², plinthes nettes 41 pi. Sol +10%=132 pi²; boîte 20 pi² =>7 boîtes. Peinture murs 2 couches à 350 pi²/gal US =>1,823 gal US avant pertes, environ 6,90 L. Dalle 10x12 pi, épaisseur 4 po =>40 pi³ (~1,133 m³), avant pertes. Tester également murs partagés, ouvertures chevauchantes, formes L, conversion métrique, pertes zéro, arrondis et sauvegarde.

## Extension phase 3 — Allure Scan
Après éditeur 2D, exécuter 3A à 3D de ALLURE_SCAN.md; validation physique avant déclaration de précision.

## Jalons V1
Phases 0–6, incluant obligatoirement 3A–3D, puis QA de phase 9 avant livraison V1. Sauvegarde locale et export PDF inclus; suivi chantier avancé, synchronisation et IA reportés. Un prototype AR doit être testé physiquement avant validation finale.
