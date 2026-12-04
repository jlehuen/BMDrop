import Foundation
import SQLite3

/// Import direct des signets des navigateurs installés sur le Mac,
/// sans passer par un export HTML.
public enum BrowserKind: String, CaseIterable, Sendable, Identifiable {
    case safari, chrome, brave, edge, vivaldi, chromium, opera, firefox

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .safari: return "Safari"
        case .chrome: return "Chrome"
        case .brave: return "Brave"
        case .edge: return "Edge"
        case .vivaldi: return "Vivaldi"
        case .chromium: return "Chromium"
        case .opera: return "Opera"
        case .firefox: return "Firefox"
        }
    }

    /// Dossier des données Chromium (relatif au dossier personnel).
    var chromiumDataPath: String? {
        switch self {
        case .chrome: return "Library/Application Support/Google/Chrome"
        case .brave: return "Library/Application Support/BraveSoftware/Brave-Browser"
        case .edge: return "Library/Application Support/Microsoft Edge"
        case .vivaldi: return "Library/Application Support/Vivaldi"
        case .chromium: return "Library/Application Support/Chromium"
        case .opera: return "Library/Application Support/com.operasoftware.Opera"
        case .safari, .firefox: return nil
        }
    }
}

public indirect enum BrowserBookmarkNode: Sendable {
    case folder(name: String, children: [BrowserBookmarkNode])
    case link(title: String, url: String, addedAt: Date?)
}

public struct BrowserBookmarkSource: Identifiable, Sendable, Hashable {
    public let browser: BrowserKind
    /// Nom du profil quand le navigateur en a plusieurs.
    public let profileName: String?
    public let fileURL: URL

    public var id: String { fileURL.path }
    public var displayName: String {
        profileName.map { "\(browser.displayName) — \($0)" } ?? browser.displayName
    }
}

public enum BrowserImportError: LocalizedError, Sendable {
    case needsFullDiskAccess
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .needsFullDiskAccess:
            return "macOS protège les signets de Safari : autorisez BMDrop dans Réglages Système > Confidentialité et sécurité > Accès complet au disque."
        case .unreadable(let detail):
            return "Lecture impossible : \(detail)"
        }
    }
}

public struct BrowserImportResult: Sendable {
    public var summary: ImportSummary
    public var importedBookmarks: [Bookmark]
    public var rootCollectionId: String?
}

public enum BrowserBookmarkImporter {

    // MARK: - Détection

