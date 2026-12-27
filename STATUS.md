# État du projet
Phase actuelle : code des phases 0 à 9 et 3A à 3D écrit; dossiers des magasins préparés dans `store/`; rien n'est publié. Restent, hors code : essais au ruban (3D), relecture des hypothèses (4) et des règles (5) par une personne compétente, contrôle 2D/3D (6) et essais de la phase 9 sur appareils réels (`docs/ESSAIS-APPAREILS.md`), puis accord du propriétaire avant toute publication.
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
- APK de débogage téléchargeable depuis la CI pendant 14 jours, avec l'accord du propriétaire, pour les essais sur appareils (`.github/workflows/ci.yml`). La clé de débogage de la CI peut changer : pour les essais du propriétaire, le même APK est signé avec une clé de débogage locale stable, et les versions s'installent l'une sur l'autre.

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

## Session du 2026-12-25 — édition directe, aménagement et ossature assemblée
Demande du propriétaire : dessiner au lieu de remplir des champs, déplacer et étirer les éléments en 2D et en 3D, compléter la vue structure, ajouter la décoration.

### Changements
- **Dessin** : pièce au doigt, contour libre, cloison; murs, coins, plafond, portes et fenêtres se glissent et s'étirent par poignées, en 2D comme en 3D (`plan_editor.dart`, `plan_tools.dart`, `plan_canvas.dart`, `plan_painter.dart`).
- **3D** : perspective, murs de devant escamotés, visite à hauteur d'yeux, sélection au toucher (`scene3d.dart`, `plan_3d_view.dart`, qui remplacent `view3d_page.dart`).
- **Structure** : linteaux, poteaux, jambages, coins, sablière double croisée, clouage, attaches, ancrages, solives, boîtes, câbles et tuyaux; toucher une pièce donne son rôle et sa longueur (`structure.dart`, `framing.dart`).
- **Aménagement** : 93 objets, 7 pièces modèles, sols, couleurs, styles de portes et fenêtres (`items.dart`, `placement.dart`, `furnish.dart`, `item_library.dart`, `decor_sheets.dart`), inventaire dans les matériaux et dessin dans le PDF.
- **CI** : APK d'essai optimisé arm64 au lieu du débogage, clé de débogage conservée en cache.

### Décisions
- Les champs restent offerts dans « Détails » : précision au clavier et accessibilité.
- Plans au format JSON v2; les plans v1 restent lisibles. Aucune migration de base de données.
- L'ossature 3D (sections, linteaux, clouage, connecteurs, réseaux) est **illustrative et non certifiée**, affichée comme telle. Elle ne modifie aucun calcul de matériaux.
- Dimensions des objets : valeurs génériques de départ, pas celles d'un produit. Aucun prix ajouté.
- Pas de réduction de code (R8) dans l'APK tant qu'ARCore n'a pas été essayé avec elle.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 165 réussis |
| `flutter test` (base, outils, parcours, accessibilité) | 37 réussis |
| Captures de rendu : téléphone, tablette, sombre, PDF | Contrôlées |
| Fluidité et gestes sur un vrai téléphone, précision AR | **Non testé** |

### Limites connues
- Un seul étage par plan; pas d'escalier reliant deux plans, de toit ni d'éclairage simulé.

### Prochaine action
Essai tactile sur téléphone, puis protocole d'essais de ALLURE_SCAN.md.

## Session du 2026-12-25 (suite) — finition
Retour du propriétaire après installation : la 3D est fluide sur son téléphone; il reste à peaufiner.

### Changements
- **Pièces emboîtées** : une pièce se déplace en bloc avec ses meubles et ouvertures, s'accole à sa voisine et partage le mur (`plan.dart`, `placement.dart`). Les pièces modèles s'accolent seules, porte vers la voisine, sans gêner un meuble ni enfermer une fenêtre (`furnish.dart`).
- **Vue de face d'un mur** : cotes, ouvertures et objets à glisser en hauteur, ossature en option (`elevation_view.dart`).
- **Listes de matériaux depuis le plan** : tout ce qui est calculable se coche d'un coup; une valeur de produit manquante ouvre le formulaire, elle n'est jamais supposée (`materials_sheet.dart`).
- **Cartes** : maquette 3D des projets et des plans, plan dupliqué (`plan_thumb.dart`).
- **3D** : transitions de caméra, noms des pièces, marche continue en maintenant le bouton, murs infranchissables sauf par une porte ou un passage.
- **Divers** : image de la vue partagée en PNG, retour tactile à la saisie et à l'accolage.

### Erreurs corrigées
- La saisie partait d'un point situé une vingtaine de pixels après le toucher : mauvaise cible possible et élément en retard sur le doigt, en 2D et en 3D. Elle part maintenant du point touché.
- Après un geste à deux doigts, le doigt restant pouvait saisir un élément par accident.
- Glisser une fenêtre en hauteur pouvait la décaler de côté d'une fraction de pouce.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 169 réussis |
| `flutter test` | 41 réussis |
| Captures de rendu, format téléphone, thème clair | Contrôlées |
| Fluidité de la 3D sur téléphone (version précédente) | Confirmée par le propriétaire |
| Nouveaux gestes, retour tactile, partage d'image sur téléphone; précision AR | **Non testé** |

### Limites connues
- Un seul étage par plan; pas d'escalier reliant deux plans, de toit ni d'éclairage simulé. Les ajouter serait un changement de périmètre à valider.
- Un mur diagonal ne s'aimante pas à une voisine; un déplacement qui ferait tomber un mur sur une ouverture est refusé avec sa raison.

### Prochaine action
Essai des nouveaux gestes sur téléphone, puis protocole d'essais de ALLURE_SCAN.md.

## Session du 2026-12-26 — maison complète, réseaux et mode réel
Demande du propriétaire : étages, escaliers, toits, revêtements extérieurs, plus d'objets, électricité, plomberie, chauffage, climatisation, et un mode photoréaliste à côté de la vue dessinée. Cette demande valide l'élargissement de périmètre noté aux sessions précédentes; les limites « un seul étage » et « pas de toit ni d'éclairage simulé » sont levées.

### Changements
- **Étages** : chaque plan d'un projet est un niveau (sous-sol, rez-de-chaussée, étage ou plan à part); un nouveau niveau reprend celui du dessous, visible en filigrane (`building.dart`, `house_page.dart`, `house_sheets.dart`).
- **Escaliers** : droit, en L, en U, colimaçon; hauteur liée au niveau, trémie percée au niveau du dessus (`stairs.dart`).
- **Toits et façades** : plat, un, deux ou quatre versants, pente et débord; neuf revêtements; surfaces de façades, toit, rives et soffites qui préremplissent les calculateurs.
- **Mode réel** : lancer de rayons sur l'appareil, hors ligne, jour, soir ou nuit, lampes, qualité HD (`tracer.dart`, `real_scene.dart`, `real_render.dart`, `real_view.dart`). L'image s'affine quand la caméra est immobile. La vue dessinée est inchangée.
- **Réseaux** : câbles, eau froide et chaude, évacuation, conduits, sorties d'air, réfrigérant et chauffage à eau tracés à angles droits entre les objets posés, en calque 2D, dans la vue structure et en trois métrés (`networks.dart`).
- **Objets** : 210 au lieu de 93, dont plomberie, chauffage et climatisation, décoration et extérieur (`items_more.dart`).

