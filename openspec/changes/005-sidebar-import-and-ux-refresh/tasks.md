# Tâches — 005 : Barre latérale, import navigateurs et refonte de l'ergonomie

## Barre latérale et fenêtre
- [x] Réécrire `SidebarView.swift` sans `List(selection:)` :
  - [x] `ScrollView`, simple clic et double-clic via `NSEvent.clickCount` ;
  - [x] `.draggable` et `.dropDestination` explicites ;
  - [x] ouverture automatique d'une collection survolée pendant un glisser ;
  - [x] navigation ↑ ↓ ← →.
- [x] Chevrons à droite (avant le compteur) pour toutes les collections et pour l'en-tête Tags ; espacement aligné (8 pt).
- [x] Ordre : Tous, Non triés, Favoris, À regarder, Importés, Corbeille.
- [x] `ContentView.swift` : `HSplitView` sous la barre d'outils.
  - [x] Barre opaque et trait d'un pixel (`separatorColor`).
  - [x] Bouton barre latérale (`⌃⌘S`).
  - [x] Panneau de détail sans animation.
- [x] `ScrollWheelRouter.swift` : molette envoyée à la zone sous le pointeur.

## Tags et filtres
- [x] Tri alphabétique français des tags (`AppState.reloadAll`) ; en-tête repliable avec compteur à droite.
- [x] Suppression des tags automatiques :
  - [x] prompt Ollama sans tags ;
  - [x] tags renvoyés ignorés ;
  - [x] commit `.webloc` sans tags ;
  - [x] affichage des tags proposés retiré.
- [x] `DatabaseManager.deleteAllTags()` + commande *Supprimer tous les tags…* (menu, clic droit sur l'en-tête, confirmation).
- [x] Filtre *Chaînes* : `YouTubeChannelResolver` (`@pseudo`, `/channel/`, `/c/`, `/user/`) et `SidebarSelection.channels`.
- [x] Renommer la collection épinglée en *Importés* (`WeblocCategorizer.importRootName`, migration de « Import »).

## Import et capture
- [x] `BrowserBookmarkImporter.swift` : détection des profils et lecture Safari (plist), Chromium (JSON) et Firefox (`places.sqlite` copié).
- [x] `BrowserImportSheet.swift`, menu `⇧⌘B`, bouton dans les Réglages, enrichissement en arrière-plan.
- [x] « + » dans `bmdrop://add` :
  - [x] décodage dans `AppState.handleIncomingURL` ;
  - [x] `%20` côté extension navigateur ;
  - [x] `%2B` côté `BMDropShare`.
- [x] Mise à jour du titre d'un signet existant lors d'un nouvel envoi.
- [x] Extension navigateur embarquée dans l'app (`build_app.sh`), détection par profil (`BrowserExtensionManager`), installation guidée (`BrowserExtensionSheet`) et mise à jour automatique du dossier installé.
- [x] Pages YouTube : cookie de consentement, avatar `yt3`, titre sans « - YouTube ».

## Aperçu
- [x] Fenêtre modale déplaçable (`QuickLookPresenter`, `runModal` depuis la run loop), barre de titre « Aperçu ».
- [x] Double-clic sur un signet → aperçu.
- [x] Fenêtre et lecteur au format de la vidéo (16:9 ou 9:16 pour les Shorts).

## Divers
- [x] Environ 150 icônes de collection par thèmes (`Theme.collectionIconGroups`).
- [x] Manuel intégré illustré (`ManualView.swift`, *Aide > Manuel de BMDrop*, `⌘?`).
- [x] Tests unitaires ajoutés : chaînes YouTube, suppression de tous les tags, import Chrome/Safari.
- [x] Mettre à jour `README.md`, `openspec/specs/bmdrop.md` et `openspec/config.yaml` (0.2.0).

## Validation
- [ ] Compiler (`./build_app.sh`) et exécuter les tests (`./run_tests.sh`) : non effectué pendant ce cycle, faute de compilateur Swift dans l'environnement de développement.
- [ ] Vérifier à l'écran :
  - [ ] lecture vidéo dans l'aperçu modal ;
  - [ ] absence de traits verticaux dans la barre d'outils ;
  - [ ] défilement sans clic ;
  - [ ] import Safari avec *Accès complet au disque*.
