# 006 — Téléchargement vidéo HD simple (`yt-dlp` + `ffmpeg`)

## Contexte
BMDrop gère nativement les signets YouTube et vidéos (métadonnées, vignettes, lecteur intégré). Les utilisateurs souhaitent pouvoir télécharger ponctuellement une vidéo en HD (1080p, qualité maximale ou audio seul) vers un dossier local de leur choix sans quitter l'application.

## Exigences
- **REQ-DL-01 (Dépendances externes optionnelles)** : BMDrop s'appuie sur `yt-dlp` et `ffmpeg` détectés automatiquement sur le Mac (priorité à Homebrew `/opt/homebrew/bin` et `/usr/local/bin` devant `~/bin` et `~/.local/bin`). Aucun binaire tiers n'est embarqué dans `BMDrop.app`.
- **REQ-DL-02 (Diagnostic & aide d'installation)** : L'onglet *Réglages > Téléchargements* affiche l'état de `yt-dlp` et `ffmpeg` (présent, absent, ou version ancienne pour `ffmpeg`, ex. < 5.0 / antérieure à 2023) et propose la commande Homebrew adaptée (`brew install yt-dlp ffmpeg`) prête à copier.
- **REQ-DL-03 (Qualités & remuxage MP4)** : Trois profils disponibles : **HD 1080p (MP4)** (défaut), **Qualité maximale (MP4)** et **Audio seul (M4A)**, avec passage explicite de `--ffmpeg-location` à `yt-dlp`.
- **REQ-DL-04 (Progression & annulation)** : Téléchargement asynchrone avec suivi temps réel (`%`, phase téléchargement/fusion), possibilité d'annuler proprement et de révéler le fichier final dans le Finder.
- **REQ-DL-05 (Points d'entrée UI)** : Accessible depuis l'inspecteur d'un signet vidéo/YouTube et depuis son menu contextuel (clic droit), vers le dossier configuré dans les Réglages (`~/Downloads` par défaut).
