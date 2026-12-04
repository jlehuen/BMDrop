import Foundation

public struct ScannedWebloc: Identifiable, Hashable, Sendable {
    public var id: String
    public var url: String
    public var title: String
    public var domain: String
    public var sourceSubfolder: String?
    public var filePath: String
    public var fileDate: Date
    public var mediaType: BookmarkMediaType
    public var isDuplicate: Bool
    public var suggestedCategory: String
    public var suggestedTags: [String]
    public var isSelected: Bool

    public init(
        id: String = UUID().uuidString,
        url: String,
        title: String,
        domain: String = "",
        sourceSubfolder: String? = nil,
        filePath: String,
        fileDate: Date = Date(),
        mediaType: BookmarkMediaType = .link,
        isDuplicate: Bool = false,
        suggestedCategory: String = "Divers",
        suggestedTags: [String] = [],
        isSelected: Bool = true
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.domain = domain.isEmpty ? Bookmark.extractDomain(from: url) : domain
        self.sourceSubfolder = sourceSubfolder
        self.filePath = filePath
        self.fileDate = fileDate
        self.mediaType = mediaType
        self.isDuplicate = isDuplicate
        self.suggestedCategory = suggestedCategory
        self.suggestedTags = suggestedTags
        self.isSelected = isSelected
    }
}

public struct WeblocScanResult: Sendable {
    public var rootName: String
    public var rootURLs: [URL]
    public var items: [ScannedWebloc]
    public var skippedInvalidCount: Int

    public init(rootName: String, rootURLs: [URL], items: [ScannedWebloc], skippedInvalidCount: Int = 0) {
        self.rootName = rootName
        self.rootURLs = rootURLs
        self.items = items
        self.skippedInvalidCount = skippedInvalidCount
    }
}

/// Recursively scans dropped macOS folders or .webloc files in read-only mode.
public enum WeblocScanner {

    /// Parses a single macOS `.webloc` (XML or binary plist) or `.url` (INI) file and extracts its HTTP(S) URL.
    public static func extractURL(fromWeblocFile fileURL: URL) -> String? {
        let ext = fileURL.pathExtension.lowercased()
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
            return nil
        }

        if ext == "webloc" {
            if let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
               let raw = plist["URL"] as? String {
                return cleanHTTPURL(raw)
            }
            // Fallback: plain-text URL or XML tag inside malformed .webloc
            if let text = String(data: data, encoding: .utf8) {
                if let extracted = extractURLFromText(text) {
                    return extracted
                }
            }
            return nil
        }

