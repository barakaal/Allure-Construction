# Revue des hypothèses des calculateurs

Fichier produit par `dart run tool/hypotheses.dart` dans `packages/allure_engine`; ne pas le modifier à la main. Un essai échoue s'il ne correspond plus au code.

**Portée.** Chaque valeur de départ, supposition et limite est affichée à l'utilisateur et modifiable. Cette liste a été relue contre SPEC.md et le code. **Aucun professionnel ne l'a validée.** Les calculs « non certifiés » touchent la structure, les fondations ou les réseaux : ils comptent ce qu'un plan approuvé décrit, sans rien dimensionner.

44 calculateurs, dont 20 non certifiés.

## Planchers

### Revêtement de sol (`floor_covering`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Surface couverte par boîte ou rouleau (facultatif) | aucune | Fiche du fabricant |
| Sous-couche : surface par rouleau (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

### Céramique (`tile`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur réelle du carreau | aucune | Fiche du fabricant |
| Largeur réelle du carreau | aucune | Fiche du fabricant |
| Largeur du joint | 0,125 po | Hypothèse modifiable |
| Épaisseur du carreau (pour le coulis) (facultatif) | aucune | Fiche du fabricant |
| Carreaux par boîte (facultatif) | aucune | Fiche du fabricant |
| Colle : surface par sac (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Calcul par surface; un plan de pose peut exiger davantage de coupes.
- Joints remplis sur toute l’épaisseur du carreau.
- Rendement propre au produit, à lire sur la fiche du fabricant.

### Transitions et seuils (`transitions`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale | aucune | Fiche du fabricant |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.

### Colle de plancher (`adhesive`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Surface couverte par contenant (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Le rendement dépend de la truelle et du support : à lire sur la fiche du fabricant.

## Murs et plafonds

### Gypse (`drywall`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur de feuille | 8 pi | Fiche du fabricant |
| Largeur de feuille | 4 pi | Fiche du fabricant |
| Vis par feuille (facultatif) | aucune | Fiche du fabricant |
| Vis par boîte (facultatif) | aucune | Fiche du fabricant |
| Composé à joints : surface par contenant (facultatif) | aucune | Fiche du fabricant |
| Ruban : surface de gypse par rouleau (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Ouvertures non déduites : les découpes proviennent de feuilles entières.
- Rendement propre au produit, à lire sur la fiche du fabricant.

### Peinture et apprêt (`paint`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Rendement | 350 pi²/gal US | Fiche du fabricant |
| Format du contenant (facultatif) | aucune | Fiche du fabricant |
| Pertes | 0 % | Hypothèse modifiable |

- Rendement de 350 pi²/gal US proposé par défaut : remplacez-le par celui du produit.

### Plafond suspendu (`suspended_ceiling`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Tuiles par boîte (facultatif) | aucune | Fiche du fabricant |
| Longueur d’un té principal | 12 pi | Fiche du fabricant |
| Longueur d’une cornière | 10 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.
- Grille commencée au mur, sans centrage des rives; suspentes et luminaires non comptés.

## Finitions

### Plinthes (`baseboard`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Largeur des cadrages non déduite.

### Cadrages de portes et fenêtres (`casing`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Surplus de coupe par pièce | 2 po | Hypothèse modifiable |
| Longueur commerciale | 8 pi | Fiche du fabricant |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.

### Moulures linéaires (`molding`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

### Portes et fenêtres du plan (`openings`, version 1)

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

## Ossature

### Ossature de mur (`wall_framing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe | 16 po | Hypothèse modifiable |
| Sablières | 2 | Hypothèse modifiable |
| Jambages par côté d’ouverture | 1 | Plan approuvé |
| Plis de linteau | 2 | Plan approuvé |
| Hauteur réelle du linteau (facultatif) | aucune | Plan approuvé |
| Rangées d’entretoises | 0 | Hypothèse modifiable |
| Montants ajoutés par coin ou intersection | 1 | Hypothèse modifiable |
| Longueur commerciale des montants | 8 pi | Fiche du fabricant |
| Longueur commerciale des lisses | 12 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Chaque montant est positionné selon l’entraxe; dimensions réelles, pas nominales.
- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.

### Fourrures (`furring`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe | 16 po | Hypothèse modifiable |
| Longueur commerciale | 8 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.

### Panneaux (OSB, contreplaqué) (`sheathing`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur de panneau | 8 pi | Fiche du fabricant |
| Largeur utile de panneau | 4 pi | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Épaisseur et fixation non déterminées : selon plan ou fabricant.

### Solives et sous-plancher (`floor_framing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe | 16 po | Hypothèse modifiable |
| Longueur commerciale | 16 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Chevrons et charpente du toit (`roof_framing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe | 16 po | Hypothèse modifiable |
| Longueur commerciale | 16 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Escaliers de charpente (`stair_framing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale | 16 pi | Fiche du fabricant |
| Longueur des planches de marche et des poteaux | 8 pi | Fiche du fabricant |
| Clous par marche et par contremarche, à chaque limon | 2 | Hypothèse modifiable |
| Clous au haut de chaque limon | 4 | Hypothèse modifiable |
| Pertes | 10 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Clous de charpente (`nails`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe | 16 po | Hypothèse modifiable |
| Sous-plancher : clous aux bouts de panneau | 150 mm | Hypothèse modifiable |
| Sous-plancher : clous sur les autres solives | 300 mm | Hypothèse modifiable |
| Clous par chevron, deux bouts | 6 | Hypothèse modifiable |
| Pertes | 10 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

## Isolation et membranes

### Isolant (laine ou panneaux) (`insulation`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Part occupée par l’ossature | 0 % | Hypothèse modifiable |
| Surface couverte par paquet (facultatif) | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Résistance thermique et assemblage non vérifiés.

### Membrane, pare-air ou pare-vapeur (`membrane`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Largeur du rouleau | aucune | Fiche du fabricant |
| Longueur du rouleau | aucune | Fiche du fabricant |
| Chevauchement | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Position dans l’assemblage à valider; rubans et scellants non comptés.

### Rubans et scellants (`sealing`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur d’un rouleau de ruban (facultatif) | aucune | Fiche du fabricant |
| Longueur de cordon par cartouche (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Compatibilité du ruban et du scellant avec la membrane : selon le fabricant.

## Béton et granulats

### Dalle de béton (`concrete_slab`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Épaisseur | aucune | Plan approuvé |
| Rendement d’un sac (volume) (facultatif) | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Résistance, armature et préparation du sol selon plan validé.

### Semelle ou mur de béton (`concrete_linear`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur développée | aucune | Plan approuvé |
| Largeur ou épaisseur | aucune | Plan approuvé |
| Hauteur | aucune | Plan approuvé |
| Rendement d’un sac (volume) (facultatif) | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Résistance, armature et préparation du sol selon plan validé.
- Bouts non comptés; étaiement non dimensionné.

### Granulats et remblai (`aggregate`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Foisonnement ou compaction | 0 % | Hypothèse modifiable |
| Masse volumique en vrac (facultatif) | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

### Armature (inventaire) (`rebar`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Nombre de barres | aucune | Plan approuvé |
| Longueur par barre, recouvrements compris | aucune | Plan approuvé |
| Longueur commerciale | aucune | Fiche du fabricant |
| Pertes | 0 % | Hypothèse modifiable |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.

### Sous-sol : semelles, murs et dalle (`foundation`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Épaisseur des murs | aucune | Plan approuvé |
| Largeur de semelle | aucune | Plan approuvé |
| Hauteur de semelle | aucune | Plan approuvé |
| Épaisseur de dalle (facultatif) | aucune | Plan approuvé |
| Épaisseur du lit de granulats (facultatif) | aucune | Plan approuvé |
| Pertes | 5 % | Hypothèse modifiable |

- Ouvertures non déduites; étaiement non dimensionné.
- Contour fermé à angles droits supposé pour la face extérieure.
- Mur enduit sur toute sa hauteur; niveau du sol inconnu.
- Dimensions du béton à lire sur un plan approuvé. Armature, ancrages, semelles intérieures, colonnes et excavation non comptés.
- La dalle est comprise ici : ne l’ajoutez pas aussi avec « Dalle de béton ».

### Fondation dessinée (`foundation_build`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Pertes | 5 % | Hypothèse modifiable |
| Armature : longueur commerciale | 20 pi | Fiche du fabricant |
| Armature : recouvrements et pertes | 15 % | Hypothèse modifiable |
| Isolant rigide : surface d’un panneau (facultatif) | aucune | Fiche du fabricant |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Excavation et remblai (`foundation_earth`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Foisonnement de la terre | 25 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Béton par temps froid (`foundation_winter`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Recouvrement des toiles | 10 % | Hypothèse modifiable |
| Hauteur de l’abri | 8 pi | Hypothèse modifiable |
| Surface d’une couverture ou d’une toile (facultatif) | aucune | Fiche du fabricant |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

## Extérieur

### Toiture (`roofing`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Bardeaux : surface par paquet (facultatif) | aucune | Fiche du fabricant |
| Sous-toiture : surface utile par rouleau (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Pente uniforme supposée; faîtières, noues, solins et ventilation non comptés.

### Revêtement extérieur (`siding`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Surface utile par boîte (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Coins, départs, moulures en J et fixations non comptés.

### Soffites, fascias et gouttières (`eaves`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Descentes, coins et supports non comptés; évacuation non dimensionnée.

### Platelage de terrasse (`decking`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Largeur réelle d’une planche | 5,5 po | Fiche du fabricant |
| Espace entre planches | aucune | Fiche du fabricant |
| Longueur commerciale | 12 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.
- Structure, fondations et garde-corps exclus.

### Escalier (inventaire) (`stairs`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Contremarches au plan | aucune | Plan approuvé |
| Marches au plan | aucune | Plan approuvé |
| Largeur de l’escalier | aucune | Plan approuvé |
| Limons au plan | aucune | Plan approuvé |
| Longueur d’un limon | aucune | Plan approuvé |

### Faîtières, noues et bordures de toit (`roof_edges`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Faîtières : longueur couverte par paquet (facultatif) | aucune | Fiche du fabricant |
| Membrane de noue : longueur du rouleau (facultatif) | aucune | Fiche du fabricant |
| Larmier : longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Solins de murs, évents, protection contre la glace et fixations non comptés.

### Coins et moulures de revêtement (`siding_trim`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Pour un revêtement à clins ou à planches; moulure sous les soffites et fixations non comptées.

### Descentes de gouttière (`downspouts`, version 1)

| Valeur | Départ | Origine attendue |
|---|---|---|
| Descentes au plan | aucune | Plan approuvé |
| Longueur commerciale (facultatif) | aucune | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Évacuation non dimensionnée; supports non comptés.

### Charpente de terrasse (`deck_framing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Entraxe des solives | aucune | Plan approuvé |
| Poutres au plan | aucune | Plan approuvé |
| Plis par poutre | aucune | Plan approuvé |
| Poteaux au plan | aucune | Plan approuvé |
| Longueur d’un poteau | aucune | Plan approuvé |
| Longueur commerciale | 12 pi | Fiche du fabricant |
| Pertes | 5 % | Hypothèse modifiable |

- Achat selon un plan de coupe réel (trait de scie compris); le surplus s’ajoute au nombre de longueurs.
- Sections, portées, assemblages, fondations et garde-corps à lire sur un plan approuvé; non calculés.
- Une pièce plus longue que la longueur commerciale est comptée en morceaux, à joindre sur un appui.

### Toit : glace et hiver (`roof_cold`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Membrane : au-delà de la face intérieure du mur | 300 mm | Hypothèse modifiable |
| Membrane : largeur minimale le long de la pente | 900 mm | Hypothèse modifiable |
| Pertes | 10 % | Hypothèse modifiable |
| Membrane : surface utile par rouleau (facultatif) | aucune | Fiche du fabricant |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

## Inventaires techniques

### Tuyaux, câbles et conduits (`technical_run`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur totale des tracés au plan | aucune | Plan approuvé |
| Longueur par rouleau ou barre (facultatif) | aucune | Fiche du fabricant |
| Appareils ou raccords au plan | 0 | Plan approuvé |
| Pertes | 10 % | Hypothèse modifiable |

- Inventaire seulement : diamètres, calibres, protections et débits ne sont pas dimensionnés.

### Câblage tracé au plan (`net_electrical`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur par rouleau ou barre (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Tuyauterie tracée au plan (`net_plumbing`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur par rouleau ou barre (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

### Conduits et lignes CVC tracés au plan (`net_hvac`, version 1)

**Non certifié.**

| Valeur | Départ | Origine attendue |
|---|---|---|
| Longueur par rouleau ou barre (facultatif) | aucune | Fiche du fabricant |
| Pertes | 10 % | Hypothèse modifiable |

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.

## Objets du plan

### Objets et appareils du plan (`furnishings`, version 1)

- Calculé seulement à partir d’un plan; ses avis s’affichent avec le résultat.
