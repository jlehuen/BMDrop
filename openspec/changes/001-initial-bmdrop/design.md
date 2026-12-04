# Architecture & Conception — 001 : BMDrop

## Structure du dépôt
- `Package.swift` : définition SwiftPM de la bibliothèque partagée `BMDropCore` (modèles, SQLite/FTS5, métadonnées, stockage vignettes, import/export), de l'exécutable `BMDrop` (SwiftUI macOS), et de la suite `BMDropCoreTests`.
- `Sources/BMDropCore/` :
  - `Models.swift` : `Bookmark`, `CollectionItem`, `TagItem`, `BookmarkType`, `SmartFilter`, `ViewMode`, `SortOrder`.
  - `LibraryPaths.swift` : résolution du dossier de bibliothèque configurable (partagé entre app et extension via `UserDefaults` / fichier de configuration `~/.config/bmdrop/library.json`).
  - `DatabaseManager.swift` : moteur SQLite3 pur (C `sqlite3`), migrations, mode WAL, index FTS5, requêtes filtrées, CRUD collections/signets/tags.
  - `MetadataFetcher.swift` : détection YouTube (extraction videoID, oEmbed, téléchargement miniature HD `maxresdefault`/`hqdefault`), parseur OpenGraph/HTML, téléchargement favicon.
  - `ImportExportService.swift` : import/export HTML Netscape Bookmarks (avec attribut `TAGS` Raindrop.io) et JSON complet.
  - `NotificationBridge.swift` : pont `DistributedNotificationCenter` (`fr.lehuen.bmdrop.databaseDidChange`) pour rafraîchir automatiquement l'app lorsqu'un signet est ajouté depuis la Share Extension.
- `Sources/BMDropApp/` :
  - `BMDropApp.swift` : point d'entrée SwiftUI, `WindowGroup`, `MenuBarExtra` (capture rapide presse-papiers), gestion `bmdrop://` et `NSApplicationDelegate`.
  - `AppState.swift` : `@MainActor @Observable` état central réactif, filtrage, enrichissement asynchrone en arrière-plan.
  - `Views/` : `SidebarView.swift`, `BookmarkListView.swift`, `BookmarkCardView.swift`, `BookmarkInspectorView.swift`, `AddBookmarkSheet.swift`, `CollectionEditorSheet.swift`, `SettingsView.swift`, `Theme.swift`.
- `Sources/BMDropShare/` :
  - `ShareViewController.swift` : contrôleur AppKit/SwiftUI pour la Share Extension `.appex` (`com.apple.share-services`), extraction de l'URL partagée (`NSExtensionItem` / `UTType.url` / `UTType.plainText`), UI compacte élégante, écriture directe dans `BMDropCore.DatabaseManager` + déclenchement du téléchargement de vignette et notification à l'app principale.
- `build_app.sh` : compilation `swift build -c release` + compilation de `BMDropShare.appex`, assemblage du bundle `BMDrop.app`, génération d'icône `AppIcon.icns`, signature ad-hoc et enregistrement `pluginkit`.
- `Tests/BMDropCoreTests/` : tests unitaires complets (`swift test`).

## Partage du chemin de bibliothèque entre App et Extension
Les extensions macOS non-sandboxées (ou locales) peuvent lire un pointeur commun déterministe `~/.config/bmdrop/config.json` (fallback `~/Library/Application Support/BMDrop/`). Ainsi, si l'utilisateur déplace sa bibliothèque vers un autre dossier (ex. iCloud Drive), la Share Extension écrit immédiatement dans la bonne base SQLite et le bon dossier `thumbnails/`.
