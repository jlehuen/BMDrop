import SwiftUI

/// Entrée du menu Aide qui ouvre la fenêtre du manuel.
struct ManualMenuButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Manuel de BMDrop") {
            openWindow(id: ManualView.windowID)
        }
        .keyboardShortcut("?", modifiers: .command)
    }
}

// MARK: - Manuel

/// Manuel utilisateur : sommaire à gauche, contenu illustré à droite.
struct ManualView: View {
    static let windowID = "bmdrop-manual"

    enum Topic: String, CaseIterable, Identifiable {
        case start, add, importing, sidebar, organize, preview, detail, search, maintenance, backup, shortcuts, faq
        var id: String { rawValue }

        var title: String {
            switch self {
            case .start: return "Premiers pas"
            case .add: return "Ajouter des signets"
            case .importing: return "Importer"
            case .sidebar: return "Panneau de gauche"
            case .organize: return "Organiser"
            case .preview: return "Aperçu et vidéos"
            case .detail: return "Panneau de détail"
            case .search: return "Rechercher"
            case .maintenance: return "Entretien"
            case .backup: return "Sauvegarde et réglages"
            case .shortcuts: return "Raccourcis clavier"
            case .faq: return "Questions fréquentes"
            }
        }

        var icon: String {
            switch self {
            case .start: return "sparkles"
            case .add: return "plus.circle"
            case .importing: return "square.and.arrow.down"
            case .sidebar: return "sidebar.left"
            case .organize: return "square.grid.2x2"
            case .preview: return "play.rectangle"
            case .detail: return "sidebar.right"
            case .search: return "magnifyingglass"
            case .maintenance: return "wrench.and.screwdriver"
            case .backup: return "gearshape"
            case .shortcuts: return "keyboard"
            case .faq: return "questionmark.circle"
            }
        }
    }

    @State private var selected: Topic? = .start

