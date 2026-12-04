# Tâches — 003 : Workflow YouTube Avancé & Auto-tri

- [x] Étendre `Bookmark` (`isWatched`), `SidebarSelection` (`.toWatch`), `SidebarCounts` (`toWatch`) et ajouter `AutoRule` + `AutoRuleField`
- [x] Étendre `DatabaseManager` (migration `is_watched`, table `auto_rules`, CRUD règles, application des règles)
- [x] Créer `YouTubePlaylistImporter.swift` (extraction `playlist_id`, parsing flux XML YouTube / fallback HTML)
- [x] Mettre à jour `/embed/youtube` dans `LocalAPIServer.swift` et `QuickLookSheet.swift` avec `YT.Player` (`getCurrentTime()` sur `⌘T` + `seekTo()` instantané sans reload)
- [x] Intégrer dans `BMDropApp` : filtre *À regarder*, bouton *Vu ✓*, détection/import de playlist YouTube dans l'ajout, et onglet *Règles d'auto-tri* dans les Réglages
- [x] Ajouter les tests unitaires (`6/6` OK), exécuter `run_tests.sh` et recompiler `BMDrop.app`
