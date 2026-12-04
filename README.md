<p align="center">
  <img src="docs/icon.png" width="128" alt="Icône de BMDrop">
</p>

<h1 align="center">BMDrop</h1>

<p align="center">
  Gestionnaire de signets natif pour macOS, 100&nbsp;% local, pensé pour les vidéos YouTube et les articles.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-0A84FF">
  <img alt="SQLite FTS5" src="https://img.shields.io/badge/stockage-SQLite%20%2B%20FTS5-003B57?logo=sqlite&logoColor=white">
  <a href="LICENSE"><img alt="Licence GPL v3" src="https://img.shields.io/badge/licence-GPL%20v3-blue"></a>
</p>

<p align="center">
  <img src="docs/screenshot_1.png" alt="Fenêtre principale de BMDrop" width="900">
</p>

<br>

## Pourquoi BMDrop ?

BMDrop est un gestionnaire de signets natif et entièrement local :

- vos signets restent sur votre Mac, dans une base SQLite que vous pouvez sauvegarder et lire avec n'importe quel outil ;
- aucun compte, aucun serveur, aucune télémétrie ;
- la capture se fait là où vous êtes : navigateur, page YouTube, menu *Partager* de macOS ou barre de menus ;
- les vidéos YouTube sont traitées comme des contenus à part entière : durée, statut « vu », lecteur intégré et notes horodatées.

## Fonctionnalités

### Capture

- Nouveau signet (⌘N), avec l'URL du presse-papiers proposée automatiquement.
- Glisser-déposer d'une URL, d'un fichier `.webloc` ou d'un dossier sur la fenêtre.
- Extension Brave / Chrome : popup sur tout site, bouton **BMDrop** sous les vidéos YouTube et dans leur fenêtre *Partager*.
- Extension *Partager* de macOS (Safari, applications web YouTube du Dock, Notes…).
- Icône dans la barre de menus pour un ajout rapide.
- Playlists YouTube : coller l'URL d'une playlist importe toutes ses vidéos dans une collection à son nom.
- Pas de doublon : un lien déjà présent met à jour la fiche existante (titre, collection, tags, note).

### Import

- **Depuis un navigateur, sans export préalable** : Safari, Chrome, Brave, Edge, Vivaldi, Chromium, Opera et Firefox, profil par profil.
  - Les dossiers de favoris deviennent des collections, sous une collection au nom du navigateur.
  - Titres et dates d'ajout sont conservés.
- Fichier HTML au format Netscape (exports de navigateurs) ou sauvegarde JSON de BMDrop.
- Dossier de fichiers `.webloc` : analyse récursive, détection des doublons, proposition de catégories, rangement dans la collection épinglée **Importés**.
- Après chaque import, vignettes et métadonnées sont récupérées en arrière-plan.

### Organisation

- Sections : Tous les signets, Non triés, Favoris, À regarder, Importés, Corbeille.
- Filtres : Vidéos, Chaînes (pages de chaîne YouTube), Articles, Images, Liens morts.
- Collections imbriquées, avec couleur et icône (environ 150 symboles classés par thèmes) ; réorganisation par glisser-déposer.
- Tags ajoutés uniquement par vous, triés par ordre alphabétique français ; liste repliable.
- Sélection multiple (⌘-clic, ⇧-clic) et glisser-déposer vers une collection, un tag, Favoris, À regarder ou la Corbeille.
- Évaluation de **0 à 5 étoiles** depuis le panneau de détail ou le menu contextuel (simple ou multi-sélection).
- Trois vues (grille, liste détaillée, compacte) avec durée des vidéos et tri par date, note (*Mieux notés*), durée, titre ou domaine.

### Lecture, notes et téléchargement

- Aperçu en fenêtre modale (Espace ou double-clic), déplaçable et redimensionnable.
- Lecteur YouTube au format de la vidéo (16:9, ou 9:16 pour les Shorts).
- Notes horodatées : ⌘T insère l'instant courant ; les pastilles `[MM:SS]` replacent la lecture.
- **Téléchargement vidéo HD** via un dialogue dédié (*HD 1080p MP4*, *Qualité maximale 2K/4K/8K* ou *Audio seul M4A*) avec progression en direct, annulation et révélation dans le Finder. BMDrop vérifie `yt-dlp` et `ffmpeg` et propose de les installer ou mettre à jour en un clic.
- Mode Lecture pour les articles, à partir d'une archive hors ligne du texte.

### Recherche et entretien

- Recherche plein texte instantanée (SQLite FTS5, insensible aux accents) dans les titres, URL, chaînes, tags, notes et articles archivés.
- Détection des liens morts et des vidéos indisponibles.
- Corbeille avec restauration ; export JSON et HTML.

