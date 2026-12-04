# Tâches — 001 : BMDrop V1

- [x] Initialiser `openspec/` (`config.yaml`, `specs/bmdrop.md`, `changes/001-initial-bmdrop/`)
- [x] Créer `Package.swift` et `BMDropCore` (modèles, `LibraryPaths`, `DatabaseManager` SQLite/WAL/FTS5, `NotificationBridge`)
- [x] Implémenter `MetadataFetcher` (YouTube oEmbed + miniatures locales + OpenGraph + favicons) et `ImportExportService` (HTML/JSON)
- [x] Concevoir l'interface SwiftUI `BMDropApp` (3 panneaux, vues Grille/Liste/Compacte, inspecteur, ajout rapide, collections, réglages, barre de menus)
- [x] Implémenter la Share Extension native `BMDropShare.appex` et le script `build_app.sh` (avec icône `.icns` et enregistrement `pluginkit`)
- [x] Écrire et exécuter les tests unitaires `BMDropCoreTests` (`run_tests.sh` : 4/4 OK) et valider le bundle `BMDrop.app`
