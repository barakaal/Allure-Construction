# Publier Allure Construction

Rien n'est envoyé aux magasins par ce dépôt. Chaque envoi se fait par le propriétaire, ou avec son accord.

## Avant tout
- [ ] Vérifier le nom « Allure Construction » (Registraire des entreprises, marques de commerce).
- [ ] Remplacer `[DATE]`, `[NOM DE L’ÉDITEUR]` et `[COURRIEL DE CONTACT]` dans `confidentialite.html`, puis mettre la page en ligne. Son adresse est exigée par les deux magasins.
- [ ] Ajouter dans l'application un lien vers cette page (réglages → Confidentialité). Apple l'exige.
- [ ] Confirmer l'identifiant `ca.allureconstruction.allure_construction` : définitif après le premier envoi.
- [ ] Logo d'au moins 1024 × 1024. L'original fait 228 × 228 : les icônes agrandies sont un peu floues.

## Google Play
1. Créer le compte Play Console et faire vérifier l'identité.
2. Créer l'application, puis remplir la fiche avec `textes/fiches.json` et les images.
3. Remplir les formulaires avec `FORMULAIRES.md`.
4. Prendre `allure-construction-aab` dans la dernière exécution réussie de la CI. Ce fichier porte une signature d'essai : la retirer, puis signer avec la clé d'envoi.

   ```
   zip -d app-release.aab 'META-INF/*'
   jarsigner -keystore CLE.jks -signedjar allure-1.0.0.aab app-release.aab allure-upload
   jarsigner -verify allure-1.0.0.aab
   ```
5. Accepter la signature par Google Play (Play App Signing) : une clé d'envoi perdue peut alors être remplacée.
6. Test interne, puis **test fermé : 12 personnes pendant 14 jours de suite** pour un compte personnel récent. Ensuite, demander l'accès à la production.

La clé et son mot de passe ne vont **jamais** dans Git. En garder une copie hors de l'ordinateur.

Le téléphone d'essai porte une autre signature : sauvegarder les projets, désinstaller, installer depuis Google Play, puis restaurer.

## Apple
1. S'inscrire à l'Apple Developer Program (99 $ US par an).
2. Lancer l'application sur un vrai iPhone : **jamais fait**. Les essais sont dans `docs/ESSAIS-APPAREILS.md`.
3. Dans Xcode, choisir l'équipe, puis archiver et envoyer à TestFlight. Il faut plus d'espace disque que les 3 Go libres du Mac utilisé.
4. Refaire les captures sur un iPhone et un iPad : celles d'ici viennent du moteur d'essai, avec une autre police que celle d'Apple.

## Avant la sortie publique
- [ ] Essais de `docs/ESSAIS-APPAREILS.md`, dont le scan comparé au ruban.
- [ ] Relecture de `docs/HYPOTHESES.md` et de `docs/AUDIT-REGLES.md` par une personne compétente.

## Refaire les images
```
ALLURE_STORE=dossier flutter test --enable-impeller --enable-flutter-gpu test/app/store_shots_test.dart
python3 tool/store/graphics.py dossier
```
