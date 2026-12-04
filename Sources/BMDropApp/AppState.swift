import AppKit
import BMDropCore
import Foundation
import Observation
import SwiftUI

public struct CollectionRowNode: Identifiable, Hashable, Sendable {
    public var id: String { collection.id }
    public let collection: CollectionItem
    public let depth: Int
    public let hasChildren: Bool
    public let isCollapsed: Bool
    public let isPinnedImportRoot: Bool
}

@MainActor
@Observable
public final class AppState {
    public var database: DatabaseManager
    public var paths: LibraryPaths

    public var selection: SidebarSelection = .all {
        didSet {
            guard selection != oldValue else { return }
            selectedBookmarkIds.removeAll()
            selectionAnchorId = nil
            reloadBookmarks()
        }
    }
    public var searchQuery: String = "" {
        didSet { reloadBookmarks() }
    }
    public var viewMode: BookmarkViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "bmdrop.viewMode") }
    }
    public var sortOrder: BookmarkSortOrder {
        didSet {
            UserDefaults.standard.set(sortOrder.rawValue, forKey: "bmdrop.sortOrder")
            reloadBookmarks()
        }
    }

    public var bookmarks: [Bookmark] = []
    public var collections: [CollectionItem] = []
    public var tags: [TagItem] = []
    /// Nombre de signets qui sont des pages de chaîne YouTube.
    public var channelCount: Int = 0
    public var counts = SidebarCounts()

    public var selectedBookmarkId: String?
    public var selectedBookmarkIds: Set<String> = []
    public var selectionAnchorId: String?
    public var collapsedCollectionIds: Set<String> = [] {
        didSet {
            UserDefaults.standard.set(Array(collapsedCollectionIds).sorted(), forKey: "bmdrop.collapsedCollectionIds")
        }
    }
    public var quickLookBookmark: Bookmark?
    public var downloadingSheetBookmark: Bookmark?
    public var pendingWeblocDraft: WeblocImportDraft?

    public var showInspector: Bool = true
    public var isAddingBookmark: Bool = false
    public var prefilledAddURL: String = ""
    public var isCreatingCollection: Bool = false
    public var editingCollection: CollectionItem?
    public var newSubcollectionParentId: String?
    public var isConfirmingDeleteAllTags: Bool = false
    public var isShowingBrowserImport: Bool = false
    public var isShowingExtensionSetup: Bool = false

    public var enrichingIds: Set<String> = []
    public var archivingIds: Set<String> = []
    public var downloadStates: [String: VideoDownloadProgress] = [:]
    public var downloaderEnvironment: VideoDownloaderEnvironment?
    public var isInstallingYtdlp: Bool = false
    public var isInstallingFFmpeg: Bool = false
    public var toolInstallError: String?
    public var downloadsDirectory: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true) {
        didSet {
            UserDefaults.standard.set(downloadsDirectory.path, forKey: "bmdrop.downloadsDirectory")
        }
    }
    public var defaultDownloadQuality: VideoDownloadQuality = .hd1080 {
        didSet {
            UserDefaults.standard.set(defaultDownloadQuality.rawValue, forKey: "bmdrop.defaultDownloadQuality")
        }
    }
    public var isCheckingHealth: Bool = false
    public var healthCheckedCount: Int = 0
    public var healthTotalCount: Int = 0

    public var toastMessage: String?
    public var errorMessage: String?

    private let metadataFetcher = MetadataFetcher()
    private let articleArchiver = ArticleArchiver()
    private let healthChecker = LinkHealthChecker()
    private let playlistImporter = YouTubePlaylistImporter()
    private var localAPIServer: LocalAPIServer?
    private var notificationObserver: NSObjectProtocol?
    private var toastTask: Task<Void, Never>?
    private var downloadHandles: [String: VideoDownloadHandle] = [:]

    public var selectedBookmark: Bookmark? {
        guard let id = selectedBookmarkId else { return nil }
        return bookmarks.first(where: { $0.id == id })
    }

    public var currentHeaderTitle: String {
        switch selection {
        case .all: return "Tous les signets"
        case .unsorted: return "Non triés"
        case .favorites: return "Favoris"
        case .toWatch: return "À regarder"
        case .videos: return "Vidéos"
        case .articles: return "Articles"
        case .images: return "Images"
        case .broken: return "Liens morts"
        case .trash: return "Corbeille"
        case .collection(let cid):
            return collections.first(where: { $0.id == cid })?.name ?? "Collection"
        case .tag(let name):
            return "#\(name)"
        case .channels:
            return "Chaînes"
        }
    }

    public init() {
        let initialPaths = LibraryPaths.current()
        self.paths = initialPaths
        do {
            self.database = try DatabaseManager(paths: initialPaths)
        } catch {
            let fallback = LibraryPaths(rootDirectory: LibraryPaths.defaultRootDirectory)
            self.paths = fallback
            self.database = try! DatabaseManager(paths: fallback)
            self.errorMessage = error.localizedDescription
        }

        let savedView = UserDefaults.standard.string(forKey: "bmdrop.viewMode") ?? ""
        self.viewMode = BookmarkViewMode(rawValue: savedView) ?? .grid

        let savedSort = UserDefaults.standard.string(forKey: "bmdrop.sortOrder") ?? ""
        self.sortOrder = BookmarkSortOrder(rawValue: savedSort) ?? .newestFirst

        let savedCollapsed = UserDefaults.standard.stringArray(forKey: "bmdrop.collapsedCollectionIds") ?? []
        self.collapsedCollectionIds = Set(savedCollapsed)

        if let savedDownloadsPath = UserDefaults.standard.string(forKey: "bmdrop.downloadsDirectory"),
           !savedDownloadsPath.isEmpty {
            self.downloadsDirectory = URL(fileURLWithPath: savedDownloadsPath, isDirectory: true)
        }
        if let savedQualityRaw = UserDefaults.standard.string(forKey: "bmdrop.defaultDownloadQuality"),
           let savedQuality = VideoDownloadQuality(rawValue: savedQualityRaw) {
            self.defaultDownloadQuality = savedQuality
        }

        ensureImportCollection()
        reloadAll()
        startListeningForExternalChanges()
        startLocalAPIServer()
        checkBrowserExtensionAtLaunch()
        backfillMissingYouTubeDurations()
    }

    private func startLocalAPIServer() {
        let db = self.database
        let server = LocalAPIServer(
            metaProvider: {
                let cols = (try? db.fetchCollections()) ?? []
                let tags = (try? db.fetchTags()) ?? []
                return LocalMetaResponse(
                    collections: LocalMetaResponse.orderedCollectionDTOs(from: cols),
                    tags: tags.map(\.name)
                )
            },
            saveHandler: { [weak self] payload in
                Task { @MainActor [weak self] in
                    self?.addBookmark(
                        rawURL: payload.url,
                        title: payload.title,
                        collectionId: payload.collectionId,
                        tags: payload.tags ?? [],
                        note: payload.note ?? ""
                    )
                }
            }
        )
        server.start()
        self.localAPIServer = server
    }

    private func startListeningForExternalChanges() {
        notificationObserver = DistributedNotificationCenter.default().addObserver(
            forName: NotificationBridge.databaseDidChangeName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bookmarkId = notification.userInfo?["bookmarkId"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.reloadAll()
                if let bookmarkId,
                   let bm = try? self.database.fetchBookmark(id: bookmarkId) {
                    if bm.thumbnailFile == nil {
                        self.enrichBookmarkAsync(bm)
                    }
                    self.showToast("Signet ajouté : \(bm.title)")
                }
            }
        }
    }

    // MARK: - Selection & Drag Helpers

    public func selectBookmark(_ bookmark: Bookmark, commandPressed: Bool, shiftPressed: Bool = false) {
        if shiftPressed {
            let anchorId = selectionAnchorId ?? selectedBookmarkId
            if let anchorId,
               let anchorIdx = bookmarks.firstIndex(where: { $0.id == anchorId }),
               let targetIdx = bookmarks.firstIndex(where: { $0.id == bookmark.id }) {
                let low = min(anchorIdx, targetIdx)
                let high = max(anchorIdx, targetIdx)
                let rangeIds = bookmarks[low...high].map(\.id)
                if commandPressed {
                    if selectedBookmarkIds.isEmpty, let activeId = selectedBookmarkId {
                        selectedBookmarkIds.insert(activeId)
                    }
                    selectedBookmarkIds.formUnion(rangeIds)
                } else {
                    selectedBookmarkIds = Set(rangeIds)
                }
                selectedBookmarkId = bookmark.id
                if selectionAnchorId == nil {
                    selectionAnchorId = anchorId
                }
                return
            }
            // No valid anchor yet: start selection at clicked bookmark
            selectedBookmarkIds = [bookmark.id]
            selectedBookmarkId = bookmark.id
            selectionAnchorId = bookmark.id
            return
        }

        if commandPressed {
            if selectedBookmarkIds.isEmpty, let activeId = selectedBookmarkId {
                selectedBookmarkIds.insert(activeId)
            }
            if selectedBookmarkIds.contains(bookmark.id) {
                selectedBookmarkIds.remove(bookmark.id)
                if selectedBookmarkId == bookmark.id {
                    selectedBookmarkId = selectedBookmarkIds.first
                }
                if selectionAnchorId == bookmark.id {
                    selectionAnchorId = selectedBookmarkId
                }
            } else {
                selectedBookmarkIds.insert(bookmark.id)
                selectedBookmarkId = bookmark.id
                selectionAnchorId = bookmark.id
            }
        } else {
            selectedBookmarkIds = [bookmark.id]
            selectedBookmarkId = bookmark.id
            selectionAnchorId = bookmark.id
        }
    }

    public func clearBookmarkSelection() {
        selectedBookmarkIds.removeAll()
        selectedBookmarkId = nil
        selectionAnchorId = nil
    }

    public func isBookmarkSelected(_ id: String) -> Bool {
        if !selectedBookmarkIds.isEmpty {
            return selectedBookmarkIds.contains(id)
        }
        return selectedBookmarkId == id
    }

    public func dragPayload(for bookmarkId: String) -> String {
        if selectedBookmarkIds.contains(bookmarkId) && selectedBookmarkIds.count > 1 {
            return selectedBookmarkIds.joined(separator: ",")
        }
        return bookmarkId
    }

    private static let collectionDragPrefix = "bmdrop-collection:"

    public func collectionDragPayload(for collectionId: String) -> String {
        Self.collectionDragPrefix + collectionId
    }

    public func parseDraggedCollectionId(_ payload: String) -> String? {
        guard payload.hasPrefix(Self.collectionDragPrefix) else { return nil }
        let id = String(payload.dropFirst(Self.collectionDragPrefix.count))
        return id.isEmpty ? nil : id
    }

    public func parseDroppedIds(_ payload: String) -> [String] {
        guard !payload.hasPrefix(Self.collectionDragPrefix) else { return [] }
        return payload.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    public func batchMove(ids: [String], toCollectionId collectionId: String?) {
        var moved = 0
        for id in ids {
            if var bm = try? database.fetchBookmark(id: id) {
                bm.collectionId = collectionId
                bm.isTrashed = false
                _ = try? database.saveBookmark(bm)
                moved += 1
            }
        }
        if moved > 0 {
            selectedBookmarkIds.removeAll()
            selectionAnchorId = nil
            reloadAll()
            showToast(moved == 1 ? "Signet déplacé" : "\(moved) signets déplacés")
        }
    }

    public func batchAddTag(ids: [String], tag: String) {
        var updated = 0
        for id in ids {
            if var bm = try? database.fetchBookmark(id: id) {
                if !bm.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                    bm.tags.append(tag)
                    _ = try? database.saveBookmark(bm)
                    updated += 1
                }
            }
        }
        if updated > 0 {
            reloadAll()
            showToast("Tag #\(tag) appliqué (\(updated))")
        }
    }

    public func setRating(_ bookmark: Bookmark, rating: Int) {
        var copy = bookmark
        copy.rating = Bookmark.clampedRating(rating)
        updateBookmark(copy)
    }

    public func batchSetRating(ids: [String], rating: Int) {
        let clamped = Bookmark.clampedRating(rating)
        var updated = 0
        for id in ids {
            if var bm = try? database.fetchBookmark(id: id) {
                bm.rating = clamped
                _ = try? database.saveBookmark(bm)
                updated += 1
            }
        }
        if updated > 0 {
            reloadAll()
            let label = clamped == 0 ? "Évaluation retirée" : "Noté \(clamped)/5"
            showToast(updated == 1 ? label : "\(label) (\(updated) signets)")
        }
    }

    public func batchMarkFavorite(ids: [String], favorite: Bool = true) {
        var updated = 0
        for id in ids {
            if var bm = try? database.fetchBookmark(id: id) {
                bm.isFavorite = favorite
                _ = try? database.saveBookmark(bm)
                updated += 1
            }
        }
        if updated > 0 {
            reloadAll()
            if favorite {
                showToast(updated == 1 ? "Ajouté aux favoris" : "\(updated) ajoutés aux favoris")
            } else {
                showToast(updated == 1 ? "Retiré des favoris" : "\(updated) retirés des favoris")
            }
        }
    }

    public func batchMoveToTrash(ids: [String]) {
        var trashed = 0
        for id in ids {
            try? database.moveBookmarkToTrash(id: id)
            trashed += 1
        }
        if trashed > 0 {
            selectedBookmarkIds.removeAll()
            selectionAnchorId = nil
            reloadAll()
            showToast(trashed == 1 ? "Déplacé dans la corbeille" : "\(trashed) signets mis à la corbeille")
        }
    }

    public func batchRestoreFromTrash(ids: [String]) {
        var restored = 0
        for id in ids {
            if (try? database.restoreBookmarkFromTrash(id: id)) != nil {
                restored += 1
            }
        }
        if restored > 0 {
            selectedBookmarkIds.removeAll()
            selectionAnchorId = nil
            reloadAll()
            showToast(restored == 1 ? "Signet restauré" : "\(restored) signets restaurés")
        }
    }

    public func batchDeletePermanently(ids: [String]) {
        var deleted = 0
        for id in ids {
            if let bm = try? database.fetchBookmark(id: id) {
                LocalImageCache.shared.invalidate(url: paths.thumbnailURL(for: bm.thumbnailFile))
            }
            if (try? database.deleteBookmarkPermanently(id: id)) != nil {
                deleted += 1
            }
        }
        if deleted > 0 {
            selectedBookmarkIds.removeAll()
            selectionAnchorId = nil
            reloadAll()
            showToast(deleted == 1 ? "Signet supprimé définitivement" : "\(deleted) signets supprimés définitivement")
        }
    }

    // MARK: - Reloading

    public func reloadAll() {
        do {
            collections = try database.fetchCollections()
            // Ordre alphabétique français : casse ignorée, « é » juste après « e »
            let frenchLocale = Locale(identifier: "fr_FR")
            tags = try database.fetchTags().sorted {
                $0.name.compare($1.name, options: [.caseInsensitive], range: nil, locale: frenchLocale) == .orderedAscending
            }
            channelCount = try database.youTubeChannelBookmarkIds().count
            counts = try database.fetchSidebarCounts()
            reloadBookmarks()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func reloadBookmarks() {
        do {
            bookmarks = try database.fetchBookmarks(
                selection: selection,
                searchQuery: searchQuery,
                sortOrder: sortOrder
            )
            let validIds = Set(bookmarks.map(\.id))
            if !selectedBookmarkIds.isEmpty {
                selectedBookmarkIds = selectedBookmarkIds.intersection(validIds)
            }
            if let anchorId = selectionAnchorId, !validIds.contains(anchorId) {
                selectionAnchorId = nil
            }
            if let selId = selectedBookmarkId, !validIds.contains(selId) {
                selectedBookmarkId = selectedBookmarkIds.first ?? bookmarks.first?.id
            }
            if let ql = quickLookBookmark, let fresh = bookmarks.first(where: { $0.id == ql.id }) {
                quickLookBookmark = fresh
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Bookmark CRUD

    @discardableResult
    public func addBookmark(
        rawURL: String,
        title: String? = nil,
        collectionId: String? = nil,
        tags: [String] = [],
        note: String = ""
    ) -> Bookmark? {
        let normalized = MetadataFetcher.normalizeURLString(rawURL)
        guard URL(string: normalized) != nil else {
            errorMessage = "URL invalide : \(rawURL)"
            return nil
        }

        // Detect YouTube Playlist URL and import all videos into a dedicated collection
        if let playlistID = YouTubePlaylistImporter.extractPlaylistID(from: normalized) {
            importYouTubePlaylistAsync(playlistID: playlistID)
            return nil
        }

        do {
            if var existing = try database.findBookmark(byURL: normalized) {
                if existing.isTrashed {
                    existing.isTrashed = false
                }
                // Titre fourni par l'extension / le partage : il remplace l'ancien
                // (corrige notamment les anciens titres enregistrés avec des « + »).
                if let newTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !newTitle.isEmpty {
                    existing.title = newTitle
                }
                if let collectionId { existing.collectionId = collectionId }
                if !tags.isEmpty {
                    existing.tags = Array(Set(existing.tags + tags))
                }
                if !note.isEmpty {
                    existing.note = existing.note.isEmpty ? note : "\(existing.note)\n\(note)"
                }
                let saved = try database.saveBookmark(existing)
                reloadAll()
                selectedBookmarkId = saved.id
                showToast("Déjà enregistré — fiche mise à jour")
                if saved.thumbnailFile == nil || (saved.isYouTube && saved.durationSeconds == nil) {
                    enrichBookmarkAsync(saved)
                }
                return saved
            }

            let targetCollection: String?
            if let collectionId {
                targetCollection = collectionId
            } else if case .collection(let activeCid) = selection {
                targetCollection = activeCid
            } else {
                targetCollection = nil
            }

            let isYT = MetadataFetcher.extractYouTubeVideoID(from: normalized) != nil
            let cleanTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let initialTitle = cleanTitle.isEmpty ? Bookmark.extractDomain(from: normalized) : cleanTitle

            let bookmark = Bookmark(
                url: normalized,
                title: initialTitle.isEmpty ? normalized : initialTitle,
                note: note,
                mediaType: isYT ? .video : .link,
                collectionId: targetCollection,
                tags: tags
            )
            let saved = try database.saveBookmark(bookmark)
            reloadAll()
            selectedBookmarkId = saved.id
            showToast(isYT ? "Vidéo YouTube ajoutée…" : "Signet enregistré")
            enrichBookmarkAsync(saved)
            return saved
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func updateBookmark(_ bookmark: Bookmark) {
        do {
            try database.saveBookmark(bookmark)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleFavorite(_ bookmark: Bookmark) {
        var copy = bookmark
        copy.isFavorite.toggle()
        updateBookmark(copy)
    }

    public func toggleWatched(_ bookmark: Bookmark) {
        var copy = bookmark
        copy.isWatched.toggle()
        updateBookmark(copy)
        showToast(copy.isWatched ? "Marqué comme vu ✓" : "Remis dans À regarder")
    }

    public func batchMarkWatched(ids: [String], watched: Bool) {
        var updated = 0
        for id in ids {
            if var bm = try? database.fetchBookmark(id: id) {
                bm.isWatched = watched
                _ = try? database.saveBookmark(bm)
                updated += 1
            }
        }
        if updated > 0 {
            reloadAll()
            showToast(watched ? "Marqué(s) vu ✓" : "Remis dans À regarder")
        }
    }

    // MARK: - YouTube Playlist Import

    public func importYouTubePlaylistAsync(playlistID: String) {
        showToast("Importation de la playlist YouTube en cours…")
        let importer = playlistImporter
        let db = database

        Task {
            do {
                let info = try await importer.fetchPlaylist(playlistID: playlistID)
                guard !info.videos.isEmpty else {
                    await MainActor.run { self.showToast("Playlist vide ou privée") }
                    return
                }
                let col = try db.findOrCreateCollection(named: info.title)
                var importedBMs: [Bookmark] = []
                for video in info.videos {
                    if (try? db.findBookmark(byURL: video.watchURL)) != nil { continue }
                    let bm = Bookmark(
                        url: video.watchURL,
                        title: video.title,
                        excerpt: video.author.isEmpty ? "" : "Chaîne YouTube : \(video.author)",
                        author: video.author,
                        mediaType: .video,
                        collectionId: col.id
                    )
                    if let saved = try? db.saveBookmark(bm) {
                        importedBMs.append(saved)
                    }
                }
                let count = importedBMs.count
                let colId = col.id
                let colName = col.name
                await MainActor.run {
                    self.selection = .collection(colId)
                    self.reloadAll()
                    self.showToast("Playlist « \(colName) » : \(count) vidéo(s) importée(s)")
                    for bm in importedBMs {
                        self.enrichBookmarkAsync(bm)
                    }
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "Impossible d'importer la playlist : \(error.localizedDescription)"
                }
            }
        }
    }

    public func moveToCollection(_ bookmark: Bookmark, collectionId: String?) {
        var copy = bookmark
        copy.collectionId = collectionId
        updateBookmark(copy)
        showToast("Déplacé dans la collection")
    }

    public func moveToTrash(_ bookmark: Bookmark) {
        do {
            try database.moveBookmarkToTrash(id: bookmark.id)
            reloadAll()
            showToast("Déplacé dans la corbeille")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func restoreFromTrash(_ bookmark: Bookmark) {
        do {
            try database.restoreBookmarkFromTrash(id: bookmark.id)
            reloadAll()
            showToast("Signet restauré")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deletePermanently(_ bookmark: Bookmark) {
        do {
            LocalImageCache.shared.invalidate(url: paths.thumbnailURL(for: bookmark.thumbnailFile))
            try database.deleteBookmarkPermanently(id: bookmark.id)
            reloadAll()
            showToast("Signet supprimé définitivement")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func emptyTrash() {
        do {
            try database.emptyTrash()
            reloadAll()
            showToast("Corbeille vidée")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func enrichBookmarkAsync(_ bookmark: Bookmark, forceOverwriteTitle: Bool = false) {
        let bmId = bookmark.id
        enrichingIds.insert(bmId)
        let pathsCopy = paths
        let fetcher = metadataFetcher
        let db = database

        Task {
            let meta = await fetcher.fetchAndSave(for: bookmark, paths: pathsCopy)
            await MainActor.run {
                self.enrichingIds.remove(bmId)
                guard var latest = try? db.fetchBookmark(id: bmId) else { return }

                if let newTitle = meta.title, !newTitle.isEmpty {
                    let isPlaceholder = latest.title == latest.domain || latest.title == latest.url
                    if forceOverwriteTitle || isPlaceholder {
                        latest.title = newTitle
                    }
                }
                if let excerpt = meta.excerpt, !excerpt.isEmpty, latest.excerpt.isEmpty {
                    latest.excerpt = excerpt
                }
                if let author = meta.author, !author.isEmpty, latest.author.isEmpty {
                    latest.author = author
                }
                if latest.mediaType == .link && meta.mediaType != .link {
                    latest.mediaType = meta.mediaType
                }
                if let dur = meta.durationSeconds, dur > 0 {
                    latest.durationSeconds = dur
                }
                if let thumb = meta.thumbnailFile {
                    LocalImageCache.shared.invalidate(url: pathsCopy.thumbnailURL(for: thumb))
                    latest.thumbnailFile = thumb
                }
                if let fav = meta.faviconFile {
                    LocalImageCache.shared.invalidate(url: pathsCopy.faviconURL(for: fav))
                    latest.faviconFile = fav
                }

                _ = try? db.saveBookmark(latest)
                self.reloadAll()
            }
        }
    }

    // MARK: - Offline Article Archiving

    public func archiveArticleAsync(_ bookmark: Bookmark) {
        let bmId = bookmark.id
        archivingIds.insert(bmId)
        let archiver = articleArchiver
        let db = database

        Task {
            do {
                let text = try await archiver.fetchReadableText(from: bookmark.url)
                await MainActor.run {
                    self.archivingIds.remove(bmId)
                    guard var latest = try? db.fetchBookmark(id: bmId) else { return }
                    if text.isEmpty {
                        self.showToast("Aucun texte exploitable sur cette page")
                        return
                    }
                    latest.archivedText = text
                    latest.archivedAt = Date()
                    if latest.mediaType == .link {
                        latest.mediaType = .article
                    }
                    _ = try? db.saveBookmark(latest)
                    self.reloadAll()
                    self.showToast("Article archivé hors-ligne et indexé")
                }
            } catch {
                await MainActor.run {
                    self.archivingIds.remove(bmId)
                    self.showToast("Échec de l'archivage hors-ligne")
                }
            }
        }
    }

    // MARK: - Dead-Link Health Check

    public func runLinkHealthCheck() {
        guard !isCheckingHealth else { return }
        let targets = (try? database.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst)) ?? []
        guard !targets.isEmpty else {
            showToast("Aucun signet à vérifier")
            return
        }

        isCheckingHealth = true
        healthCheckedCount = 0
        healthTotalCount = targets.count
        let checker = healthChecker
        let db = database

        Task {
            var brokenFound = 0
            await withTaskGroup(of: LinkHealthResult.self) { group in
                var iterator = targets.makeIterator()
                for _ in 0..<min(6, targets.count) {
                    if let next = iterator.next() {
                        group.addTask { await checker.check(bookmark: next) }
                    }
                }

                while let result = await group.next() {
                    if result.isBroken { brokenFound += 1 }
                    if var bm = try? db.fetchBookmark(id: result.bookmarkId), bm.isBroken != result.isBroken {
                        bm.isBroken = result.isBroken
                        _ = try? db.saveBookmark(bm)
                    }
                    await MainActor.run {
                        self.healthCheckedCount += 1
                    }
                    if let next = iterator.next() {
                        group.addTask { await checker.check(bookmark: next) }
                    }
                }
            }

            let finalBroken = brokenFound
            await MainActor.run {
                self.isCheckingHealth = false
                self.reloadAll()
                if finalBroken == 0 {
                    self.showToast("Vérification terminée : tous les liens sont valides ✓")
                } else {
                    self.showToast("\(finalBroken) lien(s) mort(s) détecté(s)")
                }
            }
        }
    }

    // MARK: - Collections & Tags

    public var importCollection: CollectionItem? {
        collections.first {
            $0.parentId == nil
                && $0.name.compare(WeblocCategorizer.importRootName,
                                   options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    public func isPinnedImportRoot(_ collectionId: String) -> Bool {
        importCollection?.id == collectionId
    }

    private func ensureImportCollection() {
        do {
            // Ancienne collection « Import » : renommée en « Importés » (contenu conservé)
            let roots = try database.fetchCollections().filter { $0.parentId == nil }
            let hasNew = roots.contains {
                $0.name.compare(WeblocCategorizer.importRootName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
            if !hasNew, var legacy = roots.first(where: {
                $0.name.compare(WeblocCategorizer.legacyImportRootName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                legacy.name = WeblocCategorizer.importRootName
                _ = try database.saveCollection(legacy)
            }

            var col = try database.findOrCreateCollection(named: WeblocCategorizer.importRootName, parentId: nil)
            if col.icon == "folder.fill" {
                col.icon = "square.and.arrow.down.fill"
                col.colorHex = "#6366F1"
                _ = try database.saveCollection(col)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func saveCollection(_ collection: CollectionItem) {
        do {
            try database.saveCollection(collection)
            if let parentId = collection.parentId {
                collapsedCollectionIds.remove(parentId)
            }
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteCollection(_ collection: CollectionItem) {
        guard !isPinnedImportRoot(collection.id) else {
            showToast("Le dossier Importés est fixe et ne peut pas être supprimé")
            return
        }
        do {
            if case .collection(let cid) = selection, cid == collection.id {
                selection = .all
            }
            collapsedCollectionIds.remove(collection.id)
            try database.deleteCollection(id: collection.id)
            reloadAll()
            showToast("Collection « \(collection.name) » supprimée")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func moveCollection(id: String, toParentId newParentId: String?) -> Bool {
        guard !isPinnedImportRoot(id) else { return false }
        do {
            let moved = try database.moveCollection(id: id, toParentId: newParentId)
            guard moved else { return false }
            if let newParentId {
                collapsedCollectionIds.remove(newParentId)
            }
            let movedName = collections.first(where: { $0.id == id })?.name ?? "Collection"
            let targetName = newParentId.flatMap { pid in collections.first(where: { $0.id == pid })?.name }
            reloadAll()
            if let targetName {
                showToast("« \(movedName) » déplacée dans « \(targetName) »")
            } else {
                showToast("« \(movedName) » déplacée à la racine")
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func deleteTag(named name: String) {
        do {
            if case .tag(let activeTag) = selection,
               activeTag.caseInsensitiveCompare(name) == .orderedSame {
                selection = .all
            }
            _ = try database.deleteTag(named: name)
            reloadAll()
            showToast("Tag #\(name) supprimé")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteAllTags() {
        do {
            if case .tag = selection {
                selection = .all
            }
            let affected = try database.deleteAllTags()
            reloadAll()
            showToast(affected == 0 ? "Aucun tag à supprimer" : "Tous les tags supprimés (\(affected) signets)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func childCollections(of parentId: String?) -> [CollectionItem] {
        collections.filter { $0.parentId == parentId }
    }

    public func visibleImportCollectionNodes() -> [CollectionRowNode] {
        guard let root = importCollection else { return [] }
        var result: [CollectionRowNode] = []
        appendVisibleNodes(for: root, depth: 0, isPinnedImportRoot: true, into: &result)
        return result
    }

    public func visibleRegularCollectionNodes() -> [CollectionRowNode] {
        let importId = importCollection?.id
        let roots = childCollections(of: nil).filter { $0.id != importId }
        var result: [CollectionRowNode] = []
        for root in roots {
            appendVisibleNodes(for: root, depth: 0, isPinnedImportRoot: false, into: &result)
        }
        return result
    }

    private func appendVisibleNodes(
        for collection: CollectionItem,
        depth: Int,
        isPinnedImportRoot: Bool,
        into result: inout [CollectionRowNode]
    ) {
        let children = childCollections(of: collection.id)
        let hasChildren = !children.isEmpty
        let isCollapsed = isCollectionCollapsed(collection.id)
        result.append(CollectionRowNode(
            collection: collection,
            depth: depth,
            hasChildren: hasChildren,
            isCollapsed: isCollapsed,
            isPinnedImportRoot: isPinnedImportRoot
        ))
        if hasChildren && !isCollapsed {
            for child in children {
                appendVisibleNodes(for: child, depth: depth + 1, isPinnedImportRoot: false, into: &result)
            }
        }
    }

    public func isCollectionCollapsed(_ collectionId: String) -> Bool {
        collapsedCollectionIds.contains(collectionId)
    }

    public func toggleCollectionExpanded(_ collectionId: String) {
        if collapsedCollectionIds.contains(collectionId) {
            collapsedCollectionIds.remove(collectionId)
        } else {
            collapsedCollectionIds.insert(collectionId)
        }
    }

    public func recursiveBookmarkCount(for collectionId: String) -> Int {
        var total = collections.first(where: { $0.id == collectionId })?.bookmarkCount ?? 0
        for child in childCollections(of: collectionId) {
            total += recursiveBookmarkCount(for: child.id)
        }
        return total
    }

    // MARK: - URL Scheme & Clipboard

    public func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "bmdrop", url.host == "add",
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        // « + » = espace (encodage des formulaires, URLSearchParams de l'extension) ;
        // un vrai « + » arrive encodé en %2B.
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        let items = comps.queryItems ?? []
        func value(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }

        guard let target = value("url"), !target.isEmpty else { return }
        let tags = (value("tags") ?? "").split(separator: ",").map { String($0) }
        addBookmark(rawURL: target, title: value("title"), collectionId: value("collection"),
                    tags: tags, note: value("note") ?? "")
    }

    public func clipboardURLString() -> String? {
        guard let str = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: str),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return str
    }

    public func openBookmarkInBrowser(_ bookmark: Bookmark) {
        guard let url = URL(string: bookmark.url) else { return }
        NSWorkspace.shared.open(url)
    }

    public func copyBookmarkURL(_ bookmark: Bookmark) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(bookmark.url, forType: .string)
        showToast("Lien copié dans le presse-papiers")
    }

    // MARK: - Library Location & Import/Export

    public func chooseWeblocFolderToImport() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Scanner les .webloc"
        panel.message = "Choisissez un dossier ou des fichiers .webloc à pré-classer dans Importés."
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            startWeblocScan(from: panel.urls)
        }
    }

    public func startWeblocScan(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        showToast("Scan des liens .webloc en cours…")
        let db = self.database

        Task.detached(priority: .userInitiated) {
            let scanResult = WeblocScanner.scan(urls: urls, database: db)
            let existingContexts = WeblocCategorizer.buildExistingCollectionContexts(from: db)
            let categorizer = WeblocCategorizer()
            let categorized = categorizer.categorize(
                items: scanResult.items,
                existingCollections: existingContexts
            )

            await MainActor.run {
                if categorized.isEmpty {
                    self.showToast("Aucun fichier .webloc valide trouvé dans ce dépôt")
                } else {
                    self.pendingWeblocDraft = WeblocImportDraft(
                        rootName: scanResult.rootName,
                        items: categorized,
                        skippedInvalidCount: scanResult.skippedInvalidCount,
                        existingCollections: existingContexts
                    )
                }
            }
        }
    }

    public func commitWeblocImport(items: [ScannedWebloc], existingCollections: [ExistingCollectionContext]) {
        guard !items.isEmpty else { return }
        do {
            let existingByLower = Dictionary(
                existingCollections.map { ($0.name.lowercased(), $0) },
                uniquingKeysWith: { first, _ in first }
            )

            // 1. Find or create root staging collection "Importés"
            var importCol = try database.findOrCreateCollection(named: WeblocCategorizer.importRootName, parentId: nil)
            if importCol.icon == "folder.fill" {
                importCol.icon = "square.and.arrow.down.fill"
                importCol.colorHex = "#6366F1"
                importCol = try database.saveCollection(importCol)
            }

            // 2. Find or create each validated category under Importés (`Importés > <Catégorie>`)
            var categoryColIds: [String: String] = [:]
            let uniqueCategories = Array(Set(items.map(\.suggestedCategory)))
            for catName in uniqueCategories {
                let matchedExisting = existingByLower[catName.lowercased()]
                var subCol = try database.findOrCreateCollection(named: catName, parentId: importCol.id)
                if let existing = matchedExisting {
                    subCol.icon = existing.icon
                    subCol.colorHex = existing.colorHex
                    subCol = try database.saveCollection(subCol)
                } else if subCol.icon == "folder.fill" && catName != WeblocCategorizer.defaultFallbackCategory {
                    subCol.icon = "sparkles"
                    subCol.colorHex = "#8B5CF6"
                    subCol = try database.saveCollection(subCol)
                }
                categoryColIds[catName] = subCol.id
            }

            // 3. Persist selected bookmarks
            var importedBookmarks: [Bookmark] = []
            for item in items {
                let colId = categoryColIds[item.suggestedCategory] ?? importCol.id
                if var existing = try database.findBookmark(byURL: item.url) {
                    existing.isTrashed = false
                    existing.collectionId = colId
                    let saved = try database.saveBookmark(existing)
                    importedBookmarks.append(saved)
                } else {
                    let bm = Bookmark(
                        url: item.url,
                        title: item.title,
                        domain: item.domain,
                        mediaType: item.mediaType,
                        collectionId: colId,
                        createdAt: item.fileDate,
                        updatedAt: Date()
                    )
                    let saved = try database.saveBookmark(bm)
                    importedBookmarks.append(saved)
                }
            }

            if uniqueCategories.count == 1, let onlyId = categoryColIds.values.first {
                selection = .collection(onlyId)
            } else {
                selection = .collection(importCol.id)
            }
            reloadAll()
            showToast("\(importedBookmarks.count) signet(s) importé(s) dans Importés (\(uniqueCategories.count) catégorie\(uniqueCategories.count > 1 ? "s" : ""))")

            // 4. Throttled background metadata + thumbnail enrichment (max 4 concurrent)
            enrichBatchAsync(importedBookmarks)
        } catch {
            errorMessage = "Échec de l'import .webloc : \(error.localizedDescription)"
        }
    }

    private func enrichBatchAsync(_ targets: [Bookmark]) {
        guard !targets.isEmpty else { return }
        let pathsCopy = self.paths
        let fetcher = self.metadataFetcher
        let db = self.database

        Task {
            await withTaskGroup(of: Void.self) { group in
                var iterator = targets.makeIterator()
                for _ in 0..<min(4, targets.count) {
                    if let next = iterator.next() {
                        group.addTask {
                            await Self.enrichSingleInBackground(next, fetcher: fetcher, db: db, paths: pathsCopy)
                        }
                    }
                }
                while await group.next() != nil {
                    await MainActor.run { self.reloadAll() }
                    if let next = iterator.next() {
                        group.addTask {
                            await Self.enrichSingleInBackground(next, fetcher: fetcher, db: db, paths: pathsCopy)
                        }
                    }
                }
            }
            await MainActor.run { self.reloadAll() }
        }
    }

    private static func enrichSingleInBackground(
        _ bookmark: Bookmark,
        fetcher: MetadataFetcher,
        db: DatabaseManager,
        paths: LibraryPaths
    ) async {
        let meta = await fetcher.fetchAndSave(for: bookmark, paths: paths)
        guard var latest = try? db.fetchBookmark(id: bookmark.id) else { return }
        if let newTitle = meta.title, !newTitle.isEmpty,
           (latest.title == latest.domain || latest.title == latest.url) {
            latest.title = newTitle
        }
        if let excerpt = meta.excerpt, !excerpt.isEmpty, latest.excerpt.isEmpty {
            latest.excerpt = excerpt
        }
        if let author = meta.author, !author.isEmpty, latest.author.isEmpty {
            latest.author = author
        }
        if latest.mediaType == .link && meta.mediaType != .link {
            latest.mediaType = meta.mediaType
        }
        if let dur = meta.durationSeconds, dur > 0 {
            latest.durationSeconds = dur
        }
        if let thumb = meta.thumbnailFile {
            latest.thumbnailFile = thumb
        }
        if let fav = meta.faviconFile {
            latest.faviconFile = fav
        }
        _ = try? db.saveBookmark(latest)
    }

    public func changeLibraryDirectory(to newDir: URL) {
        do {
            try LibraryPaths.saveCustomRootDirectory(newDir)
            let newPaths = LibraryPaths(rootDirectory: newDir)
            let newDB = try DatabaseManager(paths: newPaths)
            self.paths = newPaths
            self.database = newDB
            ensureImportCollection()
            localAPIServer?.stop()
            localAPIServer = nil
            startLocalAPIServer()
            reloadAll()
            showToast("Bibliothèque déplacée vers \(newDir.lastPathComponent)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func revealLibraryInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([paths.databaseURL])
    }

    /// Importe les signets d'un navigateur dans une collection à son nom,
    /// puis récupère vignettes et métadonnées en arrière-plan.
    @discardableResult
    public func importFromBrowser(_ source: BrowserBookmarkSource) -> Bool {
        do {
            let tree = try BrowserBookmarkImporter.loadTree(from: source)
            let result = try BrowserBookmarkImporter.importTree(
                tree,
                rootCollectionName: source.displayName,
                into: database
            )
            if let rootId = result.rootCollectionId, result.summary.importedBookmarks > 0 {
                selection = .collection(rootId)
            }
            reloadAll()
            let s = result.summary
            showToast("\(source.displayName) : \(s.importedBookmarks) importé(s), \(s.skippedDuplicates) déjà présent(s)")
            enrichBatchAsync(result.importedBookmarks)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Récupère silencieusement la durée des vidéos YouTube existantes qui n'en ont pas encore.
    private func backfillMissingYouTubeDurations() {
        let candidates: [(id: String, videoID: String)] = ((try? database.fetchBookmarks(
            selection: .all,
            searchQuery: "",
            sortOrder: .newestFirst
        )) ?? []).compactMap { bm in
            guard bm.durationSeconds == nil,
                  bm.isYouTube,
                  let vid = MetadataFetcher.extractYouTubeVideoID(from: bm.url) else {
                return nil
            }
            return (bm.id, vid)
        }
        guard !candidates.isEmpty else { return }

        let fetcher = self.metadataFetcher
        let db = self.database
        Task.detached(priority: .utility) {
            var updatedAny = false
            for (bmId, videoID) in candidates {
                if let dur = await fetcher.fetchYouTubeDurationSeconds(videoID: videoID), dur > 0 {
                    if var latest = try? db.fetchBookmark(id: bmId), latest.durationSeconds == nil {
                        latest.durationSeconds = dur
                        _ = try? db.saveBookmark(latest)
                        updatedAny = true
                    }
                }
            }
            if updatedAny {
                await MainActor.run { [weak self] in
                    self?.reloadAll()
                }
            }
        }
    }

    // MARK: - Téléchargement vidéo HD (yt-dlp + ffmpeg)

    public func refreshDownloaderEnvironment() {
        Task.detached(priority: .utility) {
            let env = VideoDownloader.detectEnvironment()
            await MainActor.run { [weak self] in
                self?.downloaderEnvironment = env
            }
        }
    }

    public func installManagedYtdlp() {
        guard !isInstallingYtdlp else { return }
        isInstallingYtdlp = true
        toolInstallError = nil

        Task {
            do {
                _ = try await VideoDownloader.installManagedYtdlp()
                let env = await Task.detached(priority: .userInitiated) {
                    VideoDownloader.detectEnvironment()
                }.value
                self.downloaderEnvironment = env
                self.isInstallingYtdlp = false
                self.showToast("yt-dlp installé (\(env.ytdlp.version ?? "OK"))")
            } catch {
                self.isInstallingYtdlp = false
                self.toolInstallError = error.localizedDescription
            }
        }
    }

    public func installOrUpgradeFFmpeg() {
        guard !isInstallingFFmpeg else { return }
        isInstallingFFmpeg = true
        toolInstallError = nil

        Task {
            do {
                try await VideoDownloader.installOrUpgradeFFmpegViaHomebrew()
                let env = await Task.detached(priority: .userInitiated) {
                    VideoDownloader.detectEnvironment()
                }.value
                self.downloaderEnvironment = env
                self.isInstallingFFmpeg = false
                self.showToast("ffmpeg installé (\(env.ffmpeg.version ?? "OK"))")
            } catch {
                self.isInstallingFFmpeg = false
                self.toolInstallError = error.localizedDescription
            }
        }
    }

    public func downloadVideo(
        _ bookmark: Bookmark,
        quality: VideoDownloadQuality? = nil,
        outputDirectory: URL? = nil
    ) {
        let chosenQuality = quality ?? defaultDownloadQuality
        let bookmarkId = bookmark.id
        let url = bookmark.url
        let targetDir = outputDirectory ?? downloadsDirectory

        if let active = downloadStates[bookmarkId],
           active.phase == .starting || active.phase == .downloading || active.phase == .merging {
            return
        }

        let handle = VideoDownloadHandle()
        downloadHandles[bookmarkId] = handle
        downloadStates[bookmarkId] = VideoDownloadProgress(phase: .starting)

        Task {
            let env = await Task.detached(priority: .userInitiated) {
                VideoDownloader.detectEnvironment()
            }.value
            self.downloaderEnvironment = env

            guard env.ytdlp.isInstalled else {
                self.downloadHandles.removeValue(forKey: bookmarkId)
                self.downloadStates.removeValue(forKey: bookmarkId)
                let cmd = env.recommendedBrewCommand ?? "brew install yt-dlp ffmpeg"
                self.errorMessage = "yt-dlp n'est pas installé sur ce Mac. Ouvrez Réglages > Téléchargements ou exécutez dans le Terminal :\n\n\(cmd)"
                return
            }

            if !env.ffmpeg.isInstalled {
                self.showToast("ffmpeg absent : la qualité HD peut être limitée (installez-le via Réglages > Téléchargements)")
            }

            do {
                let finalURL = try await VideoDownloader.download(
                    url: url,
                    quality: chosenQuality,
                    outputDirectory: targetDir,
                    handle: handle
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.downloadStates[bookmarkId] = progress
                    }
                }
                self.downloadHandles.removeValue(forKey: bookmarkId)
                self.downloadStates[bookmarkId] = VideoDownloadProgress(
                    phase: .finished,
                    fraction: 1.0,
                    outputPath: finalURL.path
                )
                self.showToast("Téléchargé : \(finalURL.lastPathComponent)")
            } catch VideoDownloadError.cancelled {
                self.downloadHandles.removeValue(forKey: bookmarkId)
                self.downloadStates.removeValue(forKey: bookmarkId)
                self.showToast("Téléchargement annulé")
            } catch {
                self.downloadHandles.removeValue(forKey: bookmarkId)
                self.downloadStates[bookmarkId] = VideoDownloadProgress(
                    phase: .failed,
                    errorMessage: error.localizedDescription
                )
                self.errorMessage = "Échec du téléchargement : \(error.localizedDescription)"
            }
        }
    }

    public func cancelVideoDownload(bookmarkId: String) {
        downloadHandles[bookmarkId]?.cancel()
        downloadHandles.removeValue(forKey: bookmarkId)
        downloadStates.removeValue(forKey: bookmarkId)
    }

    public func revealDownloadedFile(for bookmarkId: String) {
        guard let path = downloadStates[bookmarkId]?.outputPath else {
            revealDownloadsDirectoryInFinder()
            return
        }
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            revealDownloadsDirectoryInFinder()
        }
    }

    public func revealDownloadsDirectoryInFinder() {
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(downloadsDirectory)
    }

    public func copyToPasteboard(_ text: String, toast: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast(toast)
    }

    // MARK: - Extension navigateur

    public static let extensionPromptDisabledKey = "bmdrop.extensionPrompt.disabled"

    /// Dossier `browser-extension` embarqué dans BMDrop.app (copié par build_app.sh).
    public static var bundledExtensionURL: URL? {
        Bundle.main.url(forResource: "browser-extension", withExtension: nil)
    }

    /// Au lancement : met à jour l'extension déjà installée si l'app en embarque une autre
    /// version, puis propose l'installation si aucun navigateur Chromium ne l'a.
    private func checkBrowserExtensionAtLaunch() {
        if let bundled = Self.bundledExtensionURL {
            BrowserExtensionManager.refreshInstalledFolderIfNeeded(from: bundled)
        }
        guard !UserDefaults.standard.bool(forKey: Self.extensionPromptDisabledKey) else { return }
        let statuses = BrowserExtensionManager.statuses()
        if !statuses.isEmpty && !statuses.contains(where: \.isInstalledSomewhere) {
            isShowingExtensionSetup = true
        }
    }

    public func importFile(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let summary: ImportSummary
            if url.pathExtension.lowercased() == "json" {
                summary = try ImportExportService.importJSON(data: data, into: database)
            } else {
                let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                summary = try ImportExportService.importNetscapeHTML(html, into: database)
            }
            reloadAll()
            showToast("\(summary.importedBookmarks) importé(s), \(summary.skippedDuplicates) doublon(s)")
        } catch {
            errorMessage = "Échec de l'import : \(error.localizedDescription)"
        }
    }

    public func exportJSON(to url: URL) {
        do {
            let data = try ImportExportService.exportJSON(database: database)
            try data.write(to: url, options: .atomic)
            showToast("Export JSON réussi")
        } catch {
            errorMessage = "Échec de l'export JSON : \(error.localizedDescription)"
        }
    }

    public func exportHTML(to url: URL) {
        do {
            let html = try ImportExportService.exportNetscapeHTML(database: database)
            try html.write(to: url, atomically: true, encoding: .utf8)
            showToast("Export HTML réussi")
        } catch {
            errorMessage = "Échec de l'export HTML : \(error.localizedDescription)"
        }
    }

    public func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }
}
