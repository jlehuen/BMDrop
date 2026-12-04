# Tâches — 006 Téléchargement vidéo HD simple

- [x] Implémenter `VideoDownloader.swift` dans `BMDropCore` (détection `yt-dlp` / `ffmpeg` avec vérification de version, construction d'arguments, exécution asynchrone, parsing de progression, annulation).
- [x] Ajouter l'état des téléchargements et préférences (`downloadsDirectory`, `defaultDownloadQuality`) dans `AppState.swift`.
- [x] Ajouter les actions de téléchargement dans `BookmarkInspectorView.swift` et `BookmarkCardsAndRows.swift`.
- [x] Ajouter l'onglet *Téléchargements* dans `SettingsView.swift` (dossier, qualité par défaut, statut `yt-dlp` / `ffmpeg`, proposition d'installation/mise à jour).
- [x] Ajouter les tests unitaires dans `BMDropCoreTests.swift` et valider `./run_tests.sh`.
- [x] Recompiler et installer `/Applications/BMDrop.app` via `./build_app.sh --install`.