### Aide

- Manuel illustré intégré : *Aide > Manuel de BMDrop* (⌘?).

## Prérequis

- macOS 14 Sonoma ou plus récent.
- Xcode 16+ ou les Command Line Tools avec Swift 6 (pour compiler).
- Facultatif : [Ollama](https://ollama.com) pour le pré-classement des imports `.webloc`.
- Facultatif : `yt-dlp` et `ffmpeg` pour le téléchargement vidéo HD (détectés et installables directement depuis BMDrop).

## Installation

```bash
git clone https://github.com/jlehuen/BMDrop.git
cd BMDrop
./build_app.sh --install   # compile BMDrop.app et BMDropShare.appex, puis installe dans /Applications
open /Applications/BMDrop.app
```

L'application est signée localement (signature ad hoc). Au premier lancement, macOS peut demander une confirmation : clic droit sur l'application, puis **Ouvrir**.

### Extension Brave / Chrome

Au lancement, BMDrop vérifie si son extension est installée dans Brave, Chrome, Edge, Vivaldi, Chromium et Opera. Si ce n'est pas le cas, il propose une installation guidée, aussi accessible par **Fichier > Installer l'extension navigateur…**. BMDrop :

- copie l'extension dans `~/Library/Application Support/BMDrop/browser-extension/` ;
- copie ce chemin dans le presse-papiers ;
- ouvre la page des extensions du navigateur.

Il reste à :

1. activer le **Mode développeur** ;
2. cliquer sur **Charger l'extension non empaquetée** ;
3. coller le chemin (⇧⌘G puis ⌘V).

Les navigateurs n'autorisent pas une application à installer seule une extension non publiée. Quand une nouvelle version de BMDrop embarque une extension modifiée, le dossier est mis à jour automatiquement : il suffit de cliquer sur **Recharger** dans la page des extensions.

### Menu « Partager » de macOS

Si BMDrop n'apparaît pas dans *Partager*, allez dans **Réglages Système > Général > Ouverture et extensions > Partage**, puis cochez **BMDrop**.

### Import depuis Safari

macOS protège les signets de Safari. Pour les importer, autorisez BMDrop dans **Réglages Système > Confidentialité et sécurité > Accès complet au disque**. Comme l'application est signée localement, cette autorisation peut devoir être renouvelée après une recompilation.

## Prise en main

1. Importez vos favoris existants : **Fichier > Importer depuis un navigateur…** (⇧⌘B).
2. Créez quelques collections avec le bouton **+** de la section *Collections*.
3. Rangez vos signets en les glissant sur une collection, ou depuis le panneau de détail (⌥⌘I).
4. Installez l'extension pour enregistrer une page ou une vidéo en un clic.
5. Ouvrez un signet avec Espace ou un double-clic ; pour une vidéo, prenez des notes horodatées avec ⌘T.

## Raccourcis clavier

| Action | Raccourci |
|---|---|
| Nouveau signet | ⌘N |
| Nouvelle collection | ⇧⌘N |
| Importer depuis un navigateur | ⇧⌘B |
| Importer un dossier `.webloc` | ⇧⌘I |
| Aperçu du signet (ou double-clic) | Espace |
| Horodatage dans la note (aperçu YouTube) | ⌘T |
| Afficher / masquer le panneau de détail | ⌥⌘I |
| Afficher / masquer la barre latérale | ⌃⌘S |
| Naviguer dans la barre latérale | ↑ ↓ ← → |
| Manuel | ⌘? |

## Classement automatique par IA

BMDrop intègre une fenêtre d'importation dédiée aux dossiers de raccourcis `.webloc` (et `.url`), déclenchée par glisser-déposer ou par **Fichier > Importer un dossier `.webloc`…** (⇧⌘I). Elle s'appuie sur un modèle de langage local via [Ollama](https://ollama.com) pour pré-classer des dizaines ou des centaines de liens sans rien envoyer sur Internet.

<p align="center">
  <img src="docs/screenshot_2.png" alt="Fenêtre d'importation de dossier .webloc avec pré-classement et déduction de catégories par IA locale" width="800">
</p>

Ce qui distingue ce pré-classement :

- **Respect de votre organisation existante** : BMDrop transmet au modèle l'arborescence de vos collections (avec des exemples de titres) afin qu'il range en priorité les liens dans vos catégories actuelles.
- **Déduction automatique de nouvelles catégories** : lorsque des liens ne correspondent à aucune de vos collections, l'IA propose de nouvelles catégories thématiques, affichées en pastilles en haut de la fenêtre et marquées d'un badge *Nouvelle* dans la colonne de gauche.
- **Contrôle complet avant import** : vous choisissez le modèle Ollama (par exemple `qwen2.5:7b`), filtrez par catégorie, cochez ou décochez les liens (avec détection des doublons), renommez, fusionnez ou créez vos propres catégories, et pouvez inspecter le prompt envoyé ainsi que la réponse JSON brute via le bouton **Prompt**.
- **Sas de rangement sans risque** : l'import place les liens dans des sous-collections sous **Importés**, sans modifier vos collections existantes tant que vous ne les avez pas validées ou déplacées.

## Intégrations

### Schéma d'URL `bmdrop://`

N'importe quel outil (raccourci, script, application) peut ajouter un signet :

```
bmdrop://add?url=<url>&title=<titre>&collection=<id>&tags=<a,b>&note=<note>
```

Seul `url` est obligatoire. Les valeurs sont encodées comme dans une URL. Une espace peut s'écrire `%20` ou `+` ; un « + » littéral s'écrit `%2B`.

```bash
open "bmdrop://add?url=https%3A%2F%2Fswift.org&title=Swift&tags=dev,swift"
```

### Micro-API locale

Quand l'application est ouverte, elle répond sur `http://127.0.0.1:48321`. Elle n'écoute que sur l'interface locale : aucune autre machine ne peut s'y connecter.

| Méthode | Chemin | Rôle |
|---|---|---|
| `GET` | `/api/meta` | Arborescence ordonnée des collections existantes (`id`, `name`, `colorHex`, `parentId`, `depth`, hors *Importés*) et tags |
| `POST` | `/api/bookmarks` | Crée ou met à jour un signet (corps JSON) |
| `GET` | `/embed/youtube?v=<id>` | Page du lecteur YouTube utilisée par l'aperçu |

```bash
curl -s http://127.0.0.1:48321/api/meta

curl -s -X POST http://127.0.0.1:48321/api/bookmarks \
  -H "Content-Type: application/json" \
  -d '{"url":"https://swift.org","title":"Swift","tags":["dev"],"note":"À lire"}'
```

Le corps accepte `url` (obligatoire), `title`, `collectionId`, `tags` (tableau) et `note`.

## Données et sauvegarde

Par défaut, tout est stocké dans `~/Library/Application Support/BMDrop/` (modifiable dans **Réglages > Stockage local**, par exemple vers un dossier iCloud Drive) :

| Élément | Contenu |
|---|---|
| `bmdrop.sqlite` | Signets, collections, tags et index plein texte (SQLite en mode WAL, FTS5) |
| `thumbnails/` | Vignettes téléchargées |
| `favicons/` | Icônes des sites |
| `browser-extension/` | Copie de l'extension préparée pour les navigateurs |
| `bin/` | Binaire officiel `yt-dlp` téléchargé à la demande par BMDrop |

**Sauvegarde.** *Réglages > Import / Export > Exporter en JSON* produit une sauvegarde complète, réimportable :

```json
{
  "version": 1,
  "exportedAt": "…",
  "collections": [ … ],
  "bookmarks": [ … ]
}
```

L'export HTML (format Netscape) peut être importé par n'importe quel navigateur.

## Confidentialité et accès réseau

BMDrop ne collecte rien et n'envoie vos signets nulle part. L'application se connecte au réseau uniquement pour les actions suivantes :

| Requête | Quand |
|---|---|
| Page du signet (titre, description, image) | À l'ajout ou à l'actualisation d'un signet |
| `youtube.com/oembed`, `i.ytimg.com` | Titre, chaîne et vignette d'une vidéo YouTube |
| `youtube.com/feeds` | Import d'une playlist YouTube |
| `google.com/s2/favicons` | Icône d'un site : le nom de domaine est transmis à Google |
| Requêtes `HEAD` / `GET` vers vos liens | Vérification des liens morts, à votre demande |
| `youtube.com/embed`, `youtube.com/iframe_api` | Lecture d'une vidéo dans l'aperçu |
| `127.0.0.1:11434` (Ollama) | Pré-classement IA facultatif, entièrement local |
| `github.com/yt-dlp/yt-dlp` | Téléchargement du binaire officiel `yt-dlp`, uniquement à votre demande |

## Architecture

| Module | Rôle |
|---|---|
| `Sources/BMDropCore/` | Bibliothèque sans interface : modèles, base SQLite (`DatabaseManager`), métadonnées et YouTube (`MetadataFetcher`), téléchargement HD (`VideoDownloader`), import / export, import des navigateurs (`BrowserBookmarkImporter`), extension navigateur (`BrowserExtensionManager`), chaînes YouTube, `.webloc` et IA locale, micro-API (`LocalAPIServer`) |
| `Sources/BMDropApp/` | Application SwiftUI : état (`AppState`), barre latérale, cartes, panneau de détail, aperçu, dialogue de téléchargement (`VideoDownloadSheet`), feuilles, réglages, manuel |
| `Sources/BMDropShare/` | Extension *Partager* (sandboxée), qui transmet le lien à l'application par `bmdrop://add` |
| `browser-extension/` | Extension Manifest V3 pour Brave / Chrome, embarquée dans l'application |
| `Tests/BMDropCoreTests/` | Tests unitaires du module `BMDropCore` |
| `openspec/` | Spécification vivante et historique des évolutions |

Choix techniques :

- **Stockage :** SQLite en mode WAL avec index FTS5 (`unicode61 remove_diacritics 2`), accès protégé par un verrou récursif.
- **Interface :** barre d'outils pleine largeur et trois colonnes en `HSplitView`. La barre latérale est sur mesure plutôt qu'une `List`, pour fiabiliser le clic et le glisser-déposer.
- **Compilation :** directe avec `swiftc` par `build_app.sh`, sans projet Xcode.

## Développement

```bash
./run_tests.sh             # compile BMDropCore et exécute les tests unitaires
./build_app.sh             # compile build/BMDrop.app et BMDropShare.appex
./build_app.sh --install   # compile et installe dans /Applications
./build_app.sh --release   # compile et génère build/BMDrop-<version>-<arch>.zip
```

Les tests couvrent notamment :

- le cycle de vie des signets, collections, tags et de la corbeille, avec la recherche FTS5 ;
- l'extraction des identifiants YouTube, des métadonnées OpenGraph et des durées ;
- l'export et l'import JSON et HTML ;
- le statut vu / à regarder et l'import de playlists ;
- l'analyse de dossiers `.webloc` et la lecture des réponses du LLM ;
- le déplacement de collections, avec la protection contre les cycles ;
- la suppression d'un tag et de tous les tags ;
- la détection des chaînes YouTube ;
- l'import des favoris Chrome et Safari ;
- la détection de l'extension navigateur ;
- l'arborescence hiérarchique de `/api/meta` (exclusion de *Importés*) ;
- la détection `yt-dlp` / `ffmpeg`, les arguments et le parsing de progression ;
- l'évaluation 0–5 étoiles (persistance SQLite, bornage, tri et round-trip JSON).

Les évolutions suivent un cycle [OpenSpec](openspec/) :

- une proposition et une liste de tâches dans `openspec/changes/<numéro>-<nom>/` ;
- la spécification vivante `openspec/specs/bmdrop.md`, mise à jour en conséquence.

## Dépannage

**L'extension n'enregistre rien.** BMDrop doit être ouvert. Sinon, l'extension passe par `bmdrop://`, qui lance l'application. Après une mise à jour, rechargez l'extension depuis la page des extensions du navigateur.

**Safari n'apparaît pas dans l'import, ou affiche une erreur.** Accordez l'*Accès complet au disque* à BMDrop, puis cliquez sur *Réessayer*. À défaut, exportez les signets depuis Safari (*Fichier > Exporter > Signets…*) et importez le fichier HTML.

**Une vignette ou l'image d'une chaîne manque.** Clic droit sur le signet, puis *Actualiser la vignette et les métadonnées*.

**Le pré-classement IA ne propose rien.** Vérifiez qu'Ollama est lancé (`ollama serve`) et qu'un modèle est installé (`ollama list`).

## Pistes d'évolution

- Recherche des signets depuis Spotlight.
- File d'attente de lecture pour les vidéos *À regarder*.
- Récupération des pages disparues via la Wayback Machine.
- Collections intelligentes (règles enregistrées).
- Partage d'une collection sous forme de page HTML, Markdown ou PDF.

## Licence

Copyright © 2026 Jérôme Lehuen

BMDrop est un logiciel libre, distribué sous les termes de la [GNU General Public License version 3](LICENSE) publiée par la Free Software Foundation. Vous pouvez l'utiliser, l'étudier, le modifier et le redistribuer ; toute version redistribuée, modifiée ou non, doit l'être sous la même licence, avec son code source.

Ce programme est distribué dans l'espoir qu'il sera utile, mais **sans aucune garantie**, sans même la garantie implicite de qualité marchande ou d'adéquation à un usage particulier. Voir le fichier [`LICENSE`](LICENSE) pour plus de détails.
