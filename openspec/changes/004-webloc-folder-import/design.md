# Architecture & Conception — 004 : Import de dossiers `.webloc`

## Fichiers ajoutés / modifiés
- `Resources/webloc_categories.json` : référentiel déclaratif des catégories thématiques (`name`, `icon`, `colorHex`, `domains`, `keywords`, `tags`), embarqué dans `BMDrop.app/Contents/Resources/` et surchargeable dans `<library>/webloc_categories.json`.
- `Sources/BMDropCore/WeblocScanner.swift` :
  - `ScannedWebloc` : modèle d'un lien extrait (`id`, `url`, `title`, `domain`, `sourceSubfolder`, `filePath`, `fileDate`, `isDuplicate`, `suggestedCategory`, `suggestedTags`, `isSelected`).
  - `WeblocScanner` : parcours récursif d'un ou plusieurs dossiers/fichiers, lecture plist XML/binaire (`PropertyListSerialization`) de la clé `URL` (et `.url` INI fallback), déduplication par URL et videoID YouTube.
- `Sources/BMDropCore/WeblocCategorizer.swift` :
  - `CategoryRuleDefinition` / `CategoryCatalog` : chargement du JSON de catégories (bibliothèque utilisateur -> bundle -> fallback).
  - `WeblocCategorizer` : proposition automatique de catégories par priorité (règles `auto_rules` -> domaines -> mots-clés titre/URL/sous-dossier -> sous-dossier d'origine -> `Divers`).
- `Sources/BMDropCore/LocalLLMCategorizer.swift` :
  - Client HTTP léger pour Ollama (`http://127.0.0.1:11434`), `fetchModels()` via `/api/tags`, `categorize(items:catalog:model:)` via `/api/chat` (`format: "json"`, lots de 35 liens max).
- `Sources/BMDropApp/WeblocImportSheet.swift` :
  - Modale 2 colonnes : catégories proposées sous `Import >` (renommage/fusion, ajout, icône/couleur) + liste des liens (case à cocher, badge doublon, sous-dossier, sélecteur de catégorie) + barre d'affinage facultatif Ollama.
- `Sources/BMDropApp/AppState.swift`, `ContentView.swift`, `BMDropApp.swift`, `build_app.sh` :
  - Support `.fileURL` dans `handleDrop`, menu `⇧⌘I`, import transactionnel sous `Import > <Catégorie>` avec enrichissement asynchrone borné, copie de `webloc_categories.json` dans le bundle.
