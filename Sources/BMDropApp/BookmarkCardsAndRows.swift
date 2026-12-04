import AppKit
import BMDropCore
import SwiftUI

// MARK: - Grid Card View (Raindrop-style)

struct BookmarkCardView: View {
    let bookmark: Bookmark
    let isSelected: Bool
    let isEnriching: Bool
    @Bindable var state: AppState

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnailHeader
            VStack(alignment: .leading, spacing: 6) {
                Text(bookmark.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !bookmark.excerpt.isEmpty {
                    Text(bookmark.excerpt)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !bookmark.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(bookmark.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.system(size: 10.5, weight: .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        if bookmark.tags.count > 3 {
                            Text("+\(bookmark.tags.count - 3)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 2)
                }

                if bookmark.rating > 0 {
                    StarRatingBadge(rating: bookmark.rating, size: 10)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    FaviconView(filename: bookmark.faviconFile, paths: state.paths, isYouTube: bookmark.isYouTube)
                    Text(bookmark.author.isEmpty ? bookmark.domain : bookmark.author)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(bookmark.createdAt.relativeFrenchString)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, minHeight: 245, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.primary.opacity(isHovered ? 0.16 : 0.08),
                    lineWidth: isSelected ? 2 : 1
                )
        )
        .shadow(
            color: .black.opacity(isHovered ? 0.14 : 0.06),
            radius: isHovered ? 10 : 4,
            y: isHovered ? 4 : 2
        )
        .scaleEffect(isHovered ? 1.008 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onTapGesture {
            let event = NSApp.currentEvent
            let clicks = event?.clickCount ?? 1
            let modifiers = event?.modifierFlags ?? NSEvent.modifierFlags
            let cmd = modifiers.contains(.command)
            let shift = modifiers.contains(.shift)
            state.selectBookmark(bookmark, commandPressed: cmd, shiftPressed: shift)
            if clicks >= 2 && !cmd && !shift {
                state.quickLookBookmark = bookmark   // double-clic : aperçu
            }
        }
        .draggable(state.dragPayload(for: bookmark.id))
        .contextMenu {
            BookmarkContextMenu(bookmark: bookmark, state: state)
        }
    }

    @ViewBuilder
    private var thumbnailHeader: some View {
        ZStack(alignment: .topTrailing) {
            ThumbnailImageView(bookmark: bookmark, paths: state.paths)
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipped()

            // Bottom badges row: YouTube/Video + Offline archive on left, Duration on right
            HStack(spacing: 6) {
                if bookmark.isYouTube || bookmark.mediaType == .video {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text(bookmark.isYouTube ? "YouTube" : "Vidéo")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (bookmark.isYouTube ? Theme.youtubeRed : Color.black.opacity(0.7)).opacity(0.92),
                        in: Capsule()
                    )
                }
                if bookmark.isWatched && (bookmark.isYouTube || bookmark.mediaType == .video) {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("Vu")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.88), in: Capsule())
                }
                if bookmark.hasOfflineArchive {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(Color.teal.opacity(0.9), in: Circle())
                        .help("Archive hors-ligne disponible")
                }
                if bookmark.isBroken {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                        Text("Mort")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Theme.dangerRed.opacity(0.92), in: Capsule())
                }
                Spacer()
                if let dur = bookmark.formattedDuration {
                    Text(dur)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

            if isHovered || bookmark.isFavorite {
                HStack(spacing: 6) {
                    if isHovered {
                        Button {
                            state.quickLookBookmark = bookmark
                        } label: {
                            Image(systemName: bookmark.isYouTube ? "play.tv" : "eye")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Aperçu rapide (Espace)")
                    }
                    Button {
                        state.toggleFavorite(bookmark)
                    } label: {
                        Image(systemName: bookmark.isFavorite ? "star.fill" : "star")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(bookmark.isFavorite ? Theme.favoriteAmber : .white)
                            .padding(6)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)

                    if isHovered {
                        Button {
                            state.openBookmarkInBrowser(bookmark)
                        } label: {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }

            if isEnriching {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
                    .background(.ultraThinMaterial, in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
        .frame(height: 140)
    }
}

// MARK: - Detailed List Row View

struct BookmarkListRowView: View {
    let bookmark: Bookmark
    let isSelected: Bool
    @Bindable var state: AppState
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                ThumbnailImageView(bookmark: bookmark, paths: state.paths)
                    .frame(width: 112, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                HStack(spacing: 4) {
                    if bookmark.isYouTube {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Theme.youtubeRed.opacity(0.92), in: Circle())
                    }
                    Spacer(minLength: 0)
                    if let dur = bookmark.formattedDuration {
                        Text(dur)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .padding(5)
            }
            .frame(width: 112, height: 68)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(bookmark.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if bookmark.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.favoriteAmber)
                    }
                    if bookmark.rating > 0 {
                        StarRatingBadge(rating: bookmark.rating, size: 9.5)
                    }
                }

                if !bookmark.excerpt.isEmpty {
                    Text(bookmark.excerpt)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    FaviconView(filename: bookmark.faviconFile, paths: state.paths, isYouTube: bookmark.isYouTube)
                    Text(bookmark.author.isEmpty ? bookmark.domain : "\(bookmark.author) · \(bookmark.domain)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    ForEach(bookmark.tags.prefix(4), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }

                    Spacer()
                    Text(bookmark.createdAt.relativeFrenchString)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }

            if isHovered {
                HStack(spacing: 6) {
                    Button {
                        state.openBookmarkInBrowser(bookmark)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderless)
                    .help("Ouvrir")

                    Button {
                        state.copyBookmarkURL(bookmark)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copier le lien")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : (isHovered ? Color.primary.opacity(0.04) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .onHover { isHovered = $0 }
        .contentShape(Rectangle())
        .onTapGesture {
            let event = NSApp.currentEvent
            let clicks = event?.clickCount ?? 1
            let modifiers = event?.modifierFlags ?? NSEvent.modifierFlags
            let cmd = modifiers.contains(.command)
            let shift = modifiers.contains(.shift)
            state.selectBookmark(bookmark, commandPressed: cmd, shiftPressed: shift)
            if clicks >= 2 && !cmd && !shift {
                state.quickLookBookmark = bookmark   // double-clic : aperçu
            }
        }
        .draggable(state.dragPayload(for: bookmark.id))
        .contextMenu {
            BookmarkContextMenu(bookmark: bookmark, state: state)
        }
    }
}

// MARK: - Compact Row View

struct BookmarkCompactRowView: View {
    let bookmark: Bookmark
    let isSelected: Bool
    @Bindable var state: AppState
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            FaviconView(filename: bookmark.faviconFile, paths: state.paths, isYouTube: bookmark.isYouTube)
            Text(bookmark.title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            if bookmark.isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(Theme.favoriteAmber)
            }
            if bookmark.rating > 0 {
                StarRatingBadge(rating: bookmark.rating, size: 9.5)
            }
            Spacer()
            if !bookmark.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(bookmark.tags.prefix(2), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            if let dur = bookmark.formattedDuration {
                Text(dur)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            Text(bookmark.domain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(maxWidth: 140, alignment: .trailing)
                .lineLimit(1)
            Text(bookmark.createdAt.relativeFrenchString)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(width: 75, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : (isHovered ? Color.primary.opacity(0.04) : Color.clear))
        )
        .onHover { isHovered = $0 }
        .contentShape(Rectangle())
        .onTapGesture {
            let event = NSApp.currentEvent
            let clicks = event?.clickCount ?? 1
            let modifiers = event?.modifierFlags ?? NSEvent.modifierFlags
            let cmd = modifiers.contains(.command)
            let shift = modifiers.contains(.shift)
            state.selectBookmark(bookmark, commandPressed: cmd, shiftPressed: shift)
            if clicks >= 2 && !cmd && !shift {
                state.quickLookBookmark = bookmark   // double-clic : aperçu
            }
        }
        .draggable(state.dragPayload(for: bookmark.id))
        .contextMenu {
            BookmarkContextMenu(bookmark: bookmark, state: state)
        }
    }
}

// MARK: - Shared Components

struct ThumbnailImageView: View {
    let bookmark: Bookmark
    let paths: LibraryPaths

    var body: some View {
        if let thumbURL = paths.thumbnailURL(for: bookmark.thumbnailFile),
           let nsImage = LocalImageCache.shared.image(at: thumbURL) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: bookmark.isYouTube
                        ? [Color(red: 0.14, green: 0.10, blue: 0.14), Color(red: 0.28, green: 0.08, blue: 0.12)]
                        : [Color.accentColor.opacity(0.18), Color.indigo.opacity(0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: bookmark.mediaType.sfSymbol)
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(bookmark.isYouTube ? Theme.youtubeRed.opacity(0.85) : Color.secondary.opacity(0.6))
            }
        }
    }
}

struct FaviconView: View {
    let filename: String?
    let paths: LibraryPaths
    let isYouTube: Bool

    var body: some View {
        if let url = paths.faviconURL(for: filename),
           let nsImage = LocalImageCache.shared.image(at: url) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        } else {
            Image(systemName: isYouTube ? "play.rectangle.fill" : "globe")
                .font(.system(size: 12))
                .foregroundStyle(isYouTube ? Theme.youtubeRed : .secondary)
                .frame(width: 14, height: 14)
        }
    }
}

/// Compact read-only star rating display for cards and rows.
struct StarRatingBadge: View {
    let rating: Int
    let size: CGFloat

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: star <= rating ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(star <= rating ? Theme.favoriteAmber : Color.secondary.opacity(0.32))
            }
        }
        .accessibilityLabel("Note \(rating) sur 5")
    }
}

struct BookmarkContextMenu: View {
    let bookmark: Bookmark
    @Bindable var state: AppState

    var body: some View {
        let isMultiTarget = state.selectedBookmarkIds.count >= 2 && state.selectedBookmarkIds.contains(bookmark.id)
        let targetIds = isMultiTarget ? Array(state.selectedBookmarkIds) : [bookmark.id]

        if isMultiTarget {
            Text("\(targetIds.count) signets sélectionnés")
                .font(.caption)

            Divider()

            Button("Ajouter aux favoris (\(targetIds.count))") {
                state.batchMarkFavorite(ids: targetIds, favorite: true)
            }
            Button("Retirer des favoris (\(targetIds.count))") {
                state.batchMarkFavorite(ids: targetIds, favorite: false)
            }

            Menu("Évaluation (\(targetIds.count))") {
                Button("Aucune (0)") {
                    state.batchSetRating(ids: targetIds, rating: 0)
                }
                Divider()
                ForEach(1...5, id: \.self) { stars in
                    Button(String(repeating: "★", count: stars)) {
                        state.batchSetRating(ids: targetIds, rating: stars)
                    }
                }
            }

            if !state.collections.isEmpty && !bookmark.isTrashed {
                Menu("Déplacer \(targetIds.count) signets vers…") {
                    Button("Non triés") {
                        state.batchMove(ids: targetIds, toCollectionId: nil)
                    }
                    Divider()
                    ForEach(state.collections) { col in
                        Button(col.name) {
                            state.batchMove(ids: targetIds, toCollectionId: col.id)
                        }
                    }
                }
            }

            Divider()

            if bookmark.isTrashed {
                Button("Restaurer (\(targetIds.count))") {
                    state.batchRestoreFromTrash(ids: targetIds)
                }
                Button(role: .destructive) {
                    state.batchDeletePermanently(ids: targetIds)
                } label: {
                    Text("Supprimer définitivement (\(targetIds.count))")
                        .foregroundStyle(Theme.dangerRed)
                }
            } else {
                Button(role: .destructive) {
                    state.batchMoveToTrash(ids: targetIds)
                } label: {
                    Text("Mettre \(targetIds.count) signets à la corbeille")
                        .foregroundStyle(Theme.dangerRed)
                }
            }
        } else {
            Button("Aperçu rapide (Espace)") {
                state.quickLookBookmark = bookmark
            }
            Button("Ouvrir dans le navigateur") {
                state.openBookmarkInBrowser(bookmark)
            }
            Button("Copier le lien") {
                state.copyBookmarkURL(bookmark)
            }
            Button(bookmark.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris") {
                state.toggleFavorite(bookmark)
            }
            Menu("Évaluation") {
                Button(bookmark.rating == 0 ? "✓ Aucune (0)" : "Aucune (0)") {
                    state.setRating(bookmark, rating: 0)
                }
                Divider()
                ForEach(1...5, id: \.self) { stars in
                    let starsStr = String(repeating: "★", count: stars)
                    Button(bookmark.rating == stars ? "✓ \(starsStr)" : starsStr) {
                        state.setRating(bookmark, rating: stars)
                    }
                }
            }
            if bookmark.isYouTube || bookmark.mediaType == .video {
                Button(bookmark.isWatched ? "Marquer à regarder" : "Marquer comme vu ✓") {
                    state.toggleWatched(bookmark)
                }
                Button("Télécharger la vidéo…") {
                    state.downloadingSheetBookmark = bookmark
                }
            }
            if !bookmark.isYouTube {
                Button(bookmark.hasOfflineArchive ? "Actualiser l'archive hors-ligne" : "Archiver hors-ligne (Mode Lecture)") {
                    state.archiveArticleAsync(bookmark)
                }
            }
            Button("Actualiser la vignette et les métadonnées") {
                state.enrichBookmarkAsync(bookmark, forceOverwriteTitle: false)
            }

            if !state.collections.isEmpty && !bookmark.isTrashed {
                Menu("Déplacer vers…") {
                    Button("Non triés") {
                        state.moveToCollection(bookmark, collectionId: nil)
                    }
                    Divider()
                    ForEach(state.collections) { col in
                        Button(col.name) {
                            state.moveToCollection(bookmark, collectionId: col.id)
                        }
                    }
                }
            }

            Divider()

            if bookmark.isTrashed {
                Button("Restaurer") {
                    state.restoreFromTrash(bookmark)
                }
                Button(role: .destructive) {
                    state.deletePermanently(bookmark)
                } label: {
                    Text("Supprimer définitivement")
                        .foregroundStyle(Theme.dangerRed)
                }
            } else {
                Button(role: .destructive) {
                    state.moveToTrash(bookmark)
                } label: {
                    Text("Mettre à la corbeille")
                        .foregroundStyle(Theme.dangerRed)
                }
            }
        }
    }
}