    var body: some View {
        HStack(spacing: 0) {
            List(Topic.allCases, selection: $selected) { topic in
                Label(topic.title, systemImage: topic.icon)
                    .tag(topic)
            }
            .listStyle(.sidebar)
            .frame(width: 210)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 34) {
                        header
                        ForEach(Topic.allCases) { topic in
                            VStack(alignment: .leading, spacing: 12) {
                                Label(topic.title, systemImage: topic.icon)
                                    .font(.title2.weight(.semibold))
                                content(for: topic)
                            }
                            .id(topic)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
                }
                .onChange(of: selected) { _, topic in
                    guard let topic else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(topic, anchor: .top)
                    }
                }
            }
        }
        .frame(minWidth: 820, idealWidth: 980, minHeight: 560, idealHeight: 780)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 30))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Theme.accentBlue.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Manuel de BMDrop").font(.largeTitle.bold())
                Text("Vos signets, vidéos et articles, rangés à votre façon.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Contenu

    @ViewBuilder
    private func content(for topic: Topic) -> some View {
        switch topic {
        case .start:
            Text("La fenêtre est organisée en trois colonnes sous une barre d'outils qui occupe toute la largeur.")
            Illustration(caption: "La fenêtre principale") { WindowLayoutIllustration() }
            step(1, "Ajoutez un premier lien avec ⌘N, ou glissez une URL sur la fenêtre.")
            step(2, "Créez une collection avec le bouton + de la section « Collections ».")
            step(3, "Glissez vos signets sur la collection pour les ranger.")
            step(4, "Double-cliquez sur un signet (ou appuyez sur Espace) pour afficher son aperçu.")
            tip("Vous avez déjà des favoris dans un navigateur ? Fichier > Importer depuis un navigateur… (⇧⌘B) les récupère en un clic.")

        case .add:
            item("Nouveau signet", "⌘N, ou le bouton + de la barre d'outils. Une URL présente dans le presse-papiers est proposée automatiquement.")
            item("Glisser-déposer", "Déposez une URL, un fichier .webloc ou un dossier sur la fenêtre principale.")
            item("Extension de navigateur", "Le bouton BMDrop enregistre l'onglet ouvert, avec collection, tags et note. Sur YouTube, un bouton apparaît sous la vidéo. Au lancement, BMDrop vérifie sa présence dans Brave, Chrome, Edge, Vivaldi, Chromium et Opera et guide son installation (Fichier > Installer l'extension navigateur…).")
            item("Menu Partager", "Depuis Safari ou une autre app : Partager > BMDrop.")
            item("Barre de menus", "L'icône BMDrop en haut de l'écran permet un ajout rapide sans ouvrir la fenêtre.")
            item("Playlist YouTube", "Collez l'URL d'une playlist dans « Nouveau signet » : toutes ses vidéos sont importées dans une collection à son nom.")
            item("Lien déjà enregistré", "Pas de doublon : la fiche existante est mise à jour (titre, collection, tags, note).")

        case .importing:
            item("Depuis un navigateur (⇧⌘B)", "Safari, Chrome, Brave, Edge, Vivaldi, Chromium, Opera et Firefox sont détectés automatiquement, profil par profil. Cliquez sur « Importer » sur la ligne voulue.")
            Illustration(caption: "Les dossiers de favoris deviennent des collections") { BrowserImportIllustration() }
            item("Fichier HTML ou JSON", "Réglages > Import / Export. Compatible avec les exports de navigateurs, de Raindrop.io et les sauvegardes JSON de BMDrop.")
            item("Dossier .webloc (⇧⌘I)", "Analyse récursive, détection des doublons, proposition de catégories (éventuellement affinées par une IA locale Ollama). Les liens sont rangés dans « Importés ».")
            tip("Après un import, vignettes et métadonnées se chargent en arrière-plan : la liste se complète au fil des secondes.")

        case .sidebar:
            Illustration(caption: "Le panneau de gauche") { SidebarIllustration() }
            legend(1, "Bibliothèque : tous les signets, non triés, favoris, vidéos à regarder.")
            legend(2, "Importés : reçoit les imports .webloc, avec ses sous-catégories.")
            legend(3, "Filtres par type, dont Chaînes (liens vers une chaîne YouTube).")
            legend(4, "Collections : le chevron à droite replie ou déplie les sous-collections.")
            legend(5, "Tags, triés par ordre alphabétique ; cliquez sur l'en-tête pour replier la liste.")
            item("Collections", "Bouton + pour en créer ; clic droit pour modifier (nom, couleur, icône parmi environ 150), créer une sous-collection, déplacer à la racine ou supprimer.")
            item("Réorganiser", "Glissez une collection sur une autre pour l'y ranger, ou sur l'en-tête « Collections » pour la remettre à la racine. Pendant un glisser, une collection repliée s'ouvre si on la survole un instant.")
            item("Clavier", "↑ / ↓ pour changer de section, ← / → pour replier ou déplier. ⌃⌘S affiche ou masque le panneau.")

        case .organize:
            Illustration(caption: "Glisser des signets vers une collection") { DragIllustration() }
            item("Sélection multiple", "⌘-clic pour ajouter ou retirer un signet, ⇧-clic pour une plage. Une barre d'actions groupées apparaît en bas.")
            item("Glisser vers le panneau", "Déposez sur une collection (déplacer), un tag (étiqueter), Favoris, À regarder, Non triés ou la Corbeille.")
            item("Affichage et tri", "Grille, liste ou compact ; tri par date, titre ou domaine depuis la barre d'outils.")
            item("Ouvrir", "Double-clic (ou Espace) pour l'aperçu ; clic droit > Ouvrir dans le navigateur, ou le bouton Ouvrir de l'aperçu.")

        case .preview:
            Illustration(caption: "L'aperçu d'une vidéo YouTube") { PreviewIllustration() }
            item("Aperçu (Espace)", "Fenêtre modale, déplaçable et redimensionnable : le reste de l'application attend sa fermeture. Sa position et sa taille sont mémorisées.")
            item("Notes horodatées", "Pendant la lecture, ⌘T insère l'instant courant dans la note. Cliquez sur une pastille [MM:SS] pour y revenir.")
            item("Articles", "Mode Lecture (texte archivé hors ligne) ou page web d'origine.")
            item("Fermer", "Échap, le bouton Fermer ou le bouton rouge : la note en cours est enregistrée.")

        case .detail:
            item("Afficher / masquer", "⌥⌘I ou le bouton à droite de la barre d'outils.")
            item("Contenu", "Titre, collection, type, tags, note, statut vu / à regarder, archive hors ligne et actualisation de la vignette.")
            tip("Les tags ne sont jamais ajoutés automatiquement : c'est vous qui décidez.")

        case .search:
            item("Recherche plein texte", "Le champ de la barre d'outils cherche dans les titres, URL, chaînes, tags, notes et le texte des articles archivés, en ignorant les accents.")
            tip("La recherche s'applique à la section sélectionnée : choisissez « Tous les signets » pour chercher partout.")

        case .maintenance:
            item("Liens morts", "Le bouton stéthoscope vérifie les liens et les vidéos indisponibles ; ils apparaissent dans le filtre « Liens morts ».")
            item("Archive hors ligne", "Clic droit > Archiver hors ligne : le texte est conservé et cherchable, même si la page disparaît.")
            item("Vignette manquante", "Clic droit > Actualiser la vignette et les métadonnées.")
            item("Corbeille", "Les signets supprimés y restent jusqu'à ce que vous la vidiez (bouton dans la barre d'outils).")
            item("Tags", "Clic droit sur l'en-tête « Tags » > Supprimer tous les tags… (irréversible, les signets sont conservés).")

        case .backup:
            item("Exporter", "Réglages > Import / Export : JSON (sauvegarde complète) ou HTML (compatible navigateurs).")
            item("Emplacement", "Réglages > Stockage local : dossier de la bibliothèque (base, vignettes, favicons).")
            tip("Exportez régulièrement en JSON : c'est la sauvegarde la plus complète.")

        case .shortcuts:
            VStack(alignment: .leading, spacing: 9) {
                shortcut(["⌘", "N"], "Nouveau signet")
                shortcut(["⇧", "⌘", "N"], "Nouvelle collection")
                shortcut(["⇧", "⌘", "B"], "Importer depuis un navigateur")
                shortcut(["⇧", "⌘", "I"], "Importer un dossier .webloc")
                shortcut(["Espace"], "Aperçu du signet sélectionné")
                shortcut(["⌘", "T"], "Horodatage dans la note (aperçu YouTube)")
                shortcut(["⌥", "⌘", "I"], "Afficher / masquer le panneau de détail")
                shortcut(["⌃", "⌘", "S"], "Afficher / masquer le panneau de gauche")
                shortcut(["↑", "↓", "←", "→"], "Naviguer dans le panneau de gauche")
                shortcut(["⌘", "?"], "Ce manuel")
            }

        case .faq:
            faq("Safari n'apparaît pas ou demande un accès ?",
                "macOS protège les signets de Safari. Autorisez BMDrop dans Réglages Système > Confidentialité et sécurité > Accès complet au disque, puis cliquez sur « Réessayer ». Sinon, exportez les signets depuis Safari (Fichier > Exporter > Signets…) et importez le fichier HTML.")
            faq("Une chaîne YouTube n'a pas d'image ?",
                "Faites un clic droit sur le signet > Actualiser la vignette et les métadonnées.")
            faq("L'extension n'enregistre rien ?",
                "BMDrop doit être ouvert ; sinon l'extension passe par le lien bmdrop:// qui lance l'app. Après une mise à jour, rechargez l'extension dans la page des extensions du navigateur.")
            faq("Où sont mes données ?",
                "Sur votre Mac uniquement, dans le dossier indiqué dans Réglages > Stockage local.")
        }
    }

    // MARK: - Briques de texte

    private func item(_ title: String, _ text: String) -> some View {
        (Text(title).bold() + Text(" — ") + Text(text).foregroundColor(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Theme.accentBlue, in: Circle())
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legend(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            NumberBadge(n)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill")
                .foregroundStyle(Theme.favoriteAmber)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.favoriteAmber.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func faq(_ question: String, _ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(question).bold()
            Text(answer)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func shortcut(_ keys: [String], _ action: String) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Keycap(key)
                }
            }
            .frame(width: 150, alignment: .leading)
            Text(action).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Éléments graphiques

private struct NumberBadge: View {
    let n: Int
    init(_ n: Int) { self.n = n }

    var body: some View {
        Text("\(n)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 17, height: 17)
            .background(Color.orange, in: Circle())
    }
}

private struct Keycap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        Text(key)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 7)
            .frame(minWidth: 24, minHeight: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.18), radius: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15))
            )
    }
}

