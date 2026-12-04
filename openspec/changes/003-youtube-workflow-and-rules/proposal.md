# Proposition — 003 : Workflow YouTube Avancé & Règles d'Auto-tri

## Objectifs
1. **Horodatage automatique en direct (`⌘T`) & `seekTo` instantané** : pilotage du lecteur YouTube embarqué via l'API `YT.Player` pour capturer la seconde exacte en cours de lecture et sauter vers n'importe quelle pastille `[MM:SS]` sans recharger l'iframe.
2. **Statut « Vu / À regarder » + Import de playlists YouTube** : suivi des vidéos visionnées (`is_watched`), filtre intelligent *À regarder* dans la barre latérale, et import complet d'une URL de playlist YouTube (`youtube.com/playlist?list=...`) dans une collection dédiée.
3. **Règles de classement automatique (Auto-tri)** : table SQLite `auto_rules` (domaine, URL, titre ou chaîne YouTube → collection cible + tags automatiques), appliquées automatiquement à l'ajout et à la demande sur les signets *Non triés*.
