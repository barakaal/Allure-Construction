# État du projet
Phase actuelle : code des phases 0 à 6 et 3A à 3C écrit; essais sur appareils non commencés (3D et 9).
Nom choisi : Allure Construction; disponibilité commerciale non vérifiée. Références réglementaires à vérifier avant activation.
## Journal
- Décisions initiales : Flutter, moteur Dart pur, local-first, quantités prioritaires.
## À chaque session
Date | phase | changements | tests et résultats | blocages | décisions | prochaine action.

- v1.1 : spécification Allure Scan ajoutée; aucune implémentation ni test physique effectué. Phase 0 inchangée.

- v1.2 : identité et slogan confirmés, logo original ajouté, Allure Scan obligatoire en V1, guide cloud ajouté. Aucun code applicatif ni test Flutter exécuté.

## Session du 2026-12-24 — application V1

### État par phase
| Phase | État | Reste à faire |
|---|---|---|
| 0 Squelette, CI, ADR | Fait | — |
| 1 Moteur | Fait | — |
| 2 Calcul rapide, projets, CSV | Fait | Essai sur téléphone |
| 3 Plan 2D | Fait | Essai tactile sur téléphone |
| 3A Relevé, fusion | Fait | — |
| 3B Coins guidés (ARCore, ARKit) | Code écrit | **Aucun essai physique** |
| 3C RoomPlan | Code écrit | **Aucun essai physique** |
| 3D Corrections, recalcul, essais | Parcours fait | Protocole d'essais de ALLURE_SCAN.md |
| 4 Calculateurs étendus | 24 calculateurs | Revue des hypothèses par un professionnel |
| 5 Règles, prix, taxes, PDF | Prix manuels, taxes paramétrables, PDF | Aucune règle réglementaire saisie ni activée |
| 6 Vue 3D | Fait | Vérifier l'affichage sur appareils |
| 7, 8 | Reportées hors V1 | Le suivi « acheté / installé » de base existe |
| 9 QA | Commencée (accessibilité, tests de parcours) | Appareils, sécurité, publication après accord |

### Fichiers
- `packages/allure_engine/` : moteur Dart pur et ses tests.
- `lib/` : données (Drift), application (Riverpod), interface, exports, pont natif.
- `android/.../ArMeasureActivity.kt`, `ArMath.kt`, `CameraBackground.kt` : mesure ARCore.
- `ios/Runner/ArMeasureController.swift`, `RoomScanController.swift`, `ScanPlugin.swift` : ARKit et RoomPlan.
- `drift_schemas/` : schéma v1 exporté, base des futures migrations.
- `.github/workflows/ci.yml`, `docs/adr/0001-architecture.md`.

### Décisions
- Calculs en fractions exactes SI; arrondi seulement à l'achat ou à l'affichage.
- Un rendement de produit est à saisir par l'utilisateur, sauf 350 pi²/gal US, donné par ROADMAP.md et signalé comme valeur à remplacer.
- Un relevé crée toujours une pièce **brouillon**; la comparaison avec un plan exige une décision par changement et archive la révision précédente.
- Relevé par caméra : seules des coordonnées sortent de l'écran natif, aucune image. Un mur non vu fait échouer le contour au lieu d'être inventé.
- Les relevés guidés ne mesurent pas les portes et fenêtres; elles s'ajoutent dans le plan. RoomPlan les fournit.
- Taxes par défaut 5 % et 9,975 % : modifiables, **à vérifier** par l'utilisateur.
- Icônes générées par redimensionnement du logo original, inchangé. À 228 px, l'icône iOS de 1024 px est un agrandissement un peu flou : une source plus grande est souhaitable avant publication.
- Identifiant `ca.allureconstruction.allure_construction` provisoire. Il devient définitif à la première publication.
- APK de débogage téléchargeable depuis la CI pendant 14 jours, avec l'accord du propriétaire, pour les essais sur appareils (`.github/workflows/ci.yml`). La clé de débogage change à chaque compilation : il faut désinstaller avant d'installer une autre version, donc sauvegarder ses projets d'abord.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 143 réussis |
| `flutter test` (base et parcours) | 21 réussis |
| Contrôle visuel des écrans (captures de rendu, téléphone et tablette) et du PDF | Fait |
| Compilations CI | APK Android de débogage et application iOS non signée : réussies. Tests Kotlin de visée : réussis |
| Précision AR, caméra, LiDAR | **Non testé** : exige des appareils |

### Erreurs rencontrées et corrigées
- Dernier entraxe d'ossature trop grand : montant ajouté.
- Écran de projet non rafraîchi après certaines écritures : requête observée réécrite.
- Faces 3D mal superposées : tri remplacé par un arbre BSP, vérifié par lancer de rayons.

### Blocages
- `dl.google.com` est inaccessible depuis l'environnement cloud : Android n'est compilé que par la CI.
- iOS ne se compile que sur macOS, donc par la CI. Ce job est gratuit tant que le dépôt est public.

### Prochaine action
Installer l'application sur un Android ARCore et un iPhone LiDAR, puis suivre le protocole d'essais de ALLURE_SCAN.md : comparer au ruban, noter erreur absolue, erreur relative, dérive et taux d'échec. Aucun seuil de précision avant ces résultats.
