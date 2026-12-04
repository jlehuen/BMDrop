# Proposition — 001 : Conception initiale de BMDrop

## Contexte
Création d'une application native macOS (**BMDrop**) offrant une expérience équivalente à Raindrop.io tout en garantissant une **souveraineté locale totale** : base de données SQLite unique et vignettes stockées dans un dossier local, sans compte cloud imposé.

## Objectifs V1
1. Stockage local fiable (`bmdrop.sqlite` en mode WAL + FTS5) avec dossiers `thumbnails/` et `favicons/` configurables.
2. Enregistrement natif depuis l'application YouTube (Web App Safari dans le Dock) et Safari via une **Share Extension macOS (`BMDropShare.appex`)**, complété par la barre de menus, le Drag & Drop et `bmdrop://`.
3. Enrichissement automatique des liens YouTube (oEmbed + miniature HD locale) et des pages web (OpenGraph / HTML).
4. Interface SwiftUI native macOS élégante (3 panneaux, vues Grille / Liste / Compacte, filtres intelligents, collections imbriquées, tags, inspecteur complet, Clair/Sombre).
5. Import/Export HTML (compatible Raindrop.io / navigateurs) et JSON.