### Décisions
- Plans au format JSON v3; les versions précédentes restent lisibles. Aucune migration de base de données.
- Un réseau n'est tracé jusqu'à une source que si l'utilisateur l'a posée (panneau, entrée d'eau, chauffe-eau, colonne, fournaise…). Sinon un avis dit quoi poser; aucune position n'est supposée.
- Calibres, circuits, protections, diamètres, pentes, évents, charges et débits **ne sont pas calculés**; toit et escaliers ne sont pas une conception structurale ni un contrôle de conformité. Les métrés sont affichés « non certifiés ».
- Un métré sur toutes les pièces compte aussi les objets posés dehors; sur une partie des pièces, non.

### Erreurs corrigées
- Toits dessinés un étage trop bas; intérieurs trop sombres et façades du soir surexposées en mode réel.
- Contraste mesuré insuffisant du bouton « Réel » : graisse alignée sur les autres boutons de vue.
- Objets posés dehors absents de l'inventaire.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 200 réussis |
| `flutter test` | 50 réussis |
| Captures de rendu, format téléphone, thème clair (maison, réseaux, mode réel, objets) | Contrôlées |
| Vitesse, chaleur, batterie et réalisme du mode réel sur téléphone | **Non testé** |
| Nouveaux gestes sur téléphone; précision AR | **Non testé** |

### Limites connues
- Les plaques de sol extérieures (patio, entrée) sont des objets : pas de métré de matériaux.
- Les objets sont des modèles simplifiés; le mode réel soigne la lumière et les matières, pas la forme fine d'un produit réel.

### Prochaine action
Essai du mode réel et de la maison sur téléphone, puis protocole d'essais de ALLURE_SCAN.md.

## Session du 2026-12-26 (suite) — structure bois, réseaux entre étages, liste vivante et prix
Demande du propriétaire : câbles et tuyaux entre les étages, mode réel stable pendant les gestes, rotation 3D dans le bon sens, liste de matériaux automatique par plan avec coût, prix d'Internet par région; puis une structure plus détaillée, sans connecteurs métalliques partout, avec les couleurs des images fournies.

### Changements
- **Structure** (`structure.dart`, `carpentry.dart`, `framing.dart`) : plaques et étriers métalliques retirés; assemblages bois cloués (têtes de clous aux joints, sablières chevauchées). Boulons seulement au niveau posé sur la fondation. Ajouts : petits montants aux deux bouts des ouvertures, fourrures de linteau, trémie d'escalier à solives doublées, entretoises, sous-plancher, chevrons, faîte et bordures.
- **Couleurs** : linteau vert, poteau d'appui jaune, montant pleine hauteur rouge, petit montant violet. La légende isole un rôle (nombre, longueur, clouage); montage étape par étape.
- **Réseaux** : colonnes verticales d'un étage à l'autre, chaque niveau comptant sa part; vue de toute la maison (`networks.dart`, `house_page.dart`).
- **Matériaux** : liste recalculée à chaque modification; listes et articles à cocher, réglages ajustables, retour à l'automatique (`materials.dart`, `material_lists.dart`, `materials_sheet.dart`). Exports PDF et CSV alignés.
- **Prix** : prix de détaillants relevés par recherche web le 2026-12-26, 13 provinces et territoires, taxes proposées, recherche en ligne à la demande (`prices.dart`, `pricing.dart`, `price_sheet.dart`).
- **Vue 3D** : le mode réel reste affiché pendant les gestes; la rotation suit le doigt.

### Décisions
- Le clouage affiché cite sa source : Colombie-Britannique 2012, div. B, 9.23. Texte lu par **extraits de recherche**, statut « non validé »; le texte officiel n'a pas pu être ouvert. Aucune règle d'une autre province n'est affirmée.
- Un étrier reste une option admise par ce code pour les solives d'enchevêtrure; il n'est plus dessiné.
- Les petits montants de bout s'ajoutent aussi au métré d'ossature : les quantités de montants augmentent un peu.
- Un prix en ligne est toujours marqué « indicatif », avec date et détaillant, et ne remplace jamais un prix saisi. Aucun site n'est interrogé automatiquement.
- Aucune migration : les choix de liste utilisent la table de réglages; champ facultatif dans les sauvegardes.

### Erreurs corrigées
- Rotation 3D inversée; mode réel qui disparaissait pendant un geste; vue 3D cadrée trop serrée.
- Un prix à l'unité multiplié par le besoin plutôt que par les emballages entiers achetés.
- Plan de coupe accéléré, à résultat identique.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 215 réussis |
| `flutter test` | 70 réussis |
| Captures de rendu, format téléphone (structure, réseaux, liste) | Contrôlées |
| Structure, liste et prix sur téléphone; précision AR | **Non testé** |

### Limites connues
- Sections, portées, contreventement et ancrage ne sont pas calculés.
- Plusieurs articles n'ont pas de prix relevé : le total est alors marqué partiel.

### Prochaine action
Essai sur téléphone; faire valider le clouage avec l'édition du code de la province visée.

## Session du 2026-12-26 (suite) — charpente chiffrée, tous les étages, visite et mode réel sur puce graphique
Demande du propriétaire : solives, chevrons et clous dans la liste de matériaux; voir tous les étages ensemble; se déplacer dans les pièces; un mode réel moins lourd, plus net et plus fluide.

### Changements
- **Matériaux** (`structure_takeoff.dart`, `materials.dart`, `prices.dart`) : trois listes automatiques. « Solives et sous-plancher » (solives, rives, trémies, entretoises, panneaux); « Chevrons et charpente du toit » (chevrons, faîte, arêtiers, noues, bordures, solives de plafond, panneaux de toit); « Clous de charpente » par longueur. Les pièces comptées sont celles de la vue structure.
- **Étages** (`levels_page.dart`, `house_page.dart`) : tous les plans côte à côte ou superposés; maison 3D éclatée.
- **Visite** (`walk.dart`) : pièce par pièce, escaliers montés et descendus, toucher le sol pour s'y rendre, manette analogique. En esquisse et en mode réel.
- **Mode réel** (`real_gpu.dart`, `real_bake.dart`, `real_mesh.dart`, `shaders/`) : la lumière est calculée une fois sur les surfaces, puis la puce graphique dessine chaque image à la définition de l'écran. L'ancien rendu sert encore à l'image fixe HD et aux appareils sans accès direct à la puce.

### Décisions
- Ni solives sur une dalle de béton ou au sous-sol, ni charpente de toit sur un étage couvert.
- Les solives de plafond sont dessinées en 2x6 (et non 2x10), comme les chevrons et comme la liste. Aucune section n'est calculée : elle reste à choisir selon un plan approuvé.
- Trois clous de 82 mm au bas de chaque chevron : même source que le reste du clouage (C.-B. 2012, lu par extraits, **non validé**). Le nombre au faîte et le clouage du sous-plancher sont des **hypothèses modifiables**, sans source validée.
- Un prix de boîte de clous est ramené au clou : le coût réel sera celui de boîtes entières.
- `flutter_gpu` (fourni avec Flutter, encore expérimental) est ajouté; les shaders compilés sont dans le dépôt et se régénèrent avec `tool/shaders.sh`.
- Aucune migration.

### Erreurs corrigées
- Le haut des petits montants sous une fenêtre était compté cloué deux fois.
- Lumière tachetée ou qui fuyait par les surfaces enfouies dans le nouveau rendu.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 225 réussis |
| `flutter test` | 78 réussis, 1 ignoré (il exige la puce graphique) |
| Ce même essai, puce graphique simulée | Réussi |
| Captures de rendu, format téléphone (liste, étages, visite, mode réel) | Contrôlées |
| Fluidité et chaleur du mode réel sur téléphone; iPhone; précision AR | **Non testé** |

### Limites connues
- Poutres, colonnes, entraits, pignons, contreventement et ancrages ne sont pas comptés; ni les clous des rives, des trémies, des plis de linteau, du revêtement mural et des panneaux de toit.
- Une pièce plus longue que la longueur commerciale est comptée en morceaux, avec un avis.
- Les clous de 51, 63 et 76 mm n'ont pas de prix relevé.

### Prochaine action
Mesurer la fluidité du mode réel sur le Z Fold; faire valider le clouage avec l'édition du code de la province visée.

## Session du 2026-12-26 (suite) — studio 3D photoréaliste (en cours)
Demande du propriétaire : environnement 3D complet, skills, scène de validation, documents.

### Changements
- `tool/studio/` : salon de validation (Blender, Cycles), textures générées, cuisson de lumière, visionneuse Three.js.
- `skills/` : 7 skills maison. `.agents/skills/` : 31 skills tiers inspectés et copiés; `.claude/skills/` : liens.
- `SKILLS.md`, `docs/*.md` (8 documents), `docs/renders/`; un paragraphe ajouté à `AGENTS.md` et `CLAUDE.md`.

### Décisions
- L'application reste en Flutter; aucun fichier de l'application n'est modifié. Raisons dans `docs/3D-ARCHITECTURE.md`. (Modifiés ensuite : voir la section suivante.)
- Aucune ressource externe : textures et objets générés par programme.
- Aucune migration.

### Tests réellement exécutés
`flutter analyze` : aucun problème. `flutter test` : non relancé, aucun code Dart modifié. Essais 3D, temps et ce qui n'est pas testé : `docs/TEST-REPORT.md`.

### Prochaine action
Finir les rendus et la lumière de la visionneuse, les inspecter, compléter `docs/TEST-REPORT.md`; mesurer le mode réel sur téléphone avec un geste contrôlé.

## Session du 2026-12-26 (suite) — skills 3D appliqués au mode réel
Demande du propriétaire : se servir des skills ajoutés pour améliorer l'application elle-même, puis l'installer sur le Z Fold. Les documents ne parlent plus de matériel étranger au projet.

### Changements
- `packages/allure_engine/lib/src/sculpt.dart`, `real_models.dart` (nouveaux) : 43 objets sculptés en mode réel (canapés, lits, tables, chaises, luminaires, plantes, vases, livres, salle de bain, éviers). Les croquis 2D et 3D, les quantités et le catalogue ne changent pas.
- `light_cache.dart` (nouveau), `real_mesh.dart`, `tracer.dart`, `lib/application/real_bake.dart` : lumière plus lisse, maillage plus fin près des objets, fuites aux coins corrigées.
- `mesh.dart` (`wallSkin`), `real_scene.dart` : chaque mur est d'un seul tenant, sans fissure.
- `shaders/` : abat-jour allumés, feuilles à contre-jour, nervures, duvet des tissus, ciel et pelouse plus justes.
- `packages/allure_engine/test/real_models_test.dart` (nouveau).
- `lib/presentation/walk.dart`, `scene3d.dart` : la visite commence à une place libre et les meubles à hauteur d'yeux arrêtent la marche. Avant, elle pouvait commencer dans une armoire.

### Décisions
- Les objets sculptés gardent les dimensions du catalogue; un essai le vérifie, à 6 cm près pour drap, feuilles et poignées.
- Aucune ressource externe, aucune migration.

### Tests réellement exécutés
- `flutter analyze` : aucune erreur ni avertissement.
- `dart test` (moteur) : 228 réussis. `flutter test` : 78 réussis, 1 ignoré faute de puce graphique, puis réussi à part avec une puce simulée.
- Plan de démonstration : 298 377 triangles (194 070 avant). Images regardées : `docs/renders/application_mode_reel.jpg`.

### Reste connu
- Quelques points d'un pixel aux arêtes, légères marbrures derrière un canapé.
- Z Fold : 45 à 48 images par seconde en rotation, aucune perdue; 625 Mo de mémoire graphique, au-dessus de l'objectif de 512 Mo.
- Visionneuse web : taches de lumière sur les formes courbes.

### Prochaine action
Réduire la mémoire graphique du mode réel et viser 60 images par seconde; essayer l'application sur iPhone.

## Session du 2026-12-26 (soir) — étages sur un même plan, escaliers de charpente
Demandes du propriétaire : corriger les marbrures, dépasser 60 images par seconde, voir tous les étages sur un même plan, objets plus réalistes; pouvoir intégrer un escalier à la structure.

### Changements
- Mode réel : lumière du soleil adoucie sans grain, reflets de la pièce, bois et literie refaits, 28 meubles et appareils sculptés de plus (`real_cabinets.dart`), cadence de l'écran demandée au téléphone (`MainActivity.kt`).
- Maison : vue « Tous sur un plan »; toucher une pièce y fait entrer (`house_page.dart`, `building.dart`).
- Escalier « Structurel » (`stair_framing.dart`, nouveau) : limons entaillés, marches, contremarches, planche de suspension, palier sur poteaux. Une couleur par pièce dans la vue Structure, une étape de montage, une liste « Escaliers de charpente » liée au coût.

### Décisions
- L'option est par escalier et désactivée au départ. Champ facultatif `stringers` dans le plan : les anciens plans se lisent sans changement, aucune migration. Une version antérieure de l'application ignore l'option.
- Un escalier structurel n'est plus compté comme objet acheté. Le colimaçon reste un objet préfabriqué.
- Aucun connecteur de métal dessiné. Aucune règle citée : l'article du code sur les limons n'a pas pu être lu. Sections (2x12, 2x10, 4x4), entraxe de départ des limons (600 mm) et clous sont des hypothèses, résultat non certifié.
- Un escalier trop raide pour un limon entaillé est refusé avec une explication.

### Tests réellement exécutés
- `flutter analyze` : aucun problème. `dart test` (moteur) : 242 réussis. `flutter test` : 71 réussis dans `test/app`, 1 ignoré faute de puce graphique; 9 réussis dans `test/data` et `test/drift`.
- Images regardées : `docs/renders/escalier_structurel.jpg`, `docs/renders/application_mode_reel.jpg`.

### Erreurs rencontrées
- **Installation refusée sur le Z Fold** : signature différente. La clé d'essai était dans un cache de la CI réservé à la PR n° 1; après la fusion, une nouvelle clé a été créée. L'ancienne n'est plus accessible. Rien n'a été désinstallé.

### Prochaine action
Avec l'accord du propriétaire : sauvegarder ses projets, réinstaller une fois avec une clé stable gardée hors de Git, restaurer, puis mesurer la fluidité. La cadence de 60 images par seconde n'est pas encore mesurée sur cette version.

## Session du 2026-12-26 (nuit) — main levée, portes ouvrantes, pièce sur un mur
Demande du propriétaire : dessiner à la main des murs et des pièces, ouvrir portes et fenêtres en se déplaçant, ajouter des pièces sur le mur sélectionné.

### Fichiers
- `packages/allure_engine/lib/src/freehand.dart` (nouveau) : `readInk` lit un trait et le redresse; `applyInk` l'ajoute au plan; `draftOnWall` appuie une pièce sur un mur.
- `packages/allure_engine/lib/src/leaves.dart` (nouveau) : vantaux mobiles de chaque modèle de porte et de fenêtre, porte devant soi.
- `plan.dart` : `splitRoom` accepte une cloison coudée (`via`). `furnish.dart` : pièce modèle contre un mur donné. `mesh.dart`, `real_scene.dart` : chaque vantail est numéroté.
- `lib/application/plan_editor.dart`, `plan_tools.dart` : outil « Main levée », mur d'appui, poignée « + ».
- `lib/presentation/doors.dart` (nouveau); `plan_3d_view.dart`, `house_page.dart`, `scene3d.dart`, `real_gpu.dart`, `real_view.dart`, `editor_bars.dart`, `plan_canvas.dart`, `plan_painter.dart`; `shaders/scene.vert`, `shade.vert` et le paquet de shaders.

### Décisions
- Main levée, en 2D et en 3D : une boucle fait une pièce, un trait dans une pièce fait un mur (droit ou en L), un trait dehors qui rejoint deux fois la maison fait une pièce accolée. Des murs dessinés un à un attendent que le contour se ferme. Le résultat est déterministe : cotes intérieures rondes (3 po ou 5 cm), alignement sur les murs voisins. Une annulation retire un dessin.
- Mur extérieur choisi : tirer le « + », dessiner la pièce, prendre une pièce modèle, ou saisir des mesures. L'outil « Pièce » s'appuie aussi sur ce mur.
- « Dessiner au doigt » s'appelle maintenant « Tracer un rectangle », pour ne pas le confondre avec la main levée.
- Visite : toucher une porte ou une fenêtre l'ouvre ou la ferme; un bouton l'offre aussi quand elle est devant soi; une porte s'ouvre seule quand on marche vers elle. Rien n'est enregistré dans le plan.
- Mode réel : la lumière indirecte reste celle des portes fermées; ombres du soleil, reflets et « HD » suivent les portes. Recalculer la lumière à chaque porte ferait saccader la visite.
- Les mouvements sont une illustration : ils ne remplacent pas les dégagements du fabricant. Une porte ouverte peut traverser un meuble.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 286 réussis |
| `flutter test` (application, données, migrations) | 83 réussis, 1 ignoré (lancé à part, ligne suivante) |
| `gpu_test.dart` sur puce graphique simulée | 1 réussi |
| Contrôle visuel | Regardés en 2D : trait, pièces, mur choisi, « + ». Regardés en 3D dessin et réel : portes battantes, pliantes, coulissantes et de garage, fenêtres, à trois degrés d'ouverture |
| Téléphone | **Non testé** : ni installation, ni fluidité de cette version |

### Erreurs rencontrées et corrigées
- Mode réel : quand la puce graphique prend du retard, les réglages de la carte d'ombre et de la sonde de reflets pouvaient être réécrits avant usage; le soleil traversait alors les murs, ou les reflets prenaient une teinte fausse jusqu'au changement suivant. Ces deux passes ont maintenant leurs propres tampons.
- Trois murs dessinés un à un se refermaient trop tôt en triangle : le contour attend maintenant le dernier mur, d'équerre.

### Limites
- La face extérieure d'une porte d'entrée ouverte garde sa lumière de dehors et paraît trop claire à l'intérieur.
- Quelques points isolés d'un pixel restent aux arêtes en mode réel.

### Prochaine action
Installer cette version sur le téléphone par-dessus la précédente, puis mesurer la fluidité et la mémoire dans une pièce meublée (objectif : 60 images par seconde ou plus).

## Session du 2026-12-26 (nuit, suite) — hauteur des objets déplacés
Constat du propriétaire : des décorations déplacées tombaient au niveau 0 du plancher.

### Causes et corrections
| Cause | Correction |
|---|---|
| Seul le centre de l'objet comptait : au bord d'une table, il tombait | Il reste dessus jusqu'à 15 cm au-delà du bord, ramené sur le meuble |
| Tablette murale, comptoir seul, bibliothèque et réfrigérateur ne portaient rien | Toute surface plane assez large porte; hauteur prise sur la forme du meuble (matelas et assise compris, et non le dossier) |
| En 3D, toucher une table visait le plancher derrière | Le dessus touché est utilisé |
| Objet mural : le doigt hors du mur le descendait au sol | Il garde sa hauteur hors du mur et quand on glisse de côté; un geste vertical la change |
| Hauteur réglée à la main effacée par un déplacement | Conservée, au plafond comme sur une surface |
| Meuble déplacé, tourné ou agrandi : ce qu'il portait restait en l'air | Les objets posés suivent; ceux d'une tablette murale suivent aussi son mur |

Loin de tout meuble, un objet de surface dont la hauteur n'a pas été réglée à la main va toujours au sol. Les objets déjà tombés dans un plan existant ne sont pas relevés d'office : les glisser sur leur meuble suffit.

### Fichiers
`packages/allure_engine/lib/src/placement.dart` (`supportFor`, `carryItem`, `hangsOn`), `mesh.dart`, `real_scene.dart`, `lib/application/plan_tools.dart`, `lib/presentation/plan_3d_view.dart`, `editor_bars.dart`, `plan_panel.dart`; essais `support_test.dart` et `test/app/heights_test.dart`.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 293 réussis |
| `flutter test` (application, données, migrations) | 86 réussis, 1 ignoré (lancé à part) |
| `gpu_test.dart` sur puce graphique simulée | 1 réussi |
| Contrôle visuel | Coussins, lampe, cadre, vase, bougies, portable et livres regardés en 3D dessin; bougies, lampe, vase et coussins en mode réel |
| Téléphone | **Non testé** |

### Prochaine action
Installer cette version sur le téléphone avec l'accord du propriétaire, puis mesurer la fluidité.

## Session du 2026-12-27 — étages superposés, une maison par projet
Demande du propriétaire : les étages en 3D l'un sur l'autre et non côte à côte; ne plus voir chaque pièce listée comme un plan indépendant.

### Changements
- La maison en 3D s'ouvre avec ses étages l'un au-dessus de l'autre, nommés; toucher une pièce y fait entrer. « Toute la maison » les referme; « Côte à côte » reste offert, en dernier.
- Un projet montre une seule carte « Maison » : maquette de la maison entière, total des étages et pièces, puis ses étages en lignes. Les plans à part sont dessous, sous leur propre titre. L'accueil montre aussi la maison entière.
- « Mettre sur l'étage … » (menu d'un plan) : une pièce dessinée dans son propre plan rejoint un étage et partage le mur; plusieurs pièces se posent à un mètre. Confirmation exigée, état d'avant de l'étage archivé.

