# 007 — Évaluation par étoiles (0 à 5)

## Contexte
Les utilisateurs souhaitent pouvoir noter leurs signets (vidéos, articles, ressources) de 0 à 5 étoiles pour retrouver rapidement leurs meilleures références.

## Exigences
- **REQ-RATE-01 (Modèle & persistance)** : Chaque signet dispose d'un champ `rating: Int` borné `0...5` (`0` = non évalué), persisté dans la table SQLite `bookmarks` via une migration idempotente (`ALTER TABLE bookmarks ADD COLUMN rating INTEGER NOT NULL DEFAULT 0`), et conservé lors des exports/imports JSON (rétrocompatible avec les anciens exports sans `rating`).
- **REQ-RATE-02 (Tri)** : Ajout de l'ordre de tri **« Mieux notés »** (`ratingDescending`, `ORDER BY b.rating DESC, b.created_at DESC`) dans `BookmarkSortOrder`.
- **REQ-RATE-03 (Édition & affichage UI)** :
  - Inspecteur : contrôle interactif à 5 étoiles (clic sur l'étoile `N` → note `N`, re-clic sur l'étoile active ou bouton `0` → remise à `0`).
  - Vues Cartes, Liste et Compact : affichage discret des étoiles ambrées lorsque `rating > 0`.
  - Menu contextuel (clic droit) : sous-menu **« Évaluation »** (`0` à `5` étoiles) compatible avec la sélection simple et la sélection multiple.
