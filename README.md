# Allure Construction — Workflow v1.2
**Planifier. Calculer. Construire.**
Application Flutter (Android, iOS) et ses spécifications. L'état réel et les limites sont dans STATUS.md.
Commencer par START.md et CLOUD.md. Le moteur de calcul des quantités est prioritaire; Allure Scan fait partie de la V1. Le logo original est fourni dans assets/branding.

## Développer
Flutter 3.50.4.
```
flutter pub get
flutter analyze
flutter test
(cd packages/allure_engine && dart test)
flutter run
```
Après une modification de `lib/data/database.dart` : `dart run build_runner build`, puis `dart run drift_dev make-migrations`.

Les mesures par caméra sont indicatives et n'ont pas été validées par des essais physiques. Les quantités d'ossature ne sont pas une conception structurale.
Les tracés électriques, de plomberie et de chauffage sont schématiques : aucun calibre, diamètre, circuit ou débit n’est déterminé.

## Documents
- [Guide d'utilisation](docs/GUIDE.md)
- [Essais à faire sur appareils](docs/ESSAIS-APPAREILS.md)
- [Audit des règles](docs/AUDIT-REGLES.md) et [hypothèses des calculs](docs/HYPOTHESES.md)
- [Sécurité et confidentialité](docs/SECURITY-PRIVACY.md)