### Fichiers
`packages/allure_engine/lib/src/plan.dart` (`absorb`), `building.dart` (`joinPlans`), `lib/data/repository.dart` (`joinPlan`), `house_page.dart`, `project_page.dart`, `plan_thumb.dart`, `home_page.dart`, textes; essais `join_test.dart`, `house_test.dart`.

### Limites
- Les étages superposés n'existent qu'en dessin : le mode réel montre la maison refermée.
- L'onglet Matériaux garde une liste par étage.
- Après une réunion, les calculs enregistrés du plan retiré sont marqués périmés.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 295 réussis |
| `flutter test` (application, données, migrations) | 87 réussis, 1 ignoré (lancé à part) |
| `gpu_test.dart` sur puce graphique simulée | 1 réussi |
| Contrôle visuel | Accueil, projet, étages superposés, maison refermée, côte à côte : regardés |
| Téléphone | Version précédente installée et ouverte; celle-ci **non testée** |

### Prochaine action
Installer cette version sur le téléphone, puis mesurer la fluidité.

## Session du 2026-12-27 (suite) — quincailleries du Québec, escaliers dans la structure
Demandes du propriétaire : des prix de référence de quincailleries du Québec dans Achats; « les marches ne font plus partie de la structure ».

### Changements
- **Achats** : BMR, Patrick Morin et Réno-Dépôt s'ajoutent à Canac, Home Depot et RONA. 42 prix relevés le 2026-12-27 avec un moteur de recherche, chacun avec sa page et sa date. Une carte dit combien d'articles chaque magasin affiche; en toucher un fait passer ses prix d'abord. Chaque article compare le coût de toute la quantité par magasin. Un magasin sans prix relevé s'ouvre en recherche.
- **Escaliers** : cause trouvée — un escalier posé démarrait comme simple objet, hors structure. Il est maintenant bâti dans la structure dès sa pose (sauf colimaçon ou pente trop raide), et « Structurel » permet de l'en sortir. Les escaliers déjà posés ne changent pas seuls : la vue Structure offre « Intégrer l'escalier à la structure ».

