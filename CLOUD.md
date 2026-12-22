# Démarrage dans le cloud
1. Extraire le ZIP. Déposer les fichiers dans un dépôt Git privé neuf ou les intégrer sans écraser le travail existant. AGENTS.md et CLAUDE.md doivent être à la racine; conserver assets/branding.
2. Connecter le dépôt à l'outil de développement cloud choisi, selon ses options disponibles. Ne pas communiquer de secrets. Si l'outil ne permet pas d'importer le ZIP directement, importer ses fichiers dans le dépôt via Git ou l'interface web.
3. Lire START.md et lancer le prompt. Inspecter flutter --version, dart --version, flutter doctor -v, git status. Installer les dépendances seulement si autorisé; documenter les limites réseau et SDK.
4. Créer une branche de travail, commits cohérents, exécuter flutter analyze et flutter test. Utiliser une CI Linux pour Dart/Flutter et Android si SDK disponible; compilation iOS sur macOS avec Xcode. Ne pas déclarer un build non exécuté réussi.
5. Utiliser des fixtures AR synthétiques identifiées pour tester les contrats et la géométrie en cloud. Tester ensuite sur téléphones physiques compatibles; caméra, LiDAR et précision ne sont pas validables en cloud seul.
6. Mettre STATUS.md à jour à chaque session; pousser la branche selon autorisation et conserver les résultats des tests. Ne pas publier sur les stores, activer des services payants ni exposer de données de chantier sans accord.
