import Foundation
import SQLite3

public enum DatabaseError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case executeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "Impossible d'ouvrir la base SQLite : \(msg)"
        case .prepareFailed(let msg): return "Erreur de requête SQLite : \(msg)"
        case .executeFailed(let msg): return "Échec d'exécution SQLite : \(msg)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thread-safe SQLite3 + FTS5 local persistence layer for BMDrop.
public final class DatabaseManager: @unchecked Sendable {
    public let paths: LibraryPaths
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()

    public init(paths: LibraryPaths = .current()) throws {
        self.paths = paths
        try paths.ensureDirectoriesExist()
        try openAndMigrate()
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
        }
        lock.unlock()
    }

    private func openAndMigrate() throws {
        lock.lock()
        defer { lock.unlock() }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(paths.databaseURL.path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Erreur inconnue"
            if let handle { sqlite3_close(handle) }
            throw DatabaseError.openFailed(msg)
        }
        self.db = handle

        try executeRaw("PRAGMA journal_mode = WAL;")
        try executeRaw("PRAGMA foreign_keys = ON;")
        try executeRaw("PRAGMA busy_timeout = 5000;")

        try executeRaw("""
            CREATE TABLE IF NOT EXISTS collections (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                parent_id TEXT REFERENCES collections(id) ON DELETE SET NULL,
                icon TEXT NOT NULL DEFAULT 'folder.fill',
                color_hex TEXT NOT NULL DEFAULT '#3B82F6',
                sort_order INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS bookmarks (
                id TEXT PRIMARY KEY,
                url TEXT NOT NULL,
                title TEXT NOT NULL,
                excerpt TEXT NOT NULL DEFAULT '',
                note TEXT NOT NULL DEFAULT '',
                domain TEXT NOT NULL DEFAULT '',
                author TEXT NOT NULL DEFAULT '',
                media_type TEXT NOT NULL DEFAULT 'link',
                collection_id TEXT REFERENCES collections(id) ON DELETE SET NULL,
                thumbnail_file TEXT,
                favicon_file TEXT,
                is_favorite INTEGER NOT NULL DEFAULT 0,
                is_trashed INTEGER NOT NULL DEFAULT 0,
                is_broken INTEGER NOT NULL DEFAULT 0,
                is_watched INTEGER NOT NULL DEFAULT 0,
                duration_seconds INTEGER,
                archived_text TEXT NOT NULL DEFAULT '',
                archived_at REAL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL,
                rating INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS tags (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL UNIQUE COLLATE NOCASE
            );

            CREATE TABLE IF NOT EXISTS bookmark_tags (
                bookmark_id TEXT NOT NULL REFERENCES bookmarks(id) ON DELETE CASCADE,
                tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                PRIMARY KEY (bookmark_id, tag_id)
            );

            CREATE VIRTUAL TABLE IF NOT EXISTS bookmarks_fts USING fts5(
                bookmark_id UNINDEXED,
                title,
                url,
                domain,
                excerpt,
                note,
                author,
                tags_text,
                archived_text,
                tokenize='unicode61 remove_diacritics 2'
            );

            CREATE INDEX IF NOT EXISTS idx_bookmarks_collection ON bookmarks(collection_id);
            CREATE INDEX IF NOT EXISTS idx_bookmarks_trashed ON bookmarks(is_trashed);
            CREATE INDEX IF NOT EXISTS idx_bookmarks_created ON bookmarks(created_at DESC);
            CREATE INDEX IF NOT EXISTS idx_bookmarks_url ON bookmarks(url);
        """)

        try migrateIfNeeded()
    }

    private func migrateIfNeeded() throws {
        // Remove obsolete legacy table if present
        try executeRaw("DROP TABLE IF EXISTS auto_rules;")

        let existingCols = try tableColumns("bookmarks")
        if !existingCols.contains("is_broken") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN is_broken INTEGER NOT NULL DEFAULT 0;")
        }
        if !existingCols.contains("is_watched") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN is_watched INTEGER NOT NULL DEFAULT 0;")
        }
        if !existingCols.contains("duration_seconds") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN duration_seconds INTEGER;")
        }
        if !existingCols.contains("archived_text") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN archived_text TEXT NOT NULL DEFAULT '';")
        }
        if !existingCols.contains("archived_at") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN archived_at REAL;")
        }
        if !existingCols.contains("rating") {
            try executeRaw("ALTER TABLE bookmarks ADD COLUMN rating INTEGER NOT NULL DEFAULT 0;")
        }

        let ftsCols = try tableColumns("bookmarks_fts")
        if !ftsCols.contains("archived_text") {
            try executeRaw("DROP TABLE IF EXISTS bookmarks_fts;")
            try executeRaw("""
                CREATE VIRTUAL TABLE bookmarks_fts USING fts5(
                    bookmark_id UNINDEXED,
                    title,
                    url,
                    domain,
                    excerpt,
                    note,
                    author,
                    tags_text,
                    archived_text,
                    tokenize='unicode61 remove_diacritics 2'
                );
            """)
            let all = try fetchAllBookmarksRaw()
            for bm in all {
                try syncFTS(for: bm)
            }
        }
    }

    private func tableColumns(_ table: String) throws -> Set<String> {
        let stmt = try prepare("PRAGMA table_info(\(table));")
        defer { sqlite3_finalize(stmt) }
        var names = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            names.insert(columnString(stmt, index: 1))
        }
        return names
    }

    private func fetchAllBookmarksRaw() throws -> [Bookmark] {
        let stmt = try prepare("""
            SELECT id, url, title, excerpt, note, domain, author, media_type,
                   collection_id, thumbnail_file, favicon_file, is_favorite, is_trashed,
                   is_broken, is_watched, duration_seconds, archived_text, archived_at,
                   created_at, updated_at, rating
            FROM bookmarks;
        """)
        defer { sqlite3_finalize(stmt) }
        var items: [Bookmark] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(try hydrateBookmark(from: stmt))
        }
        return items
    }

    // MARK: - Low-level helpers

    private func executeRaw(_ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? currentError()
            sqlite3_free(errMsg)
            throw DatabaseError.executeFailed(msg)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK {
            throw DatabaseError.prepareFailed("\(currentError()) — SQL: \(sql)")
        }
        return stmt!
    }

    private func currentError() -> String {
        guard let db else { return "DB fermée" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnString(_ stmt: OpaquePointer, index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    private func columnOptionalString(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    // MARK: - Collections

    public func fetchCollections() throws -> [CollectionItem] {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
            SELECT c.id, c.name, c.parent_id, c.icon, c.color_hex, c.sort_order, c.created_at, c.updated_at,
                   (SELECT COUNT(*) FROM bookmarks b WHERE b.collection_id = c.id AND b.is_trashed = 0) AS cnt
            FROM collections c
            ORDER BY c.sort_order ASC, c.name COLLATE NOCASE ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        var items: [CollectionItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let item = CollectionItem(
                id: columnString(stmt, index: 0),
                name: columnString(stmt, index: 1),
                parentId: columnOptionalString(stmt, index: 2),
                icon: columnString(stmt, index: 3),
                colorHex: columnString(stmt, index: 4),
                sortOrder: Int(sqlite3_column_int(stmt, 5)),
                bookmarkCount: Int(sqlite3_column_int(stmt, 8)),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6)),
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7))
            )
            items.append(item)
        }
        return items
    }

    @discardableResult
    public func saveCollection(_ collection: CollectionItem) throws -> CollectionItem {
        lock.lock()
        defer { lock.unlock() }

        var updated = collection
        updated.updatedAt = Date()

        let sql = """
            INSERT INTO collections (id, name, parent_id, icon, color_hex, sort_order, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                parent_id = excluded.parent_id,
                icon = excluded.icon,
                color_hex = excluded.color_hex,
                sort_order = excluded.sort_order,
                updated_at = excluded.updated_at;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: updated.id)
        bindText(stmt, index: 2, value: updated.name)
        bindText(stmt, index: 3, value: updated.parentId)
        bindText(stmt, index: 4, value: updated.icon)
        bindText(stmt, index: 5, value: updated.colorHex)
        sqlite3_bind_int(stmt, 6, Int32(updated.sortOrder))
        sqlite3_bind_double(stmt, 7, updated.createdAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 8, updated.updatedAt.timeIntervalSince1970)

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
        return updated
    }

    public func deleteCollection(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("DELETE FROM collections WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
    }

    /// Moves a collection under another collection (`newParentId`) or back to the root (`nil`).
    /// Returns `false` if the move is a no-op, targets a missing collection, or would create a hierarchy cycle.
    @discardableResult
    public func moveCollection(id: String, toParentId newParentId: String?) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let all = try fetchCollections()
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        guard var source = byId[id] else { return false }
        if source.parentId == newParentId { return false }

        if let targetId = newParentId {
            if targetId == id { return false }
            guard byId[targetId] != nil else { return false }

            // Walk upward from target to guarantee target is not a descendant of source.
            var cursor: String? = targetId
            var visited: Set<String> = []
            while let cur = cursor {
                if cur == id { return false }
                if !visited.insert(cur).inserted { break }
                cursor = byId[cur]?.parentId
            }
        }

        source.parentId = newParentId
        _ = try saveCollection(source)
        return true
    }

    public func findOrCreateCollection(named name: String, parentId: String? = nil) throws -> CollectionItem {
        lock.lock()
        defer { lock.unlock() }

        let existing = try fetchCollections().first {
            $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                && $0.parentId == parentId
        }
        if let existing { return existing }
        let created = CollectionItem(name: name, parentId: parentId)
        return try saveCollection(created)
    }

    // MARK: - Bookmarks

    public func findBookmark(byURL url: String) throws -> Bookmark? {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("""
            SELECT id, url, title, excerpt, note, domain, author, media_type,
                   collection_id, thumbnail_file, favicon_file, is_favorite, is_trashed,
                   is_broken, is_watched, duration_seconds, archived_text, archived_at,
                   created_at, updated_at, rating
            FROM bookmarks
            WHERE url = ?
            LIMIT 1;
        """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: url)

        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return try hydrateBookmark(from: stmt)
    }

    public func fetchBookmark(id: String) throws -> Bookmark? {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("""
            SELECT id, url, title, excerpt, note, domain, author, media_type,
                   collection_id, thumbnail_file, favicon_file, is_favorite, is_trashed,
                   is_broken, is_watched, duration_seconds, archived_text, archived_at,
                   created_at, updated_at, rating
            FROM bookmarks
            WHERE id = ?
            LIMIT 1;
        """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id)

        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return try hydrateBookmark(from: stmt)
    }

    @discardableResult
    public func saveBookmark(_ bookmark: Bookmark) throws -> Bookmark {
        lock.lock()
        defer { lock.unlock() }

        var item = bookmark
        item.updatedAt = Date()
        if item.domain.isEmpty {
            item.domain = Bookmark.extractDomain(from: item.url)
        }
        item.tags = normalizeTags(item.tags)
        item.rating = Bookmark.clampedRating(item.rating)

        try executeRaw("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let sql = """
                INSERT INTO bookmarks (
                    id, url, title, excerpt, note, domain, author, media_type,
                    collection_id, thumbnail_file, favicon_file, is_favorite, is_trashed,
                    is_broken, is_watched, duration_seconds, archived_text, archived_at,
                    created_at, updated_at, rating
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    url = excluded.url,
                    title = excluded.title,
                    excerpt = excluded.excerpt,
                    note = excluded.note,
                    domain = excluded.domain,
                    author = excluded.author,
                    media_type = excluded.media_type,
                    collection_id = excluded.collection_id,
                    thumbnail_file = excluded.thumbnail_file,
                    favicon_file = excluded.favicon_file,
                    is_favorite = excluded.is_favorite,
                    is_trashed = excluded.is_trashed,
                    is_broken = excluded.is_broken,
                    is_watched = excluded.is_watched,
                    duration_seconds = excluded.duration_seconds,
                    archived_text = excluded.archived_text,
                    archived_at = excluded.archived_at,
                    updated_at = excluded.updated_at,
                    rating = excluded.rating;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }

            bindText(stmt, index: 1, value: item.id)
            bindText(stmt, index: 2, value: item.url)
            bindText(stmt, index: 3, value: item.title)
            bindText(stmt, index: 4, value: item.excerpt)
            bindText(stmt, index: 5, value: item.note)
            bindText(stmt, index: 6, value: item.domain)
            bindText(stmt, index: 7, value: item.author)
            bindText(stmt, index: 8, value: item.mediaType.rawValue)
            bindText(stmt, index: 9, value: item.collectionId)
            bindText(stmt, index: 10, value: item.thumbnailFile)
            bindText(stmt, index: 11, value: item.faviconFile)
            sqlite3_bind_int(stmt, 12, item.isFavorite ? 1 : 0)
            sqlite3_bind_int(stmt, 13, item.isTrashed ? 1 : 0)
            sqlite3_bind_int(stmt, 14, item.isBroken ? 1 : 0)
            sqlite3_bind_int(stmt, 15, item.isWatched ? 1 : 0)
            if let dur = item.durationSeconds {
                sqlite3_bind_int(stmt, 16, Int32(dur))
            } else {
                sqlite3_bind_null(stmt, 16)
            }
            bindText(stmt, index: 17, value: item.archivedText)
            if let archAt = item.archivedAt {
                sqlite3_bind_double(stmt, 18, archAt.timeIntervalSince1970)
            } else {
                sqlite3_bind_null(stmt, 18)
            }
            sqlite3_bind_double(stmt, 19, item.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 20, item.updatedAt.timeIntervalSince1970)
            sqlite3_bind_int(stmt, 21, Int32(item.rating))

            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw DatabaseError.executeFailed(currentError())
            }

            try replaceTags(for: item.id, tags: item.tags)
            try syncFTS(for: item)
            try executeRaw("COMMIT;")
        } catch {
            try? executeRaw("ROLLBACK;")
            throw error
        }
        return item
    }

    public func moveBookmarkToTrash(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("UPDATE bookmarks SET is_trashed = 1, updated_at = ? WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
        bindText(stmt, index: 2, value: id)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
    }

    public func restoreBookmarkFromTrash(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("UPDATE bookmarks SET is_trashed = 0, updated_at = ? WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
        bindText(stmt, index: 2, value: id)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
    }

    public func deleteBookmarkPermanently(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let existing = try fetchBookmark(id: id)

        try executeRaw("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let delFTS = try prepare("DELETE FROM bookmarks_fts WHERE bookmark_id = ?;")
            defer { sqlite3_finalize(delFTS) }
            bindText(delFTS, index: 1, value: id)
            sqlite3_step(delFTS)

            let delBM = try prepare("DELETE FROM bookmarks WHERE id = ?;")
            defer { sqlite3_finalize(delBM) }
            bindText(delBM, index: 1, value: id)
            guard sqlite3_step(delBM) == SQLITE_DONE else {
                throw DatabaseError.executeFailed(currentError())
            }

            try cleanupOrphanTags()
            try executeRaw("COMMIT;")
        } catch {
            try? executeRaw("ROLLBACK;")
            throw error
        }

        if let thumb = existing?.thumbnailFile,
           let thumbURL = paths.thumbnailURL(for: thumb) {
            try? FileManager.default.removeItem(at: thumbURL)
        }
    }

    public func emptyTrash() throws {
        lock.lock()
        defer { lock.unlock() }

        let trashed = try fetchBookmarks(selection: .trash, searchQuery: "", sortOrder: .newestFirst)
        for item in trashed {
            try deleteBookmarkPermanently(id: item.id)
        }
    }

    public func fetchBookmarks(
        selection: SidebarSelection,
        searchQuery: String,
        sortOrder: BookmarkSortOrder
    ) throws -> [Bookmark] {
        lock.lock()
        defer { lock.unlock() }

        var clauses: [String] = []
        var bindings: [String] = []
        var joins = ""

        switch selection {
        case .all:
            clauses.append("b.is_trashed = 0")
        case .unsorted:
            clauses.append("b.is_trashed = 0 AND b.collection_id IS NULL")
        case .favorites:
            clauses.append("b.is_trashed = 0 AND b.is_favorite = 1")
        case .toWatch:
            clauses.append("b.is_trashed = 0 AND b.media_type = 'video' AND b.is_watched = 0")
        case .videos:
            clauses.append("b.is_trashed = 0 AND b.media_type = 'video'")
        case .articles:
            clauses.append("b.is_trashed = 0 AND b.media_type = 'article'")
        case .images:
            clauses.append("b.is_trashed = 0 AND b.media_type = 'image'")
        case .broken:
            clauses.append("b.is_trashed = 0 AND b.is_broken = 1")
        case .trash:
            clauses.append("b.is_trashed = 1")
        case .collection(let cid):
            clauses.append("""
                b.is_trashed = 0 AND b.collection_id IN (
                    WITH RECURSIVE sub(id) AS (
                        SELECT ?
                        UNION ALL
                        SELECT c.id FROM collections c INNER JOIN sub s ON c.parent_id = s.id
                    )
                    SELECT id FROM sub
                )
            """)
            bindings.append(cid)
        case .tag(let tagName):
            joins += """
                INNER JOIN bookmark_tags bt ON bt.bookmark_id = b.id
                INNER JOIN tags t ON t.id = bt.tag_id
            """
            clauses.append("b.is_trashed = 0 AND LOWER(t.name) = LOWER(?)")
            bindings.append(tagName)
        case .channels:
            let ids = try youTubeChannelBookmarkIds()
            if ids.isEmpty {
                clauses.append("0")
            } else {
                clauses.append("b.is_trashed = 0 AND b.id IN (" + Array(repeating: "?", count: ids.count).joined(separator: ",") + ")")
                bindings.append(contentsOf: ids)
            }
        }

        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            if let ftsExpr = buildFTSQuery(trimmedQuery) {
                joins += " INNER JOIN bookmarks_fts fts ON fts.bookmark_id = b.id"
                clauses.append("bookmarks_fts MATCH ?")
                bindings.append(ftsExpr)
            }
        }

        let orderSQL: String
        switch sortOrder {
        case .newestFirst:
            orderSQL = "b.created_at DESC"
        case .oldestFirst:
            orderSQL = "b.created_at ASC"
        case .ratingDescending:
            orderSQL = "b.rating DESC, b.created_at DESC"
        case .durationAscending:
            orderSQL = "CASE WHEN b.duration_seconds IS NULL OR b.duration_seconds <= 0 THEN 1 ELSE 0 END ASC, b.duration_seconds ASC, b.created_at DESC"
        case .durationDescending:
            orderSQL = "CASE WHEN b.duration_seconds IS NULL OR b.duration_seconds <= 0 THEN 1 ELSE 0 END ASC, b.duration_seconds DESC, b.created_at DESC"
        case .titleAscending:
            orderSQL = "b.title COLLATE NOCASE ASC"
        case .domainAscending:
            orderSQL = "b.domain COLLATE NOCASE ASC, b.created_at DESC"
        }

        let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let sql = """
            SELECT b.id, b.url, b.title, b.excerpt, b.note, b.domain, b.author, b.media_type,
                   b.collection_id, b.thumbnail_file, b.favicon_file, b.is_favorite, b.is_trashed,
                   b.is_broken, b.is_watched, b.duration_seconds, b.archived_text, b.archived_at,
                   b.created_at, b.updated_at, b.rating
            FROM bookmarks b
            \(joins)
            \(whereSQL)
            ORDER BY \(orderSQL);
        """

        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        for (idx, value) in bindings.enumerated() {
            bindText(stmt, index: Int32(idx + 1), value: value)
        }

        var results: [Bookmark] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(try hydrateBookmark(from: stmt))
        }
        return results
    }

    public func fetchSidebarCounts() throws -> SidebarCounts {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
            SELECT
                SUM(CASE WHEN is_trashed = 0 THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND collection_id IS NULL THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND is_favorite = 1 THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND media_type = 'video' AND is_watched = 0 THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND media_type = 'video' THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND media_type = 'article' THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND media_type = 'image' THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 0 AND is_broken = 1 THEN 1 ELSE 0 END),
                SUM(CASE WHEN is_trashed = 1 THEN 1 ELSE 0 END)
            FROM bookmarks;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW else { return SidebarCounts() }
        return SidebarCounts(
            all: Int(sqlite3_column_int(stmt, 0)),
            unsorted: Int(sqlite3_column_int(stmt, 1)),
            favorites: Int(sqlite3_column_int(stmt, 2)),
            toWatch: Int(sqlite3_column_int(stmt, 3)),
            videos: Int(sqlite3_column_int(stmt, 4)),
            articles: Int(sqlite3_column_int(stmt, 5)),
            images: Int(sqlite3_column_int(stmt, 6)),
            broken: Int(sqlite3_column_int(stmt, 7)),
            trash: Int(sqlite3_column_int(stmt, 8))
        )
    }

    /// Identifiants des signets (non supprimés) qui sont des pages de chaîne YouTube.
    public func youTubeChannelBookmarkIds() throws -> [String] {
        lock.lock()
        defer { lock.unlock() }

        let stmt = try prepare("""
            SELECT id, url FROM bookmarks
            WHERE is_trashed = 0
              AND (LOWER(domain) LIKE '%youtube.com%');
        """)
        defer { sqlite3_finalize(stmt) }

        var ids: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if YouTubeChannelResolver.isChannelURL(columnString(stmt, index: 1)) {
                ids.append(columnString(stmt, index: 0))
            }
        }
        return ids
    }

    public func fetchTags() throws -> [TagItem] {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
            SELECT t.name, COUNT(bt.bookmark_id) AS cnt
            FROM tags t
            INNER JOIN bookmark_tags bt ON bt.tag_id = t.id
            INNER JOIN bookmarks b ON b.id = bt.bookmark_id
            WHERE b.is_trashed = 0
            GROUP BY t.id
            HAVING cnt > 0
            ORDER BY cnt DESC, t.name COLLATE NOCASE ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        var tags: [TagItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            tags.append(TagItem(
                name: columnString(stmt, index: 0),
                count: Int(sqlite3_column_int(stmt, 1))
            ))
        }
        return tags
    }

    /// Supprime tous les tags de la bibliothèque et resynchronise l'index FTS5.
    /// Renvoie le nombre de signets qui avaient au moins un tag.
    @discardableResult
    public func deleteAllTags() throws -> Int {
        lock.lock()
        defer { lock.unlock() }

        var affectedIds: [String] = []
        let selectStmt = try prepare("SELECT DISTINCT bookmark_id FROM bookmark_tags;")
        defer { sqlite3_finalize(selectStmt) }
        while sqlite3_step(selectStmt) == SQLITE_ROW {
            affectedIds.append(columnString(selectStmt, index: 0))
        }

        try executeRaw("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try executeRaw("DELETE FROM bookmark_tags;")
            try executeRaw("DELETE FROM tags;")
            for bookmarkId in affectedIds {
                if let bm = try fetchBookmark(id: bookmarkId) {
                    try syncFTS(for: bm)
                }
            }
            try executeRaw("COMMIT;")
        } catch {
            try? executeRaw("ROLLBACK;")
            throw error
        }
        return affectedIds.count
    }

    /// Deletes a tag globally (case-insensitive), detaches it from all bookmarks via CASCADE,
    /// and re-synchronizes the FTS5 index for every affected bookmark.
    @discardableResult
    public func deleteTag(named name: String) throws -> Int {
        lock.lock()
        defer { lock.unlock() }

        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !cleaned.isEmpty else { return 0 }

        var affectedIds: [String] = []
        let selectStmt = try prepare("""
            SELECT DISTINCT bt.bookmark_id
            FROM bookmark_tags bt
            INNER JOIN tags t ON t.id = bt.tag_id
            WHERE LOWER(t.name) = LOWER(?);
        """)
        defer { sqlite3_finalize(selectStmt) }
        bindText(selectStmt, index: 1, value: cleaned)
        while sqlite3_step(selectStmt) == SQLITE_ROW {
            affectedIds.append(columnString(selectStmt, index: 0))
        }

        try executeRaw("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let delStmt = try prepare("DELETE FROM tags WHERE LOWER(name) = LOWER(?);")
            defer { sqlite3_finalize(delStmt) }
            bindText(delStmt, index: 1, value: cleaned)
            guard sqlite3_step(delStmt) == SQLITE_DONE else {
                throw DatabaseError.executeFailed(currentError())
            }

            for bookmarkId in affectedIds {
                if let bm = try fetchBookmark(id: bookmarkId) {
                    try syncFTS(for: bm)
                }
            }
            try executeRaw("COMMIT;")
        } catch {
            try? executeRaw("ROLLBACK;")
            throw error
        }

        return affectedIds.count
    }

    // MARK: - Private helpers

    private func hydrateBookmark(from stmt: OpaquePointer) throws -> Bookmark {
        let id = columnString(stmt, index: 0)
        let mediaRaw = columnString(stmt, index: 7)
        let tags = try fetchTags(forBookmarkId: id)
        let duration: Int? = sqlite3_column_type(stmt, 15) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, 15))
        let archivedAt: Date? = sqlite3_column_type(stmt, 17) == SQLITE_NULL
            ? nil
            : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 17))
        return Bookmark(
            id: id,
            url: columnString(stmt, index: 1),
            title: columnString(stmt, index: 2),
            excerpt: columnString(stmt, index: 3),
            note: columnString(stmt, index: 4),
            domain: columnString(stmt, index: 5),
            author: columnString(stmt, index: 6),
            mediaType: BookmarkMediaType(rawValue: mediaRaw) ?? .link,
            collectionId: columnOptionalString(stmt, index: 8),
            thumbnailFile: columnOptionalString(stmt, index: 9),
            faviconFile: columnOptionalString(stmt, index: 10),
            isFavorite: sqlite3_column_int(stmt, 11) != 0,
            isTrashed: sqlite3_column_int(stmt, 12) != 0,
            isBroken: sqlite3_column_int(stmt, 13) != 0,
            isWatched: sqlite3_column_int(stmt, 14) != 0,
            rating: Bookmark.clampedRating(Int(sqlite3_column_int(stmt, 20))),
            durationSeconds: duration,
            archivedText: columnString(stmt, index: 16),
            archivedAt: archivedAt,
            tags: tags,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 18)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 19))
        )
    }

    private func fetchTags(forBookmarkId bookmarkId: String) throws -> [String] {
        let sql = """
            SELECT t.name
            FROM tags t
            INNER JOIN bookmark_tags bt ON bt.tag_id = t.id
            WHERE bt.bookmark_id = ?
            ORDER BY t.name COLLATE NOCASE ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: bookmarkId)

        var list: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            list.append(columnString(stmt, index: 0))
        }
        return list
    }

    private func replaceTags(for bookmarkId: String, tags: [String]) throws {
        let del = try prepare("DELETE FROM bookmark_tags WHERE bookmark_id = ?;")
        defer { sqlite3_finalize(del) }
        bindText(del, index: 1, value: bookmarkId)
        sqlite3_step(del)

        for tagName in tags {
            let tagId = try findOrInsertTagId(named: tagName)
            let link = try prepare("INSERT OR IGNORE INTO bookmark_tags (bookmark_id, tag_id) VALUES (?, ?);")
            defer { sqlite3_finalize(link) }
            bindText(link, index: 1, value: bookmarkId)
            bindText(link, index: 2, value: tagId)
            sqlite3_step(link)
        }
        try cleanupOrphanTags()
    }

    private func findOrInsertTagId(named name: String) throws -> String {
        let sel = try prepare("SELECT id FROM tags WHERE LOWER(name) = LOWER(?) LIMIT 1;")
        defer { sqlite3_finalize(sel) }
        bindText(sel, index: 1, value: name)
        if sqlite3_step(sel) == SQLITE_ROW {
            return columnString(sel, index: 0)
        }

        let newId = UUID().uuidString
        let ins = try prepare("INSERT INTO tags (id, name) VALUES (?, ?);")
        defer { sqlite3_finalize(ins) }
        bindText(ins, index: 1, value: newId)
        bindText(ins, index: 2, value: name)
        guard sqlite3_step(ins) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
        return newId
    }

    private func cleanupOrphanTags() throws {
        try executeRaw("DELETE FROM tags WHERE id NOT IN (SELECT DISTINCT tag_id FROM bookmark_tags);")
    }

    private func syncFTS(for bookmark: Bookmark) throws {
        let del = try prepare("DELETE FROM bookmarks_fts WHERE bookmark_id = ?;")
        defer { sqlite3_finalize(del) }
        bindText(del, index: 1, value: bookmark.id)
        sqlite3_step(del)

        let ins = try prepare("""
            INSERT INTO bookmarks_fts (bookmark_id, title, url, domain, excerpt, note, author, tags_text, archived_text)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """)
        defer { sqlite3_finalize(ins) }
        bindText(ins, index: 1, value: bookmark.id)
        bindText(ins, index: 2, value: bookmark.title)
        bindText(ins, index: 3, value: bookmark.url)
        bindText(ins, index: 4, value: bookmark.domain)
        bindText(ins, index: 5, value: bookmark.excerpt)
        bindText(ins, index: 6, value: bookmark.note)
        bindText(ins, index: 7, value: bookmark.author)
        bindText(ins, index: 8, value: bookmark.tags.joined(separator: " "))
        bindText(ins, index: 9, value: bookmark.archivedText)
        guard sqlite3_step(ins) == SQLITE_DONE else {
            throw DatabaseError.executeFailed(currentError())
        }
    }

    private func normalizeTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in raw {
            let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard !cleaned.isEmpty else { continue }
            let key = cleaned.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                result.append(cleaned)
            }
        }
        return result
    }

    private func buildFTSQuery(_ input: String) -> String? {
        let tokens = input
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
    }
}
