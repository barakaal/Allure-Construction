# Rapport d'essais 3D — 2026-12-26

## Outils
| Essai | Résultat |
|---|---|
| Module `bpy` 5.2.6, Cycles sur processeur | fonctionne |
| MCP for Blender avec Blender 4.5.17 | connexion, création d'objet, matière, lumière, caméra et rendu acceptés; écoute sur `127.0.0.1` seulement; script système refusé par le mode sécurisé |
| Même essai, aspect de la matière | **Non prouvé** : l'objet était caché par le cube de départ dans l'image; l'essai n'a pas été refait |
| Contrôles des skills Blender (`qa_check`, `scene_audit`) | fonctionnent; restent signalés des contacts sans effet visible (coins de coussins, tapis et filets) |

## Rendus (1280 × 800, 96 échantillons, processeur à 4 cœurs)
| Image | Temps | Inspection |
|---|---|---|
| `renders/jour_blanc_chene_salon.jpg` | 248 s | regardée |
| `renders/nuit_blanc_chene_salon.jpg` | 417 s | regardée |
| `renders/jour_sauge_chene_salon.jpg` | 355 s | regardée |
| `renders/jour_nuit_chene_salon.jpg` | 374 s | regardée |
| `renders/jour_blanc_noyer_salon.jpg` | 598 s | regardée |
| `renders/jour_blanc_gres_salon.jpg` | 639 s | regardée |
| `renders/jour_nuit_gres_detail.jpg` | 454 s | regardée |

D'autres calculs tournaient en même temps : ces temps sont des maximums. Les deux derniers sont déduits de l’heure des fichiers, à quelques secondes près. Ces images précèdent les corrections marquées * plus bas, de quelques millimètres.

## Mode réel de l'application
Pièces du plan de démonstration, dessinées par `flutter_gpu` sur une puce simulée (`renders/application_mode_reel.jpg`, regardée). Une puce simulée montre l'image, pas la vitesse.

| Anomalie | Cause | Correction |
|---|---|---|
| Objets en blocs | volumes simples du catalogue | 43 objets sculptés : coussins, pièces tournées, tubes, feuilles |
| Bandes bleues et taches claires dans les coins | un point caché dans le mur et un point visible partageaient la même mesure de lumière | mesures séparées par pièce et ramenées du bon côté du mur |
| Taches au ras du plafond | triangles sans épaisseur là où deux murs s'alignent | écartés |
| Pointillés clairs sur les murs | jonctions de triangles mal raccordées | un seul découpage par mur |
| Grain et marbrures | tirages au hasard rebond par rebond | relecture d'une lumière déjà lissée |
| Abat-jour ternes le soir | tissu opaque | matière qui laisse passer la lumière de la lampe |

Essais : `packages/allure_engine/test/real_models_test.dart` vérifie les dimensions de chaque objet sculpté et qu'aucune mesure visible du haut des murs ou du plafond ne tombe dans un mur.

Défauts restants : quelques points isolés d'un pixel aux arêtes; légères marbrures derrière un canapé.