### Fichiers
`prices.dart`, `stair_framing.dart`, `settings.dart`, `pricing.dart`, `plan_tools.dart`, `price_sheet.dart`, `purchases_view.dart`, `materials_sheet.dart`, `plan_3d_view.dart`, `pdf_export.dart`, textes; essais `materials_test.dart`, `flow_test.dart`, `house_test.dart`.

### Limites
- Les prix sont figés dans l'application : ils ne se mettent pas à jour seuls. Les pages des magasins n'ont pas été ouvertes, seulement les résultats du moteur; plusieurs pages d'un même magasin se contredisaient. Prix courant retenu plutôt que soldé quand les deux étaient visibles.
- Réno-Dépôt n'a que quatre prix : ses pages en montrent peu dans la recherche.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 296 réussis |
| `flutter test` (application, données, migrations) | 89 réussis, 1 ignoré |
| Contrôle visuel | Page Achats, fenêtre de prix, structure avant et après intégration : regardés |
| Téléphone | ffbb9b2 installée et ouverte sur le Z Fold par-dessus l'ancienne |

### Prochaine action
Installer sur le téléphone, puis mesurer la fluidité.

## Session du 2026-12-27 (suite) — scan caméra plus facile
Demande du propriétaire : « vérifie le scan caméra et améliore-le, parfois c'est dur de prendre les mesures ».

