# Réponses proposées aux formulaires

À relire par le propriétaire avant l'envoi : il en est responsable. Les questions des magasins peuvent changer.

## Google Play
| Question | Réponse proposée | Pourquoi |
|---|---|---|
| Application ou jeu | Application | |
| Gratuite ou payante | **À décider** | Une application publiée gratuite ne peut pas devenir payante ensuite |
| Catégorie | Maison et intérieur | |
| Accès à l'application | Tout est accessible sans compte | Aucun compte |
| Publicités | Non | |
| Public cible | 18 ans et plus | Outil de construction; évite les règles pour enfants |
| Actualités, santé, finance, gouvernement | Non | |
| Identifiant publicitaire | Non | Permission absente du manifeste du projet; revérifier le manifeste final dans la Console |
| Classement du contenu | Utilitaire; aucune violence, sexualité, jeu d'argent, échange entre utilisateurs | |

### Sécurité des données
Le code de l'application n'envoie rien. **La réponse n'est pourtant pas « aucune donnée »** : la mesure par caméra se sert d'ARCore, et Google demande de déclarer ce que recueille une bibliothèque.

| Donnée | Recueillie | Obligatoire ou facultative | But |
|---|---|---|---|
| Identifiants de l'utilisateur | Oui, par ARCore | Facultative : seulement pour la mesure par caméra | Analyse |
| Identifiants de l'appareil | Oui, par ARCore | Facultative | Analyse |
| Diagnostics et performance | Oui, par ARCore | Facultative | Analyse |
| Interactions avec l'application | Oui, par ARCore | Facultative | Analyse |
| Position précise, vidéo | Non | — | Ni API géospatiale, ni ancres infonuagiques |
| Photos, fichiers, nom, courriel | Non | — | |

Source : <https://developers.google.com/ar/develop/play-safety-label>, lue par extraits. **Relire la page au moment de remplir**, y compris pour le partage et le chiffrement en transit. Les pages web ouvertes à la demande sont de la navigation ordinaire.

## Apple
| Question | Réponse proposée | Pourquoi |
|---|---|---|
| Catégories | Productivité; Style de vie | |
| Confidentialité | Aucune donnée recueillie | ARKit et RoomPlan travaillent sur l'appareil; ARCore n'est pas dans la version iPhone |
| Chiffrement | Exempté | Seulement le HTTPS du système; déjà inscrit dans `Info.plist` |
| Classement par âge | Aucune des catégories sensibles. Accès web : pages de référence et recherche de prix ouvertes dans l'application | À déclarer si la question porte sur l'accès web |
| Droits sur le contenu | Aucun contenu de tiers intégré; liens vers des sites publics | |
| Connexion pour l'examen | Aucune | Aucun compte |

### Note pour l'examen (anglais)
> No account is needed. Create a project, add a level, then draw a room with the Room tool. "See the house in 3D" opens the 3D view. Camera measuring is optional and needs a physical device; room scanning needs LiDAR. All quantities are estimates and the app says so.
