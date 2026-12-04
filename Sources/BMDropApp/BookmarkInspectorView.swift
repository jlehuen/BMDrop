import BMDropCore
import SwiftUI

struct BookmarkInspectorView: View {
    let bookmark: Bookmark
    @Bindable var state: AppState

    @State private var title: String = ""
    @State private var url: String = ""
    @State private var excerpt: String = ""
    @State private var note: String = ""
    @State private var collectionId: String?
    @State private var mediaType: BookmarkMediaType = .link
    @State private var tags: [String] = []
    @State private var newTagText: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewHeader

                // Quick actions bar
                HStack(spacing: 8) {
                    Button {
                        state.quickLookBookmark = bookmark
                    } label: {
                        Label(bookmark.isYouTube ? "Lecteur" : "Aperçu", systemImage: bookmark.isYouTube ? "play.tv" : "eye")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(bookmark.isYouTube ? Theme.youtubeRed : Theme.accentBlue)

                    Button {
                        state.openBookmarkInBrowser(bookmark)
                    } label: {
                        Image(systemName: "arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                    .help("Ouvrir dans le navigateur")

                    Button {
                        state.copyBookmarkURL(bookmark)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .help("Copier l'URL")

                    Button {
                        state.toggleFavorite(bookmark)
                    } label: {
                        Image(systemName: bookmark.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(bookmark.isFavorite ? Theme.favoriteAmber : .primary)
                    }
                    .buttonStyle(.bordered)
                    .help("Favori")

                    Button {
                        state.enrichBookmarkAsync(bookmark, forceOverwriteTitle: false)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .help("Actualiser vignette et métadonnées")
                }

                if bookmark.isBroken {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.dangerRed)
                        Text("Ce lien semble indisponible ou supprimé.")
                            .font(.caption)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.dangerRed.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                if bookmark.isYouTube || bookmark.mediaType == .video {
                    Button {
                        state.toggleWatched(bookmark)
                    } label: {
                        Label(
                            bookmark.isWatched ? "Vidéo vue ✓ (remettre à regarder)" : "Marquer comme vue",
                            systemImage: bookmark.isWatched ? "checkmark.circle.fill" : "circle"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(bookmark.isWatched ? .green : .secondary)
                }

                if !bookmark.isYouTube {
                    HStack(spacing: 8) {
                        Button {
                            if bookmark.hasOfflineArchive {
                                state.quickLookBookmark = bookmark
                            } else {
                                state.archiveArticleAsync(bookmark)
                            }
                        } label: {
                            Label(
                                bookmark.hasOfflineArchive ? "Lire l'archive hors-ligne" : "Archiver hors-ligne",
                                systemImage: bookmark.hasOfflineArchive ? "book.closed.fill" : "arrow.down.doc"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(state.archivingIds.contains(bookmark.id))
                    }
                }

                Divider()

                // Title & URL
                VStack(alignment: .leading, spacing: 10) {
                    fieldLabel("Titre")
                    TextField("Titre du signet", text: $title, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...3)
                        .onSubmit { commitEdits() }

                    fieldLabel("URL")
                    TextField("https://…", text: $url)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit { commitEdits() }
                }

                // Collection & Type
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        fieldLabel("Collection")
                        Picker("Collection", selection: $collectionId) {
                            Text("Non triés").tag(String?.none)
                            Divider()
                            ForEach(state.collections) { col in
                                Label(col.name, systemImage: col.icon)
                                    .tag(Optional(col.id))
                            }
                        }
                        .labelsHidden()
                        .onChange(of: collectionId) { _, _ in commitEdits() }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        fieldLabel("Type")
                        Picker("Type", selection: $mediaType) {
                            ForEach(BookmarkMediaType.allCases, id: \.self) { type in
                                Text(type.label).tag(type)
                            }
                        }
                        .labelsHidden()
                        .onChange(of: mediaType) { _, _ in commitEdits() }
                    }
                }

                // Tags
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel("Tags")
                    if !tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Text("#\(tag)")
                                        .font(.system(size: 11.5, weight: .medium))
                                    Button {
                                        tags.removeAll { $0 == tag }
                                        commitEdits()
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        TextField("Ajouter un tag…", text: $newTagText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addTagFromInput() }
                        Button("Ajouter") {
                            addTagFromInput()
                        }
                        .disabled(newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                // Notes
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel("Notes personnelles")
                    TextEditor(text: $note)
                        .font(.system(size: 12.5))
                        .frame(minHeight: 88)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                }

                HStack {
                    Spacer()
                    Button("Enregistrer les modifications") {
                        commitEdits()
                        state.showToast("Modifications enregistrées")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Divider()

                // Metadata details
                VStack(alignment: .leading, spacing: 5) {
                    if !bookmark.author.isEmpty {
                        metaRow("Auteur / Chaîne", value: bookmark.author)
                    }
                    metaRow("Domaine", value: bookmark.domain)
                    metaRow("Ajouté", value: bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
                    metaRow("Vignette locale", value: bookmark.thumbnailFile ?? "Aucune")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Divider()

                // Destructive zone (rgb(205, 35, 35))
                if bookmark.isTrashed {
                    HStack(spacing: 10) {
                        Button("Restaurer") {
                            state.restoreFromTrash(bookmark)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)

                        Button {
                            state.deletePermanently(bookmark)
                        } label: {
                            Label("Supprimer", systemImage: "trash.slash")
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.dangerRed)
                    }
                } else {
                    Button {
                        state.moveToTrash(bookmark)
                    } label: {
                        Label("Mettre à la corbeille", systemImage: "trash")
                            .foregroundStyle(Theme.dangerRed)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(16)
        }
        .onAppear { loadFromBookmark(bookmark) }
        .onChange(of: bookmark) { _, updated in
            loadFromBookmark(updated)
        }
    }

    @ViewBuilder
    private var previewHeader: some View {
        ZStack(alignment: .bottomLeading) {
            ThumbnailImageView(bookmark: bookmark, paths: state.paths)
                .frame(height: 168)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                )

            if bookmark.isYouTube {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("YouTube")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Theme.youtubeRed.opacity(0.92), in: Capsule())
                .padding(10)
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func metaRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func loadFromBookmark(_ bm: Bookmark) {
        title = bm.title
        url = bm.url
        excerpt = bm.excerpt
        note = bm.note
        collectionId = bm.collectionId
        mediaType = bm.mediaType
        tags = bm.tags
    }

    private func addTagFromInput() {
        let pieces = newTagText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#")) }
            .filter { !$0.isEmpty }
        for piece in pieces {
            if !tags.contains(where: { $0.caseInsensitiveCompare(piece) == .orderedSame }) {
                tags.append(piece)
            }
        }
        newTagText = ""
        commitEdits()
    }

    private func commitEdits() {
        var updated = bookmark
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty { updated.title = cleanTitle }
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanURL.isEmpty {
            updated.url = cleanURL
            updated.domain = Bookmark.extractDomain(from: cleanURL)
        }
        updated.note = note
        updated.collectionId = collectionId
        updated.mediaType = mediaType
        updated.tags = tags
        state.updateBookmark(updated)
    }
}

/// Simple wrapping horizontal flow layout for tag chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 280
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