### Causes trouvées dans le code Android
- Le premier coin n'était accepté que si ARCore avait déjà vu le plancher exactement sous le viseur, rare dans un coin.
- Le point était pris sur une seule image : toucher le bouton suffisait à le déplacer.
- Une hauteur mal visée ne disait rien; un suivi perdu n'expliquait pas pourquoi.

### Changements
- Plancher vu prolongé jusqu'aux murs; un dessus de table est écarté dès que le plancher est aperçu.
- Mesure = médiane d'une visée tenue immobile; anneau vert quand elle se tient; vibration quand elle est prise; message si la main bouge plus de 3 s.
- Loupe ×3 à côté du viseur; angle affiché à chaque coin; invitation à s'approcher au-delà de 4 m.
- Aimant : se cale sur la rencontre de deux murs vus (20 cm au plus), toujours signalé, désactivable; aucun angle droit supposé.
- Un grand bouton suit la visée : ajouter le coin, refermer au coin 1, prendre la hauteur au-dessus de n'importe quel coin.
- Raisons affichées : trop sombre, trop vite, surface trop unie.

### Fichiers
`ArMath.kt`, `ArMeasureActivity.kt`, `CameraBackground.kt`, `ArMathTest.kt`, `scan_page.dart`, textes.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 296 réussis |
| `flutter test` (application, données, migrations) | 89 réussis, 1 ignoré |
| Calculs de visée (JUnit) | 7 réussis |
| Compilation de l'écran avec des doublures ARCore | Réussie, sauf une annotation antérieure retirée de la copie d'essai |
| Mesure réelle avec la caméra | **Non essayée** : aucune précision annoncée |
| Téléphone | 0ca692a installée et ouverte sur le Z Fold par-dessus l'ancienne |

### Limites
Les seuils (immobilité, 20 cm, 4 m) sont des choix d'usage à régler sur l'appareil. L'écran iPhone garde l'ancienne visée.

### Prochaine action
Installer, puis relever une pièce mesurée au ruban et noter les écarts.

## Session du 2026-12-27 (suite) — références ouvrables
Demande du propriétaire : trouver sur Internet les références des réglages; un toucher ouvre dans l'application la page où chercher les articles.