        if ext == "url" {
            if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                for line in text.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.uppercased().hasPrefix("URL=") {
                        let raw = String(trimmed.dropFirst(4))
                        return cleanHTTPURL(raw)
                    }
                }
            }
        }

        return nil
    }

    public static func scan(
        urls: [URL],
        database: DatabaseManager? = nil
    ) -> WeblocScanResult {
        let fm = FileManager.default
        var existingURLs = Set<String>()
        var existingYouTubeIDs = Set<String>()

        if let database,
           let currentBookmarks = try? database.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst) {
            for bm in currentBookmarks {
                existingURLs.insert(canonicalKey(for: bm.url))
                if let ytID = MetadataFetcher.extractYouTubeVideoID(from: bm.url) {
                    existingYouTubeIDs.insert(ytID)
                }
            }
        }

        var seenInBatch = Set<String>()
        var items: [ScannedWebloc] = []
        var skippedInvalid = 0

        let rootName: String
        if urls.count == 1 {
            rootName = urls[0].lastPathComponent
        } else {
            rootName = "\(urls.count) éléments déposés"
        }

        for rootURL in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                let resourceKeys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey, .contentModificationDateKey]
                guard let enumerator = fm.enumerator(
                    at: rootURL,
                    includingPropertiesForKeys: resourceKeys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                for case let fileURL as URL in enumerator {
                    let ext = fileURL.pathExtension.lowercased()
                    guard ext == "webloc" || ext == "url" else { continue }

                    let subfolder = relativeSubfolder(of: fileURL, root: rootURL)
                    if let scanned = buildScannedItem(
                        fileURL: fileURL,
                        sourceSubfolder: subfolder,
                        existingURLs: existingURLs,
                        existingYouTubeIDs: existingYouTubeIDs,
                        seenInBatch: &seenInBatch
                    ) {
                        items.append(scanned)
                    } else {
                        skippedInvalid += 1
                    }
                }
            } else {
                let ext = rootURL.pathExtension.lowercased()
                guard ext == "webloc" || ext == "url" else { continue }
                if let scanned = buildScannedItem(
                    fileURL: rootURL,
                    sourceSubfolder: nil,
                    existingURLs: existingURLs,
                    existingYouTubeIDs: existingYouTubeIDs,
                    seenInBatch: &seenInBatch
                ) {
                    items.append(scanned)
                } else {
                    skippedInvalid += 1
                }
            }
        }

        items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return WeblocScanResult(
            rootName: rootName,
            rootURLs: urls,
            items: items,
            skippedInvalidCount: skippedInvalid
        )
    }

    // MARK: - Helpers

    private static func buildScannedItem(
        fileURL: URL,
        sourceSubfolder: String?,
        existingURLs: Set<String>,
        existingYouTubeIDs: Set<String>,
        seenInBatch: inout Set<String>
    ) -> ScannedWebloc? {
        guard let extractedURL = extractURL(fromWeblocFile: fileURL) else {
            return nil
        }

        let key = canonicalKey(for: extractedURL)
        let ytID = MetadataFetcher.extractYouTubeVideoID(from: extractedURL)
        let batchKey = ytID.map { "yt:\($0)" } ?? key
        guard !seenInBatch.contains(batchKey) else {
            return nil
        }
        seenInBatch.insert(batchKey)

        let isDuplicate = existingURLs.contains(key) || (ytID != nil && existingYouTubeIDs.contains(ytID!))
        let rawTitle = fileURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let domain = Bookmark.extractDomain(from: extractedURL)
        let title = rawTitle.isEmpty ? (domain.isEmpty ? extractedURL : domain) : rawTitle

        let values = try? fileURL.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let fileDate = values?.creationDate ?? values?.contentModificationDate ?? Date()

        let mediaType = inferMediaType(url: extractedURL, ytID: ytID)

        return ScannedWebloc(
            url: extractedURL,
            title: title,
            domain: domain,
            sourceSubfolder: sourceSubfolder,
            filePath: fileURL.path,
            fileDate: fileDate,
            mediaType: mediaType,
            isDuplicate: isDuplicate,
            isSelected: !isDuplicate
        )
    }

    private static func relativeSubfolder(of fileURL: URL, root: URL) -> String? {
        let parentPath = fileURL.deletingLastPathComponent().standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        guard parentPath.hasPrefix(rootPath), parentPath.count > rootPath.count else {
            return nil
        }
        let rel = String(parentPath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !rel.isEmpty else { return nil }
        // Use the most specific (leaf) subfolder name as the contextual hint
        return URL(fileURLWithPath: rel).lastPathComponent
    }

    private static func inferMediaType(url: String, ytID: String?) -> BookmarkMediaType {
        if ytID != nil { return .video }
        let lower = url.lowercased()
        if lower.contains("vimeo.com") || lower.contains("dailymotion.com") || lower.contains("twitch.tv") {
            return .video
        }
        if let parsed = URL(string: url) {
            let ext = parsed.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(ext) { return .image }
            if ext == "pdf" { return .document }
        }
        return .link
    }

    private static func canonicalKey(for urlString: String) -> String {
        var cleaned = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        return cleaned
    }

    private static func cleanHTTPURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return trimmed
    }

    private static func extractURLFromText(_ text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let found = detector.firstMatch(in: text, options: [], range: range)?.url?.absoluteString else {
            return nil
        }
        return cleanHTTPURL(found)
    }
}