### Sur le Z Fold
Application installée et ouverte; captures regardées (visite et vue d'en haut). Fluidité : `PERFORMANCE-BUDGET.md`. Défaut trouvé ainsi : la visite commençait à l'intérieur d'une armoire murale. Elle part maintenant d'une place libre, et les meubles à hauteur d'yeux arrêtent la marche (`test/app/walk_test.dart`).

## Visionneuse
Lumière finale cuite en 3298 s (2048 px, 128 échantillons). 12 contrôles automatiques sur 12 réussis dans Chromium, en 1000 × 640 et en 400 × 860 (`tool/studio/web/check.mjs`). Captures regardées. Safari, iPhone et téléphone réel : **Non testé**.

Défauts restants : taches de lumière sur les formes courbes (abat-jour, globe, accoudoirs, pieds de table) et sur le cadre de la porte, dues au découpage de la carte de lumière.

## Anomalies corrigées
| Anomalie | Correction |
|---|---|
| Scène trop sombre | exposition, ciel et soleil |
| Trait de lumière autour de la porte | palier fermé derrière |
| Arbres à facettes | houppiers en petites feuilles |
| Plantes dégarnies | les feuilles se tournent vers la pièce |
| Nuit orange, puis rose | ampoules à 2700 K, blancs réglés par mesure du mur |
| Vert sauge trop foncé | contraste de base |
| Lames de plancher très courtes | longueur minimale d'environ 0,9 m |
| Passepoils repliés, livres qui se touchent, fil dans la patère, pieds de table enfoncés * | géométrie corrigée |
| Lumière cuite bruitée, liserés noirs, rideaux tachetés, abat-jour verdâtres | débruitage, remplissage des vides, dépliage d'un tenant, écrêtage sans changement de teinte; en partie seulement, voir Visionneuse |
| Quatre murs peints ensemble par erreur | noms de matières conservés à la compression |

Défaut restant : pelouse trop bleutée dans les vues de jour.

## Escalier de charpente
Trois formes dessinées sous trois angles (`renders/escalier_structurel.jpg`, regardées) : droit, quart tournant, demi-tour. `packages/allure_engine/test/stair_framing_test.dart` vérifie que chaque pièce est un volume fermé, qu'elle reste dans l'emprise de l'escalier (nez de marche à part), une longueur de limon calculée à la main et les quantités de la liste. Résistance, portée et conformité : **non calculées**.

## Portes et fenêtres ouvrantes
`packages/allure_engine/test/leaves_test.dart` : pour chaque modèle, les vantaux fermés ne bougent pas, ouverts ils ne se déforment pas et dégagent la baie. `test/app/freehand_test.dart` : ouvrir, fermer, puis traverser une porte en marchant, sans modifier le plan. `test/app/gpu_test.dart` : la puce graphique (simulée) déplace le vantail sans refaire la scène.

## Correspondance 2D/3D
`packages/allure_engine/test/dimension_check_test.dart` relit les cotes sur les faces 3D, sans reprendre les valeurs qui les ont construites : longueur, hauteur, épaisseur et surface percée des murs, planchers, position et taille des ouvertures, hauteur de l'ossature et absence de bois dans une ouverture. Écart admis : 0,001 mm. Un déplacement volontaire de 1 mm et un mur manquant sont détectés. Le mode réel et les objets décoratifs ne sont pas couverts par ce contrôle. Sur téléphone : **Non testé**.

## Assurance qualité, phase 9
`test/app/qa_test.dart` ouvre douze écrans dans quatre configurations : petit téléphone avec texte à 200 %, écran de 320 points en anglais, pliable ouvert en sombre, tablette couchée en métrique. Contrôles : aucun débordement, cibles d'au moins 48 points, commandes nommées, contraste d'au moins 4,5 (3 pour les grands textes). Captures regardées pour les cas extrêmes.

La mesure de contraste fournie avec Flutter lit les bords fondus des lettres fines et signalait des textes conformes. L'essai compare plutôt la couleur déclarée au fond réel; un texte volontairement trop pâle est bien détecté.

| Anomalie | Correction |
|---|---|
| Sélecteur 2D/3D réduit à 32 points de haut avec un grand texte | il défile au lieu de rapetisser |
| Noms d'onglets coupés sur un écran étroit | les onglets défilent |
| Mots coupés dans les choix des réglages et des étages | les choix s'empilent |
| Noms de pièces coupés et cotes superposées sur le plan | le nom rapetisse, les cotes attendent la sélection |

Lecteur d'écran réel (TalkBack, VoiceOver) : **Non testé**. Voir `ESSAIS-APPAREILS.md`.

## Maisons à étages
Quatorze maisons (`test/app/houses.dart`) : trois étages, étage en retrait, porte-à-faux, étage décalé, plan en L, sous-sol, plafonds inégaux, murs de biais, deux corps, croix. Mode croquis : contrôle par rayons, 14 réussis. Mode réel, puce graphique logicielle : 14 réussis, images regardées; cinq maisons regardées aussi en lumière complète.

| Anomalie | Correction |
|---|---|
| Toit du bas visible dans l'étage, débords qui le traversent | toit coupé au volume de l'étage |
| Dessous d'un étage en porte-à-faux absent en visite | dessous fermé, percé aux trémies |
| Haut d'escalier et garde-corps cachés par l'étage | dessinés avec l'étage du dessus |
| Bandes de plancher flottantes en vue éclatée | chaque étage garde la sienne |
| Traits noirs en pointillé aux joints, mode réel | faces noyées reculées d'un pixel |
| Coin de pignon ouvert sous le débord | retour de corniche |

Vrai téléphone : **Non testé**.

## Fondation et toit
Six maisons de plus (cinq modes de fondation et un sous-sol en L). Mode croquis : contrôle par rayons, 20 maisons réussies. Mode réel, puce graphique logicielle : 20 réussies. Images de trois fondations regardées en mode réel; six modes et trois formes de fermes regardés en croquis ou en vue Structure.

| Anomalie | Correction |
|---|---|
| Bande sans herbe d'environ 30 cm autour de la maison, mode réel | terrain découpé sur le contour des murs |
| Traits noirs aux coins du sous-sol, mode réel | murs du sous-sol dessinés sans faces cachées |
| Herbe visible derrière les fenêtres du sous-sol | fond sombre |
| Marches cachées ou peintes derrière le mur du sous-sol | dessinées seulement avec le terrain |
| Fondation cachée par la feuille de réglage | maison recadrée au-dessus |

Vrai téléphone : **Non testé**.