### Changements
- Chaque référence a sa ou ses pages officielles (Légis Québec, CNRC, RBQ, Gouvernement du Québec, Colombie-Britannique), avec édition et date d'effet quand la source les donne. Le statut reste « non vérifiée » : aucun calcul n'en dépend.
- « Efficacité énergétique » précise maintenant la partie 11 (petits bâtiments d'habitation). La référence de la Colombie-Britannique, déjà citée par la vue Structure, est ajoutée à la liste.
- Page web dans l'application : adresse visible, recherche d'un article ou d'un mot avec surlignage et compte, retour, recharger, ouvrir dans le navigateur. Pages chiffrées seulement; les PDF vont au navigateur.
- Dépendance ajoutée : `webview_flutter` 4.14.1 (équipe Flutter, licence BSD à trois clauses). Permission Android `INTERNET` déclarée; aucune donnée du projet n'est envoyée.

### Fichiers
`regulation.dart`, `text.dart`, `settings_page.dart`, `web_page.dart`, `page_find.dart`, `AndroidManifest.xml`, `pubspec.yaml`, textes; essais `budget_test.dart`, `flow_test.dart`.

### Limites
- Pages trouvées par un moteur de recherche et lues par extraits : ces sites ne sont pas joignables depuis l'environnement de travail. À ouvrir une à une sur l'appareil.
- Aucun site ne réunit les guides des fabricants : le lien mène au recueil de produits évalués du CNRC.
- Les pages de la RBQ se contredisent sur la fin de la période transitoire (octobre 2026 ou 2027) : l'application n'affiche pas de date.
- L'édition 2012 citée pour le clouage n'a pas été trouvée en ligne : le lien mène à l'édition 2024.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 296 réussis |
| `flutter test` (application, données, migrations) | 90 réussis, 1 ignoré |
| Recherche dans la page (Chromium, page d'essai) | Accents, casse, retour au début, page protégée : conformes |
| Contrôle visuel | Liste des références et surlignage : regardés |
| Vue web sur téléphone (d7aa52e, Z Fold) | Texte du règlement en anglais vu à l'écran; le propriétaire confirme que les liens fonctionnent. Recherche d'un article **non confirmée** sur l'appareil |
| Compilation Android sur GitHub (2e39c7f) | **Échouée** : l'analyse `lintVital` plante sous Java 17 (`List.removeLast` absent) sur `webview_flutter_android`. Corrigé en compilant avec Java 21, analyse conservée |

### Après installation
- Les pages du CNRC s'ouvrent maintenant en français quand l'application est en français; les deux adresses répondent depuis le téléphone (200). Pas encore installé.
- Incident : des touches automatiques envoyées au téléphone sont tombées dans une autre application, faute de vérifier l'application affichée avant chacune. Règle : vérifier l'application au premier plan avant chaque touche et s'arrêter si elle change.

### Prochaine action
Relever une pièce mesurée au ruban et noter les écarts du scan.

## Session du 2026-12-27 (suite) — sécurité, confidentialité et fin du code de la phase 3
Demande du propriétaire : commencer la revue de sécurité et de confidentialité, et poursuivre la phase 3 jusqu'à la fin. La PR 2 est fusionnée dans `main`; 3329651 est installé sur le Z Fold.

### Changements
- **Sécurité** : constats, corrections et points restants dans `docs/SECURITY-PRIVACY.md`. Section « Confidentialité » dans les réglages, avis ARCore sur l'accueil.
- **Deux points** : distance entre deux points de n'importe quelle surface vue.
- **Portes et fenêtres** : après la fermeture au coin 1, un coin bas puis le coin haut opposé donnent position, largeur, allège et hauteur. Le point est lu sur les murs déjà relevés : une ouverture vide se vise aussi.
- **iPhone** : la visée stabilisée, l'aimant sur le coin des murs, le plancher prolongé et les nouveautés ci-dessus rejoignent Android.
- **Aperçu coté** du relevé, avec ses ouvertures.
- **Journal d'essais** : longueur au ruban contre valeur brute de la caméra, par appareil et condition; erreurs absolue et relative, tendance, dérive, échecs, partage en CSV. Recaler un côté ou une hauteur y ajoute l'essai.

### Décisions
- Le journal est gardé dans la table des réglages : aucune migration. Il ne fait pas partie des sauvegardes de projet.
- Une annulation n'est pas un échec. Le bilan constate des essais; aucun seuil ni aucune précision n'est annoncé.
- Une ouverture n'est relevée qu'une fois le contour refermé, pour que ses murs ne bougent plus.

### Fichiers
`trial.dart`, `capture.dart`, `numeric.dart`, `ArMath.kt`, `ArMeasureActivity.kt`, `MainActivity.kt`, `AndroidManifest.xml`, `res/xml/`, `ArMeasureController.swift`, `ScanPlugin.swift`, `scan_bridge.dart`, `scan_page.dart`, `trials_page.dart`, `settings_page.dart`, `home_page.dart`, `web_page.dart`, `file_gateway.dart`, `repository.dart`, `providers.dart`, textes, `ci.yml`; essais `trial_test.dart`, `flow_test.dart`, `repository_test.dart`, `ArMathTest.kt`.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 300 réussis |
| `flutter test` (application, données, migrations) | 92 réussis, 1 ignoré |
| Calculs de visée Android (JUnit) | 8 réussis |
| Écran de mesure Android compilé avec des ébauches d'ARCore | Réussi |
| Code iPhone, types vérifiés avec le SDK iOS 26.5 sur un Mac | Aucune erreur |
| Calculs de visée iPhone exécutés sur un Mac | Tous justes |
| Compilation iPhone sur GitHub | **Jamais faite sur ce code** : la tâche de `main` a été annulée, faute de machine disponible |
| Contrôle visuel | Accueil, scan, aperçu coté, journal, confidentialité : regardés |
| Nouvelles mesures avec une vraie caméra, Android ou iPhone | **Non essayées** |

### Prochaine action
Phase 3D : essais physiques au ruban, notés dans le journal d'essais. La phase 3 n'est pas terminée avant eux.

## Session du 2026-12-27 (suite) — phases 4, 5 et 6
Demande du propriétaire : installer la version du scan, puis faire les phases 4, 5 et 6 au complet. 3d38bf9 est installé sur le Z Fold, par-dessus la version précédente.

### Changements
- **Phase 4, calculateurs** (`catalog_more.dart`) : sous-sol (semelles, murs, dalle, granulats, coffrage, enduit, drain), faîtières, noues et larmier, coins et moulures de revêtement, descentes, charpente de terrasse, colle de plancher, rubans et scellants. Sous-sol, bordures de toit et moulures prennent leurs longueurs sur le plan; ils sont proposés, jamais ajoutés d'office.
- **Phase 4, revue** : `docs/HYPOTHESES.md`, produit à partir du catalogue; un essai échoue s'il est périmé.
- **Phase 5, règles** : une personne nommée peut consigner sa vérification (édition, référence, dates). La déclaration est affichée comme telle, dans les réglages et le PDF, et peut être retirée.
- **Phase 5, prix** : historique et origine de chaque prix; demande de prix en CSV à faire remplir par un fournisseur, relue puis confirmée; chaque ligne douteuse est refusée avec sa raison.
- **Phase 5, PDF** : prix unitaire, date et origine de chaque prix; référentiels avec leur état de validation.
- **Phase 6** (`dimension_check.dart`) : murs, planchers, ouvertures et ossature remesurés sur les faces 3D puis comparés au plan 2D; accessible sur l'appareil par le menu du plan, « Vérifier 2D et 3D ».

### Décisions
- Aucune dimension de béton ni de terrasse n'est proposée : elles se lisent sur un plan approuvé. Ces calculs sont « non certifiés ».
- Aucun calcul ne dépend d'une règle, même vérifiée.
- Historique et vérifications sont gardés dans la table des réglages : aucune migration. L'historique suit la sauvegarde du projet, les vérifications restent sur l'appareil.
- Dans un tableau de prix à virgules (anglais), un prix contenant une virgule est refusé plutôt que deviné.

### Erreurs rencontrées et corrigées
- Noues d'une maison en L introuvables : le toit y est dessiné par deux volumes qui se croisent. Les arêtes sont maintenant cherchées sur la surface visible.
- Un prix relevé à minuit UTC se serait affiché la veille au Québec : daté à midi.
- Prix unitaire sous le cent affiché « 0,02 $ » : quatre décimales quand il ne tombe pas au cent.

### Limite connue
- Toit à plusieurs ailes : les chevrons cachés sous l'aile voisine sont comptés aussi, donc possiblement en trop.

### Fichiers
Moteur : `catalog_more.dart`, `dimension_check.dart`, `price_list.dart`, `catalog.dart`, `takeoff.dart`, `materials.dart`, `building.dart`, `roof.dart`, `mesh.dart`, `regulation.dart`, `budget.dart`, `csv.dart`, `prices.dart`, `tool/hypotheses.dart`. Application : `repository.dart`, `providers.dart`, `pricing.dart`, `project_export.dart`, `pdf_export.dart`, `purchases_view.dart`, `price_sheet.dart`, `rule_review.dart`, `dimension_sheet.dart`, `settings_page.dart`, `plan_editor_page.dart`, textes. Essais : `catalog_more_test.dart`, `dimension_check_test.dart`, `budget_test.dart`, `materials_test.dart`, `flow_test.dart`, `repository_test.dart`.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| `dart test` (moteur) | 337 réussis |
| `flutter test` (application, données, migrations) | 98 réussis, 1 ignoré |
| Correspondance 2D/3D : rectangle, mur partagé, L, biais, ouverture modifiée | Écart sous 0,001 mm; un écart volontaire de 1 mm est détecté |
| Contrôle visuel | PDF (achats, référentiels), contrôle 2D/3D, vérification de règle, demande de prix, ajout du sous-sol : regardés |
| Contrôle 2D/3D sur un vrai Android ou un iPhone | **Non essayé** |
| Relecture des hypothèses ou des règles par un professionnel | **Non faite** |

### Prochaine action
Essais au ruban (3D) et « Vérifier 2D et 3D » sur le Z Fold; puis phase 9.

## Session du 2026-12-27 (suite) — phase 7
Demande du propriétaire : installer la version des phases 4 à 6, puis continuer avec les phases 7, 8 et 9. 31fe6c5 est installé sur le Z Fold, par-dessus la version précédente.

### Changements
- **Chantier** : quatrième onglet du projet. Étapes proposées d'après les matériaux du plan, à cocher, dater, annoter, retirer ou ajouter; matériaux achetés par étape; part du budget déjà achetée. Reprises dans le PDF.
- **Réunion de deux versions** (`sync.dart`) : chaque appareil compte ses modifications. Une version qui a tout vu remplace l'autre; deux versions qui s'ignorent sont montrées côte à côte et l'utilisateur choisit. Fonctionne avec un simple fichier partagé, à deux appareils ou plus.
- **Sauvegarde complète** : tous les projets dans un fichier, date de la dernière, restauration.
- **Révisions** : miniature, surface, et version nommée à la demande.

### Décisions
- Aucun serveur, compte ni fournisseur : la synchronisation facultative passe par un fichier que l'utilisateur envoie. Une synchronisation automatique demanderait de choisir un service et un budget.
- L'heure des appareils ne sert jamais à trancher un conflit.
- Les résultats de calcul ne sont jamais réunis : ils sont refaits à partir du plan.
- Un projet restauré garde son identité si elle est libre; sinon il s'ajoute comme copie. Rien n'est écrasé.
- Base de données version 2 : une table s'ajoute (`site_tasks`), aucune donnée existante n'est touchée.
- L'ordre des étapes est un aide-mémoire, pas une exigence.

### Tests réellement exécutés
| Vérification | Résultat |
|---|---|
| `flutter analyze` | Aucun problème |
| Moteur | 349 réussis |
| Application, données, migrations | 110 réussis, 1 ignoré |
| Migration 1 vers 2 | Structure conforme; données d'un projet complet identiques avant et après |
| Conflits | Plan modifié des deux côtés, suppression contre modification, fichier retouché, 200 séries d'échanges au hasard entre trois appareils |
| Contrôle visuel | Chantier, réunion, révisions, sauvegarde : regardés |
| Migration et réunion sur de vrais téléphones | **Non essayées** |

## Session du 2026-12-27 (suite) — phase 8
### Changements
- **Idées d'ambiance** (Décor → Idées d'ambiance) : cinq palettes calculées sur l'appareil d'après la surface, les fenêtres et les appareils de chaque pièce. L'essai se voit sur le plan et en 3D sans être enregistré; « Appliquer » fait une seule modification, annulable.
- **Explications** : chaque choix cite le fait mesuré qui l'a guidé. Constats à part : objets qui se chevauchent, pièce sans luminaire.
- **IA externe, au choix de l'utilisateur** : l'application prépare une demande à copier, puis relit la réponse collée. Elle n'envoie rien et ne contient aucune clé.

### Décisions
- Séparation visuel/plan mesuré par construction : une idée ne sait décrire que peinture, plancher et couleurs. `measuredPart` vérifie à chaque application que murs, ouvertures, pièces et objets sont restés identiques.
- La réponse d'une IA est une donnée non fiable : planchers et couleurs connus seulement, le reste est écarté et compté.
- La demande numérote les pièces : leurs noms peuvent être personnels.
- Changer de famille de plancher change la liste de matériaux : c'est dit avant d'appliquer.
- Aucun service d'IA payant n'est branché; l'interface `IdeaSource` permet d'en ajouter un après accord.
- Les seuils « peu de lumière » et « petite pièce » sont des usages de décoration, pas des normes.

### Tests réellement exécutés
Moteur : 7 essais ajoutés. Application : parcours complet (aperçu, abandon, application, annulation, réponse d'IA valide et illisible). Écrans regardés. Aucune IA réelle n'a été interrogée.

## Session du 2026-12-27 (suite) — phase 9
### Changements
- **Accessibilité** : `test/app/qa_test.dart`, douze écrans dans quatre configurations. Sélecteur de vue, onglets, choix des réglages et des étages, noms de pièces corrigés pour les grands textes et les écrans étroits.
- **Performance** : `packages/allure_engine/tool/bench.dart`; ambiances et recherche des objets d'une pièce accélérées.
- **Sécurité** : `test/data/hostile_test.dart` (900 fichiers abîmés), `PrivacyInfo.xcprivacy`, clé de production lue hors de Git.
- **Documents** : `docs/AUDIT-REGLES.md` (produit par le code), `docs/GUIDE.md`, `docs/ESSAIS-APPAREILS.md`; sécurité, performance et rapport d'essais à jour.

### Décisions
- Contraste mesuré par un essai maison : l'outil de Flutter signalait des textes conformes. Un cas volontairement mauvais prouve que l'essai détecte.
- Aucune publication, aucun compte, aucune clé créés.

### Tests réellement exécutés
- `flutter analyze` : aucun problème. Moteur : 357 réussis. Application, données et migrations : 119 réussis, 1 ignoré (exige une vraie puce graphique).
- Captures regardées : écrans à 200 %, 320 points, pliable et tablette.

### Non testé
Appareils réels, lecteurs d'écran, compilation iOS avec la déclaration de confidentialité, signature avec une vraie clé de production, temps de calcul sur téléphone.

### Prochaine étape
Installer sur le téléphone après accord, puis suivre `docs/ESSAIS-APPAREILS.md`.

## Session du 2026-12-27 (suite) — rendu 3D des maisons à étages
### Changements
- **Toits** (`roof.dart`) : le toit du bas s'arrête au volume de l'étage et de tout étage plus haut; les corps d'un même toit ne se traversent plus; un étage du bas aux murs de biais, en partie couvert, reçoit un toit au lieu d'un refus; retour de corniche fermé au coin des pignons.
- **Étages** (`building.dart`) : dessous fermé sous un porte-à-faux, percé aux trémies; dalle neutre si le toit choisi est impossible; garde-corps d'escalier dessiné au-dessus du plancher suivant; vue éclatée où chaque étage garde son plancher.
- **Mode croquis** (`scene3d.dart`, `house_page.dart`) : ordre de peinture corrigé, plafonds en L, bandes sombres et jours entre faces supprimés, sous-sol visible par la trémie.
- **Mode réel** (`mesh.dart`, `real_mesh.dart`, `real_scene.dart`, `tracer.dart`, `real_gpu.dart`) : les faces noyées dans les murs sont dessinées un pixel en retrait; les traits noirs en pointillé aux joints entre étages et entre murs ont disparu.
- **Essais** : `test/app/houses.dart` (14 maisons difficiles), `house_render_test.dart`, `house_real_test.dart`, `packages/allure_engine/test/storeys_test.dart`.

### Décisions
- **Quantités corrigées** : rives, débords et surface de toit ne comptent plus ce qui est dans l'étage ou contre son mur. La liste de matériaux d'une maison à étage en retrait peut donc baisser.
- L'essai du mode croquis lance des rayons et vérifie que la dernière face peinte est bien la plus proche, plutôt que de comparer des images.

### Tests réellement exécutés
- `flutter analyze` : aucun problème. Moteur : 362 réussis. Application, données et migrations : 133 réussis; 15 ignorés sans puce graphique.
- Avec puce graphique logicielle : `gpu_test.dart` et les 14 maisons de `house_real_test.dart` réussis. Images regardées dans les deux modes.

### Erreurs et limites
- Un toit à deux versants bas contre un étage garde une pente qui descend en partie vers son mur : l'eau et le solin ne sont pas étudiés.
- Au premier jet de lumière, avant l'affinage, des murs à l'ombre peuvent paraître noirs.
- **Non testé** sur téléphone; fluidité non mesurée de nouveau.

### Prochaine étape
Installer sur le téléphone après accord, puis `docs/ESSAIS-APPAREILS.md`.

## Session du 2026-12-27 (suite) — fondation et toit selon le mode de construction
### Changements
- **Moteur** : `foundation.dart` (six modes : sous-sol, vide sanitaire, mur antigel et dalle, dalle monolithique, piliers, pieux vissés), `foundation_takeoff.dart` (béton, coffrage, armature, isolant, drain, excavation, remblai, hiver, membrane contre la glace), `shell.dart` (`FoundationSpec`, `RoofFraming`), `carpentry.dart` (fermes), `structure.dart`, `building.dart`, `structure_takeoff.dart`, `takeoff.dart`, `materials.dart`, `site.dart`, `regulation.dart`.
- **Interface** : `foundation_sheet.dart` (cartes dessinées, coupe à l'échelle dont on glisse le terrain, la profondeur et le gel, hiver), feuille « Toit » dans `house_sheets.dart`, maison gardée au-dessus de la feuille ouverte (`house_page.dart`).
- **3D** : terrain à sa vraie hauteur, fondation visible sans le terrain, haut du sous-sol hors de terre, marches devant les portes; armature vue à travers le béton dans la vue Structure.
- **Mode réel** (`real_mesh.dart`) : l'herbe s'arrête exactement au mur de fondation.
- **Essais** : `foundation_test.dart`, `foundation_ui_test.dart`, six maisons de plus dans `houses.dart`, deux feuilles de plus dans `qa_test.dart`.

### Décisions
- Aucune profondeur de gel supposée : elle est demandée, et un avis reste tant qu'elle manque.
- Nouveaux calculs marqués « non certifié ». Dimensions, jours de protection, foisonnement et largeur de membrane : hypothèses modifiables. Sources sur le gel, l'hiver et la glace lues par extraits seulement; aucune règle activée.
- Les champs ajoutés au plan sont facultatifs : un ancien plan s'ouvre sans changement et sans migration.
- Une fondation déjà calculée à la main n'est pas comptée une seconde fois. Sous une dalle, il n'y a plus de solives de plancher; avec des fermes, plus de chevrons ni de solives de plafond.
- Creuser un sous-sol demande une confirmation et ne modifie pas le rez-de-chaussée.

### Tests réellement exécutés
- `flutter analyze` : aucun problème. Moteur : 374 réussis. Application, données et migrations : 143 réussis; ignorés sans puce graphique.
- Avec puce graphique logicielle : les 20 maisons de `house_real_test.dart` et `gpu_test.dart` réussis.
- Volumes refaits à la main pour un vide sanitaire de 10 × 8 m; le béton dessiné en 3D enferme le volume compté pour les modes à murs et à dalle.
- Images regardées : feuilles, croquis, Structure et mode réel.

### Erreurs et limites
- Trouvé et corrigé pendant le travail : liseré gris au pied des murs en mode réel, fentes noires aux coins du sous-sol, marches manquantes au-dessus d'un sous-sol, cadrage qui coupait la fondation.
- Non comptés : semelles intérieures, colonnes, ancrages, noues, dégel du sol, combustible. Terrain supposé plat.
- Dans une pièce sans fenêtre, un mur peut paraître noir au premier jet de lumière.
- **Non testé** sur téléphone. Aucun professionnel n'a relu ces calculs.

### Prochaine étape
Installer sur le Z Fold, puis `docs/ESSAIS-APPAREILS.md`.

## Session du 2026-12-27 (suite) — dossiers pour Google Play et l'App Store
### Changements
- **`store/`** : fiches français et anglais (`textes/fiches.json`), page de confidentialité à compléter, réponses aux formulaires, marche à suivre.
- **Images** : `test/app/store_shots_test.dart` (sept écrans, trois tailles, deux langues, maison fictive), `tool/store/graphics.py` (icône, bannières). Les images ne sont pas dans Git.
- **CI** : paquet `.aab` exigé par Google Play, signé pour les essais seulement.
- **Version** 1.0.0+2; exemption de chiffrement déclarée pour Apple (HTTPS du système seulement).
- **Mode réel** (`real_gpu.dart`) : vu du dehors, l'intérieur caché sous un toit ne compte plus dans l'exposition. La façade au soleil et le toit gardent leur teinte. En entrant dans une pièce, la vue d'avant tient jusqu'à la nouvelle lumière : la pièce n'apparaît plus un instant sans plafond. La barre d'attente ne fait plus redessiner la scène.

### Décisions
- ARCore recueille des identifiants et des diagnostics : à déclarer à Google, même si l'application n'envoie rien.
- Aucun compte créé, aucun paiement, aucune page mise en ligne, rien envoyé aux magasins.

### Tests réellement exécutés
- `flutter analyze` : aucun problème. Moteur : 374 réussis. Application, données et migrations, hors maisons dessinées : 123 réussis, 7 ignorés sans puce graphique, avant le dernier réglage de l'exposition; la CI les refait.
- Fiches : longueurs mesurées, toutes sous les limites. Captures regardées.

### Erreurs et limites
- Clé d'envoi Google Play : **pas créée**.
- Captures faites par le moteur d'essai, pas sur un appareil; celles d'Apple utilisent Roboto au lieu de la police du système.
- À fournir par le propriétaire : éditeur, courriel, adresse de la page de confidentialité, logo plus grand, vérification du nom. Le lien vers la page manque encore dans l'application.

### Prochaine étape
Compléter ces renseignements, créer la clé d'envoi, puis test fermé Google Play.