    public static func detectSources(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [BrowserBookmarkSource] {
        let fm = FileManager.default
        var sources: [BrowserBookmarkSource] = []

        // Safari : le fichier existe toujours, sa lecture peut demander l'accès complet au disque.
        let safariFile = home.appendingPathComponent("Library/Safari/Bookmarks.plist")
        if fm.fileExists(atPath: home.appendingPathComponent("Library/Safari").path) {
            sources.append(BrowserBookmarkSource(browser: .safari, profileName: nil, fileURL: safariFile))
        }

        // Navigateurs Chromium
        for browser in BrowserKind.allCases {
            guard let rel = browser.chromiumDataPath else { continue }
            let root = home.appendingPathComponent(rel, isDirectory: true)
            guard fm.fileExists(atPath: root.path) else { continue }

            // Opera range ses signets à la racine
            let rootFile = root.appendingPathComponent("Bookmarks")
            if fm.fileExists(atPath: rootFile.path) {
                sources.append(BrowserBookmarkSource(browser: browser, profileName: nil, fileURL: rootFile))
                continue
            }

            let names = chromiumProfileNames(root: root)
            let dirs = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
                .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
                .sorted { a, b in a == "Default" ? true : (b == "Default" ? false : a.localizedStandardCompare(b) == .orderedAscending) }
                .filter { fm.fileExists(atPath: root.appendingPathComponent($0).appendingPathComponent("Bookmarks").path) }
            for dir in dirs {
                sources.append(BrowserBookmarkSource(
                    browser: browser,
                    profileName: dirs.count > 1 ? (names[dir] ?? dir) : nil,
                    fileURL: root.appendingPathComponent(dir).appendingPathComponent("Bookmarks")
                ))
            }
        }

        // Firefox
        let ffProfiles = home.appendingPathComponent("Library/Application Support/Firefox/Profiles", isDirectory: true)
        let ffDirs = ((try? fm.contentsOfDirectory(atPath: ffProfiles.path)) ?? [])
            .filter { fm.fileExists(atPath: ffProfiles.appendingPathComponent($0).appendingPathComponent("places.sqlite").path) }
            .sorted()
        for dir in ffDirs {
            let label = dir.split(separator: ".", maxSplits: 1).dropFirst().first.map(String.init) ?? dir
            sources.append(BrowserBookmarkSource(
                browser: .firefox,
                profileName: ffDirs.count > 1 ? label : nil,
                fileURL: ffProfiles.appendingPathComponent(dir).appendingPathComponent("places.sqlite")
            ))
        }
        return sources
    }

    private static func chromiumProfileNames(root: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (dir, info) in cache {
            if let name = (info as? [String: Any])?["name"] as? String, !name.isEmpty {
                result[dir] = name
            }
        }
        return result
    }

    // MARK: - Lecture

    public static func loadTree(from source: BrowserBookmarkSource) throws -> [BrowserBookmarkNode] {
        switch source.browser {
        case .safari: return try loadSafari(source.fileURL)
        case .firefox: return try loadFirefox(source.fileURL)
        default: return try loadChromium(source.fileURL)
        }
    }

    public static func linkCount(_ nodes: [BrowserBookmarkNode]) -> Int {
        nodes.reduce(0) { total, node in
            switch node {
            case .link(_, let url, _): return total + (isWebURL(url) ? 1 : 0)
            case .folder(_, let children): return total + linkCount(children)
            }
        }
    }

    static func isWebURL(_ url: String) -> Bool {
        let l = url.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://")
    }

    private static func readData(_ url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch {
            let ns = error as NSError
            let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError
            let denied = ns.code == NSFileReadNoPermissionError
                || (underlying?.domain == NSPOSIXErrorDomain && [1, 13].contains(underlying?.code ?? 0))
            if denied { throw BrowserImportError.needsFullDiskAccess }
            throw BrowserImportError.unreadable(error.localizedDescription)
        }
    }

    // Chromium : fichier JSON « Bookmarks »
    static func loadChromium(_ file: URL) throws -> [BrowserBookmarkNode] {
        let data = try readData(file)
        return try parseChromium(data: data)
    }

    public static func parseChromium(data: Data) throws -> [BrowserBookmarkNode] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else {
            throw BrowserImportError.unreadable("format de favoris inconnu")
        }
        func node(_ dict: [String: Any]) -> BrowserBookmarkNode? {
            let name = dict["name"] as? String ?? ""
            switch dict["type"] as? String {
            case "url":
                guard let url = dict["url"] as? String else { return nil }
                var date: Date?
                if let raw = dict["date_added"] as? String, let micro = Double(raw), micro > 0 {
                    // Microsecondes depuis le 1er janvier 1601
                    date = Date(timeIntervalSince1970: micro / 1_000_000 - 11_644_473_600)
                }
                return .link(title: name, url: url, addedAt: date)
            case "folder":
                let children = (dict["children"] as? [[String: Any]] ?? []).compactMap(node)
                return .folder(name: name, children: children)
            default:
                return nil
            }
        }
        return ["bookmark_bar", "other", "synced"].compactMap { key in
            (roots[key] as? [String: Any]).flatMap(node)
        }
    }

    // Safari : Bookmarks.plist
    static func loadSafari(_ file: URL) throws -> [BrowserBookmarkNode] {
        let data = try readData(file)
        return try parseSafari(data: data)
    }

