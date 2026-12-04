import Foundation

public struct LibraryExportPayload: Codable, Sendable {
    public var version: Int
    public var exportedAt: Date
    public var collections: [CollectionItem]
    public var bookmarks: [Bookmark]

    public init(version: Int = 1, exportedAt: Date = Date(), collections: [CollectionItem], bookmarks: [Bookmark]) {
        self.version = version
        self.exportedAt = exportedAt
        self.collections = collections
        self.bookmarks = bookmarks
    }
}

public struct ImportSummary: Sendable {
    public var importedBookmarks: Int
    public var skippedDuplicates: Int
    public var createdCollections: Int

    public init(importedBookmarks: Int = 0, skippedDuplicates: Int = 0, createdCollections: Int = 0) {
        self.importedBookmarks = importedBookmarks
        self.skippedDuplicates = skippedDuplicates
        self.createdCollections = createdCollections
    }
}

/// Imports and exports BMDrop libraries in JSON and Netscape/Raindrop HTML Bookmarks format.
public enum ImportExportService {

    // MARK: - JSON Export / Import

    public static func exportJSON(database: DatabaseManager) throws -> Data {
        let collections = try database.fetchCollections()
        let bookmarks = try database.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst)
        let payload = LibraryExportPayload(collections: collections, bookmarks: bookmarks)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    public static func importJSON(data: Data, into database: DatabaseManager) throws -> ImportSummary {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(LibraryExportPayload.self, from: data)

        var summary = ImportSummary()
        let existingCollections = Set(try database.fetchCollections().map(\.id))

        for col in payload.collections {
            if !existingCollections.contains(col.id) {
                try database.saveCollection(col)
                summary.createdCollections += 1
            }
        }

        for bm in payload.bookmarks {
            if try database.findBookmark(byURL: bm.url) != nil {
                summary.skippedDuplicates += 1
                continue
            }
            try database.saveBookmark(bm)
            summary.importedBookmarks += 1
        }
        return summary
    }

    // MARK: - Netscape / Raindrop HTML Export / Import

    public static func exportNetscapeHTML(database: DatabaseManager) throws -> String {
        let collections = try database.fetchCollections()
        let allBookmarks = try database.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst)

        var lines: [String] = [
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
            "<!-- Exported by BMDrop -->",
            "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
            "<TITLE>BMDrop Bookmarks</TITLE>",
            "<H1>BMDrop Bookmarks</H1>",
            "<DL><p>"
        ]

        // Group bookmarks by collectionId
        let grouped = Dictionary(grouping: allBookmarks, by: { $0.collectionId })

        // Unsorted first
        if let unsorted = grouped[nil], !unsorted.isEmpty {
            lines.append("    <DT><H3>Non triés</H3>")
            lines.append("    <DL><p>")
            for bm in unsorted {
                lines.append(formatBookmarkHTML(bm, indent: "        "))
            }
            lines.append("    </DL><p>")
        }

        // Collections
        for col in collections {
            let items = grouped[col.id] ?? []
            lines.append("    <DT><H3>\(escapeHTML(col.name))</H3>")
            lines.append("    <DL><p>")
            for bm in items {
                lines.append(formatBookmarkHTML(bm, indent: "        "))
            }
            lines.append("    </DL><p>")
        }

