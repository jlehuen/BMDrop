# Proposition — 004 : Import de dossiers `.webloc` avec pré-classement automatique

## Contexte
Permettre à l'utilisateur de déposer un dossier macOS (ou des fichiers `.webloc`) sur BMDrop afin de scanner récursivement tous les liens `.webloc`, proposer automatiquement des catégories pertinentes et ranger les signets validés dans la hiérarchie `Import > <Catégorie>`.

## Objectifs
1. **Scan récursif `.webloc`** : prise en charge du Drag & Drop de dossiers / fichiers `.webloc` (et commande menu `⇧⌘I`), lecture seule des plists XML et binaires macOS, détection des doublons existants.
2. **Pré-classement local instantané** : moteur piloté par un fichier JSON éditable (`Resources/webloc_categories.json`, séparation stricte données/code), combiné aux règles d'auto-tri existantes et aux noms de sous-dossiers d'origine.
3. **Option facultative LLM local (Ollama)** : auto-détection d'Ollama sur `http://127.0.0.1:11434`, sélection du modèle local installé et affinage des catégories et tags en 1 clic dans la fenêtre d'import.
4. **Validation interactive (`WeblocImportSheet`)** : prévisualisation groupée par catégorie proposée sous `Import > <Catégorie>`, renommage/fusion de catégories, réaffectation individuelle et sélection sélective avant écriture dans SQLite et enrichissement asynchrone des miniatures.
