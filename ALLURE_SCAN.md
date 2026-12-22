# Allure Scan — spécification v1.1
## Objectif
Mesure AR en direct, relevé guidé de pièce, génération de plan 2D et volume 3D, correction de plans existants. Les résultats sont indicatifs jusqu’à confirmation. Aucune vidéo ordinaire ne garantit une échelle absolue sans référence ou suivi spatial.
## Architecture
Flutter pour UI et domaine; adaptateurs natifs Swift (ARKit, RoomPlan sur appareils LiDAR compatibles) et Kotlin (ARCore, Depth API si disponible), via platform channels. Détecter capacités et permissions à l’exécution; vérifier documentation et versions SDK avant choix. Android: commencer par points et plans guidés; reconstruction automatique des ouvertures est une extension à valider, pas une capacité garantie d’ARCore. Repli manuel sur appareils incompatibles. Aucun envoi de caméra par défaut.
## Parcours
1. Choisir nouvelle pièce ou plan existant; vérifier compatibilité et éclairage.
2. Initialiser suivi spatial; mesurer deux points ou relever coins successifs, hauteur et ouvertures. Afficher qualité du suivi, zones manquantes et instructions de reprise.
3. Fermer polygone, mesurer erreur de fermeture, détecter incohérences, proposer géométrie sans imposer angles droits. Ne pas inventer surfaces cachées. Permettre calibration par mesure de référence.
4. Prévisualiser plan coté et volume; modifier sommets, murs, portes, fenêtres et hauteur. Confirmer individuellement ou en lot après revue.
5. Pour plan existant: aligner par points homologues, proposer différences et impacts sur pièces adjacentes; verrouiller cotes confirmées, signaler conflits; accepter/refuser par changement, annuler/rétablir et conserver révision originale. Ne jamais écraser automatiquement.
6. Recalculer surfaces, périmètres, quantités, emballages et coûts à partir de la géométrie retenue; distinguer brouillon et confirmé; bloquer export présenté comme validé si données critiques manquantes.
## Données
ScanSession, Measurement (valeur SI, source manuelle/AR/LiDAR, date, appareil, qualité du suivi, incertitude si estimée et validée, statut), RoomPolygon, Wall, Opening, PlanRevision, ProposedChange. Identifiants stables; conserver valeur brute et corrigée, provenance et historique. Pas de pourcentage de confiance inventé. Ne pas déduire épaisseur, structure cachée ou conformité du scan.
## Validation
Tests unitaires: polygones L, angles non droits, fermeture, intersections, unités, recalage, conflits, murs partagés, recalcul et annulation. Fixtures simulées clairement identifiées. Tests physiques sur iPhone LiDAR, iPhone ARKit sans LiDAR, Android ARCore avec/sans Depth et appareil incompatible. Comparer à mesures de référence ruban/laser, répéter dans plusieurs conditions (miroirs, murs blancs, faible lumière, mobilier). Documenter erreur absolue, relative, dérive et taux d’échec par appareil; définir seuils après essais, aucune précision garantie. Les émulateurs ne valident pas la précision caméra. Vérification manuelle requise avant coupes, commandes sensibles ou travaux structurels.
## Livraison progressive
3A: contrat de données et fusion de plans avec fixtures; 3B: mesure deux points et coins guidés; 3C: RoomPlan iOS et Android guidé, export vers plan; 3D: corrections et recalcul, essais physiques; 6: visualisation 3D commune. Ne pas bloquer le moteur de calcul sur le matériel AR.
