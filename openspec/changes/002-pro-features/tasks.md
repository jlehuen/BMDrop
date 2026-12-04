# Tâches — 002 : Fonctionnalités Pro & YouTube Avancé

- [x] Étendre `Bookmark` et `DatabaseManager` (migrations idempotentes `duration_seconds`, `is_broken`, `archived_text`, `archived_at` + indexation FTS5 de `archived_text`)
- [x] Ajouter l'extraction de la durée YouTube dans `MetadataFetcher`, `ArticleArchiver` (mode Lecture hors-ligne) et `LinkHealthChecker` (audit liens morts / YouTube indisponibles)
- [x] Implémenter `LocalAPIServer` (`NWListener` sur `127.0.0.1:48321`) et mettre à jour `browser-extension/` (mini-palette collections/tags dans YouTube + popup Brave)
- [x] Enrichir `BMDropApp` : `QuickLookSheet` (`Espace`, lecteur YouTube + notes horodatées + mode Lecture), Drag & Drop vers la barre latérale, sélection multiple (`⌘`-clic + barre groupée), badges durée/liens morts et vérificateur de liens
- [x] Étendre `BMDropCoreTests`, exécuter `run_tests.sh` (5/5 OK) et recompiler `BMDrop.app`
