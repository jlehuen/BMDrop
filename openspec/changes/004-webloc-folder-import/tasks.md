# Tâches — 004 : Import de dossiers `.webloc`

- [x] Spécifier le cycle OpenSpec `004-webloc-folder-import` et mettre à jour `openspec/specs/bmdrop.md`
- [x] Créer `WeblocScanner.swift` et `WeblocCategorizer.swift` (zéro fichier JSON : basé sur les collections existantes, règles d'auto-tri et sous-dossiers)
- [x] Créer `LocalLLMCategorizer.swift` (Ollama local automatique utilisant les collections existantes + exemples de titres, avec proposition de nouvelles collections si pertinent)
- [x] Intégrer Drag & Drop de dossier (`.fileURL`), menu `⇧⌘I`, `WeblocImportSheet.swift` (badge `Nouvelle`, auto-IA) et commit `Import > <Catégorie>` (vue récursive parent)
- [x] Valider les tests unitaires (`7/7` OK) et réinstaller `/Applications/BMDrop.app`