        lines.append("</DL><p>")
        return lines.joined(separator: "\n")
    }

    public static func importNetscapeHTML(_ html: String, into database: DatabaseManager) throws -> ImportSummary {
        var summary = ImportSummary()
        let lines = html.components(separatedBy: .newlines)

        var folderStack: [CollectionItem?] = []
        var pendingFolderName: String?

        let h3Regex = try NSRegularExpression(pattern: "<H3[^>]*>(.*?)</H3>", options: [.caseInsensitive])
        let linkRegex = try NSRegularExpression(pattern: "<A\\s+([^>]+)>(.*?)</A>", options: [.caseInsensitive])
        let hrefRegex = try NSRegularExpression(pattern: "HREF\\s*=\\s*\"([^\"]+)\"", options: [.caseInsensitive])
        let tagsRegex = try NSRegularExpression(pattern: "TAGS\\s*=\\s*\"([^\"]*)\"", options: [.caseInsensitive])
        let addDateRegex = try NSRegularExpression(pattern: "ADD_DATE\\s*=\\s*\"([0-9]+)\"", options: [.caseInsensitive])

        let existingColIds = Set(try database.fetchCollections().map(\.id))
        var createdColIds = Set<String>()

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let fullRange = NSRange(line.startIndex..., in: line)

            if let match = h3Regex.firstMatch(in: line, range: fullRange),
               let r = Range(match.range(at: 1), in: line) {
                pendingFolderName = MetadataFetcher.decodeHTMLEntities(String(line[r])) ?? String(line[r])
            }

            if line.uppercased().contains("<DL") {
                if let folderName = pendingFolderName {
                    if folderName.lowercased() == "non triés" || folderName.lowercased() == "unsorted" {
                        folderStack.append(nil)
                    } else {
                        let parentId = folderStack.last?.flatMap { $0.id }
                        let col = try database.findOrCreateCollection(named: folderName, parentId: parentId)
                        if !existingColIds.contains(col.id) && !createdColIds.contains(col.id) {
                            createdColIds.insert(col.id)
                            summary.createdCollections += 1
                        }
                        folderStack.append(col)
                    }
                    pendingFolderName = nil
                } else {
                    folderStack.append(nil)
                }
            }

            if let match = linkRegex.firstMatch(in: line, range: fullRange),
               let attrsRange = Range(match.range(at: 1), in: line),
               let titleRange = Range(match.range(at: 2), in: line) {
                let attrs = String(line[attrsRange])
                let attrsNS = NSRange(attrs.startIndex..., in: attrs)
                guard let hrefMatch = hrefRegex.firstMatch(in: attrs, range: attrsNS),
                      let hrefR = Range(hrefMatch.range(at: 1), in: attrs) else {
                    continue
                }
                let url = String(attrs[hrefR]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://") else {
                    continue
                }

                if try database.findBookmark(byURL: url) != nil {
                    summary.skippedDuplicates += 1
                    continue
                }

                let title = MetadataFetcher.decodeHTMLEntities(String(line[titleRange])) ?? url
                var tags: [String] = []
                if let tagsMatch = tagsRegex.firstMatch(in: attrs, range: attrsNS),
                   let tagsR = Range(tagsMatch.range(at: 1), in: attrs) {
                    tags = String(attrs[tagsR])
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                }

                var createdAt = Date()
                if let dateMatch = addDateRegex.firstMatch(in: attrs, range: attrsNS),
                   let dateR = Range(dateMatch.range(at: 1), in: attrs),
                   let ts = TimeInterval(attrs[dateR]) {
                    createdAt = Date(timeIntervalSince1970: ts)
                }

                let currentColId = folderStack.last?.flatMap { $0.id }
                let mediaType: BookmarkMediaType = MetadataFetcher.extractYouTubeVideoID(from: url) != nil ? .video : .link

                let bm = Bookmark(
                    url: url,
                    title: title,
                    mediaType: mediaType,
                    collectionId: currentColId,
                    tags: tags,
                    createdAt: createdAt,
                    updatedAt: createdAt
                )
                try database.saveBookmark(bm)
                summary.importedBookmarks += 1
            }

            if line.uppercased().contains("</DL>") && !folderStack.isEmpty {
                folderStack.removeLast()
            }
        }

        return summary
    }

    private static func formatBookmarkHTML(_ bm: Bookmark, indent: String) -> String {
        let ts = Int(bm.createdAt.timeIntervalSince1970)
        let tagsAttr = bm.tags.isEmpty ? "" : " TAGS=\"\(escapeHTML(bm.tags.joined(separator: ",")))\""
        var line = "\(indent)<DT><A HREF=\"\(escapeHTML(bm.url))\" ADD_DATE=\"\(ts)\"\(tagsAttr)>\(escapeHTML(bm.title))</A>"
        if !bm.note.isEmpty {
            line += "\n\(indent)<DD>\(escapeHTML(bm.note))"
        }
        return line
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