/// Cadre commun des illustrations, avec légende.
private struct Illustration<Content: View>: View {
    let caption: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 8) {
            content()
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08))
                )
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .textSelection(.disabled)
    }
}

/// Ligne factice du panneau de gauche.
private struct MockRow: View {
    var icon: String
    var color: Color
    var title: String
    var count: Int? = nil
    var indent: Int = 0
    var chevron: Bool? = nil      // nil : pas de chevron ; true : déplié
    var selected = false
    var highlighted = false
    var badge: Int? = nil

    var body: some View {
        HStack(spacing: 8) {
            if indent > 0 { Spacer().frame(width: CGFloat(indent) * 14) }
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(chevron ? 90 : 0))
            }
            if let count {
                Text("\(count)")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(highlighted ? Color.accentColor.opacity(0.25)
                      : selected ? Color.accentColor.opacity(0.22) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(Color.accentColor, lineWidth: highlighted ? 1.5 : 0)
        )
        .overlay(alignment: .leading) {
            if let badge { NumberBadge(badge).offset(x: -26) }
        }
    }
}

private struct MockHeader: View {
    var title: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

private struct WindowLayoutIllustration: View {
    var body: some View {
        VStack(spacing: 0) {
            // Barre d'outils pleine largeur
            HStack(spacing: 6) {
                ForEach([Color.red, .yellow, .green], id: \.self) { c in
                    Circle().fill(c.opacity(0.8)).frame(width: 9, height: 9)
                }
                Image(systemName: "sidebar.left").font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 6)
                Text("Tous les signets").font(.system(size: 11, weight: .semibold))
                Spacer()
                RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)).frame(width: 120, height: 16)
                    .overlay(alignment: .leading) {
                        Image(systemName: "magnifyingglass").font(.system(size: 8)).foregroundStyle(.secondary).padding(.leading, 5)
                    }
                Image(systemName: "sidebar.right").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color.primary.opacity(0.05))
            Divider()
            HStack(spacing: 0) {
                zone("Panneau de gauche", "Sections, filtres, collections, tags", width: 130, tint: Theme.accentBlue)
                Divider()
                VStack(spacing: 6) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(0..<6, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(i == 1 ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08))
                                .frame(height: 34)
                        }
                    }
                    Text("Signets").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity)
                Divider()
                zone("Détail", "Note, tags, statut", width: 110, tint: .purple)
            }
            .frame(height: 120)
        }
        .frame(maxWidth: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
    }

    private func zone(_ title: String, _ subtitle: String, width: CGFloat, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 10, weight: .semibold))
            Text(subtitle).font(.system(size: 9)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(8)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(tint.opacity(0.07))
    }
}