    public static func parseSafari(data: Data) throws -> [BrowserBookmarkNode] {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw BrowserImportError.unreadable("format de signets Safari inconnu")
        }
        let renamed = [
            "BookmarksBar": "Barre des favoris",
            "BookmarksMenu": "Menu des signets",
            "com.apple.ReadingList": "Liste de lecture"
        ]
        func node(_ dict: [String: Any]) -> BrowserBookmarkNode? {
            switch dict["WebBookmarkType"] as? String {
            case "WebBookmarkTypeLeaf":
                guard let url = dict["URLString"] as? String else { return nil }
                let title = (dict["URIDictionary"] as? [String: Any])?["title"] as? String ?? ""
                let added = (dict["ReadingList"] as? [String: Any])?["DateAdded"] as? Date
                return .link(title: title, url: url, addedAt: added)
            case "WebBookmarkTypeList":
                let raw = dict["Title"] as? String ?? ""
                let children = (dict["Children"] as? [[String: Any]] ?? []).compactMap(node)
                return .folder(name: renamed[raw] ?? raw, children: children)
            default:
                return nil   // Historique (proxy), etc.
            }
        }
        guard case .folder(_, let top)? = node(root) else { return [] }
        return top
    }

    // Firefox : places.sqlite (copié, car verrouillé quand Firefox est ouvert)
    static func loadFirefox(_ file: URL) throws -> [BrowserBookmarkNode] {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("bmdrop-firefox-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        for suffix in ["", "-wal"] {
            let src = URL(fileURLWithPath: file.path + suffix)
            if fm.fileExists(atPath: src.path) {
                try fm.copyItem(at: src, to: tmp.appendingPathComponent("places.sqlite" + suffix))
            }
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(tmp.appendingPathComponent("places.sqlite").path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let db else {
            throw BrowserImportError.unreadable("base Firefox illisible")
        }
        defer { sqlite3_close(db) }

        let sql = """
            SELECT b.id, b.parent, b.type, COALESCE(b.title, ''), COALESCE(p.url, ''),
                   COALESCE(b.dateAdded, 0), COALESCE(b.guid, '')
            FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk
            ORDER BY b.parent, b.position;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw BrowserImportError.unreadable("base Firefox illisible")
        }
        defer { sqlite3_finalize(stmt) }

        struct Row { let id: Int64; let type: Int32; let title: String; let url: String; let added: Int64; let guid: String }
        func text(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        var children: [Int64: [Row]] = [:]
        var rootId: Int64?
        while sqlite3_step(stmt) == SQLITE_ROW {
            let row = Row(id: sqlite3_column_int64(stmt, 0), type: sqlite3_column_int(stmt, 2),
                          title: text(3), url: text(4), added: sqlite3_column_int64(stmt, 5), guid: text(6))
            if row.guid == "root________" { rootId = row.id; continue }
            children[sqlite3_column_int64(stmt, 1), default: []].append(row)
        }
        let rootNames = [
            "toolbar_____": "Barre personnelle",
            "menu________": "Menu des marque-pages",
            "unfiled_____": "Autres marque-pages",
            "mobile______": "Marque-pages mobiles"
        ]
        func build(_ parent: Int64) -> [BrowserBookmarkNode] {
            (children[parent] ?? []).compactMap { row in
                switch row.type {
                case 1:
                    let date = row.added > 0 ? Date(timeIntervalSince1970: Double(row.added) / 1_000_000) : nil
                    return .link(title: row.title, url: row.url, addedAt: date)
                case 2:
                    return .folder(name: rootNames[row.guid] ?? row.title, children: build(row.id))
                default:
                    return nil
                }
            }
        }
        guard let rootId else { return [] }
        return (children[rootId] ?? [])
            .filter { $0.guid != "tags________" }   // les tags Firefox ne sont pas des dossiers
            .compactMap { row in .folder(name: rootNames[row.guid] ?? row.title, children: build(row.id)) }
    }

    // MARK: - Import dans BMDrop

    /// Crée une collection `rootCollectionName` (ex. « Chrome ») et, dessous, une
    /// sous-collection par dossier de favoris non vide. Les doublons (même URL) sont ignorés.
    public static func importTree(
        _ nodes: [BrowserBookmarkNode],
        rootCollectionName: String,
        into database: DatabaseManager
    ) throws -> BrowserImportResult {
        var result = BrowserImportResult(summary: ImportSummary(), importedBookmarks: [], rootCollectionId: nil)
        guard linkCount(nodes) > 0 else { return result }

        let existingColIds = Set(try database.fetchCollections().map(\.id))
        let root = try database.findOrCreateCollection(named: rootCollectionName, parentId: nil)
        if !existingColIds.contains(root.id) { result.summary.createdCollections += 1 }
        result.rootCollectionId = root.id
        var seenNewCollections = Set<String>()

        func walk(_ nodes: [BrowserBookmarkNode], parentId: String) throws {
            for node in nodes {
                switch node {
                case .folder(let name, let children):
                    guard linkCount(children) > 0 else { continue }
                    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let col = try database.findOrCreateCollection(named: clean.isEmpty ? "Sans nom" : clean, parentId: parentId)
                    if !existingColIds.contains(col.id) && seenNewCollections.insert(col.id).inserted {
                        result.summary.createdCollections += 1
                    }
                    try walk(children, parentId: col.id)
                case .link(let title, let url, let addedAt):
                    let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard isWebURL(cleanURL) else { continue }
                    if try database.findBookmark(byURL: cleanURL) != nil {
                        result.summary.skippedDuplicates += 1
                        continue
                    }
                    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let isVideo = MetadataFetcher.extractYouTubeVideoID(from: cleanURL) != nil
                    let date = addedAt ?? Date()
                    let saved = try database.saveBookmark(Bookmark(
                        url: cleanURL,
                        title: cleanTitle.isEmpty ? cleanURL : cleanTitle,
                        mediaType: isVideo ? .video : .link,
                        collectionId: parentId,
                        createdAt: date,
                        updatedAt: date
                    ))
                    result.importedBookmarks.append(saved)
                    result.summary.importedBookmarks += 1
                }
            }
        }
        try walk(nodes, parentId: root.id)
        return result
    }
}
