# Sécurité et confidentialité — revue du 2026-12-27

Revue interne du code, pas un audit par un tiers.

## Données
| Donnée | Où elle va |
|---|---|
| Projets, plans, relevés, prix, journal d'essais | Base SQLite dans l'espace privé de l'application |
| Image de la caméra | Traitée sur l'appareil par ARCore, ARKit ou RoomPlan. L'application ne l'enregistre pas et ne la transmet pas à Flutter : seules des coordonnées sortent de l'écran natif |
| Recherche de prix | À la demande : le nom de l'article et la ville choisie partent dans une recherche Google |
| Références | À la demande : le site consulté voit une visite ordinaire. Témoins, cache et stockage sont effacés à la fermeture |
| Fichiers partagés | Où l'utilisateur les envoie; ils contiennent le nom et les notes du projet |

Aucun compte, aucune publicité, aucune mesure d'audience, aucun serveur du projet.

## Constats et corrections
| Constat | Gravité | Correction |
|---|---|---|
| Un fichier de sauvegarde contenant `1e2000000` bloquait l'application plus de deux minutes | Moyenne | Longueur et exposant bornés dans `decodeRational`; essais ajoutés |
| Un fichier choisi était chargé en mémoire quelle que soit sa taille | Faible | Refus au-delà de 64 Mo, avant lecture |
| Android pouvait copier toutes les données de l'application, traces web comprises, dans le compte Google, même sans chiffrement | Moyenne | Seule la base est sauvegardée, et vers le compte seulement si elle est chiffrée par le verrouillage de l'appareil; le transfert direct vers un nouveau téléphone reste possible |
| Témoins et cache des références conservés | Faible | Effacés à la fermeture de la page |
| Trafic non chiffré permis sur les anciens Android | Faible | `usesCleartextTraffic="false"` |
| Actions GitHub désignées par une étiquette déplaçable; jeton gardé dans le dossier de la CI | Faible | Empreintes figées; `persist-credentials: false` |
| Avis ARCore absent | Exigence de Google | Avis sur l'accueil et dans les réglages |

## Vérifié sans anomalie
- Recherche de secrets par motifs dans tout l'historique Git : aucun trouvé.
- Permissions Android : caméra et Internet seulement. Écran de mesure non exporté.
- Pages web : adresses `https` seulement dans l'application; demandes de caméra, micro et position refusées.
- Restauration : contenu validé en entier avant écriture, dans un nouveau projet; formules neutralisées dans les CSV.
- Dépendances : `npm audit` sans vulnérabilité; `pub` ne signale aucun avis. La base d'avis de GitHub n'était pas joignable.

## Reste avant publication
- Clé de signature de production, gardée hors de Git; l'APK d'essai est signé avec une clé de débogage.
- Réduction du code (R8), à essayer avec ARCore sur appareil.
- Déclaration de confidentialité d'Apple (`PrivacyInfo.xcprivacy`) et formulaires des deux magasins.
- Page publique de confidentialité et adresse de contact, à fournir par le propriétaire.
- Base non chiffrée par l'application elle-même : elle dépend du chiffrement et du verrouillage du téléphone.