private struct SidebarIllustration: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            MockRow(icon: "tray.full.fill", color: Theme.accentBlue, title: "Tous les signets", count: 248, selected: true, badge: 1)
            MockRow(icon: "tray.fill", color: .orange, title: "Non triés", count: 12)
            MockRow(icon: "star.fill", color: Theme.favoriteAmber, title: "Favoris", count: 9)
            MockRow(icon: "clock.fill", color: .indigo, title: "À regarder", count: 17)
            MockRow(icon: "square.and.arrow.down.fill", color: .indigo, title: "Importés", count: 41, chevron: false, badge: 2)
            MockRow(icon: "trash.fill", color: Theme.dangerRed, title: "Corbeille", count: 3)
            MockHeader(title: "Filtres")
            MockRow(icon: "play.rectangle.fill", color: Theme.youtubeRed, title: "Vidéos", count: 64, badge: 3)
            MockRow(icon: "person.crop.rectangle.stack.fill", color: Theme.youtubeRed, title: "Chaînes", count: 6)
            MockRow(icon: "doc.text.fill", color: .teal, title: "Articles", count: 88)
            MockHeader(title: "Collections", trailing: "+")
            MockRow(icon: "graduationcap.fill", color: .green, title: "Enseignement", count: 34, chevron: true, badge: 4)
            MockRow(icon: "terminal.fill", color: .green, title: "Swift", count: 12, indent: 1)
            MockRow(icon: "cpu.fill", color: .purple, title: "IA", count: 21)
            MockHeader(title: "Tags", trailing: "⌄  3")
                .overlay(alignment: .leading) { NumberBadge(5).offset(x: -20, y: 3) }
            MockRow(icon: "number", color: .secondary, title: "à lire", count: 7)
            MockRow(icon: "number", color: .secondary, title: "été 2026", count: 4)
        }
        .padding(10)
        .padding(.leading, 22)
        .frame(width: 270)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
    }
}

private struct MockCard: View {
    var color: Color
    var title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            RoundedRectangle(cornerRadius: 5)
                .fill(color.gradient)
                .frame(height: 46)
                .overlay(Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.9)))
            Text(title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.12)).frame(width: 60, height: 5)
        }
        .padding(6)
        .frame(width: 100)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2))
    }
}

private struct DragIllustration: View {
    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                MockCard(color: .teal, title: "Concurrency")
                    .rotationEffect(.degrees(-5))
                    .offset(x: -6, y: -4)
                MockCard(color: .orange, title: "SwiftUI en 2026")
                    .rotationEffect(.degrees(3))
                Text("2")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Color.red, in: Circle())
                    .offset(x: 50, y: -40)
            }
            .frame(width: 130, height: 110)

            VStack(spacing: 4) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("glisser").font(.caption2).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 1) {
                MockHeader(title: "Collections")
                MockRow(icon: "graduationcap.fill", color: .green, title: "Enseignement", count: 34)
                MockRow(icon: "terminal.fill", color: .green, title: "Swift", count: 12, highlighted: true)
                MockRow(icon: "cpu.fill", color: .purple, title: "IA", count: 21)
            }
            .padding(8)
            .frame(width: 200)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}

private struct BrowserImportIllustration: View {
    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Chrome", systemImage: "globe").font(.system(size: 11, weight: .semibold))
                folder("Barre de favoris", indent: 1)
                folder("Recherche", indent: 2)
                folder("Autres favoris", indent: 1)
            }
            .padding(10)
            .frame(width: 180, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Image(systemName: "arrow.right")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 1) {
                MockRow(icon: "folder.fill", color: Theme.accentBlue, title: "Chrome", count: 120, chevron: true)
                MockRow(icon: "folder.fill", color: Theme.accentBlue, title: "Barre de favoris", count: 80, indent: 1, chevron: true)
                MockRow(icon: "folder.fill", color: Theme.accentBlue, title: "Recherche", count: 25, indent: 2)
                MockRow(icon: "folder.fill", color: Theme.accentBlue, title: "Autres favoris", count: 15, indent: 1)
            }
            .padding(8)
            .frame(width: 230)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        }
    }

    private func folder(_ name: String, indent: Int) -> some View {
        HStack(spacing: 5) {
            Spacer().frame(width: CGFloat(indent) * 12)
            Image(systemName: "folder").font(.system(size: 10)).foregroundStyle(.secondary)
            Text(name).font(.system(size: 11))
        }
    }
}

private struct PreviewIllustration: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black)
                .frame(width: 260, height: 146)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 32)
                        .background(Theme.youtubeRed, in: RoundedRectangle(cornerRadius: 8))
                }
                .overlay(alignment: .bottom) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(Theme.youtubeRed).frame(width: geo.size.width * 0.42)
                        }
                    }
                    .frame(height: 3)
                    .padding(10)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text("Notes").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                noteLine("02:15", "Définition des acteurs")
                noteLine("12:34", "Exemple avec MainActor")
                HStack(spacing: 5) {
                    Keycap("⌘")
                    Keycap("T")
                    Text("ajoute l'instant courant").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            .frame(width: 210, alignment: .leading)
        }
    }

    private func noteLine(_ time: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text("[\(time)]")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.14), in: Capsule())
            Text(text).font(.system(size: 11))
        }
    }
}
