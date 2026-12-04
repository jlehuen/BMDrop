import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct EnrichedMetadata: Sendable {
    public var title: String?
    public var excerpt: String?
    public var author: String?
    public var mediaType: BookmarkMediaType
    public var durationSeconds: Int?
    public var thumbnailFile: String?
    public var faviconFile: String?

    public init(
        title: String? = nil,
        excerpt: String? = nil,
        author: String? = nil,
        mediaType: BookmarkMediaType = .link,
        durationSeconds: Int? = nil,
        thumbnailFile: String? = nil,
        faviconFile: String? = nil
    ) {
        self.title = title
        self.excerpt = excerpt
        self.author = author
        self.mediaType = mediaType
        self.durationSeconds = durationSeconds
        self.thumbnailFile = thumbnailFile
        self.faviconFile = faviconFile
    }
}

/// Fetches metadata, YouTube oEmbed details, thumbnails, and favicons and saves images locally.
public struct MetadataFetcher: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 10
            cfg.timeoutIntervalForResource = 15
            cfg.httpAdditionalHeaders = [
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
            ]
            self.session = URLSession(configuration: cfg)
        }
    }

    // MARK: - YouTube Parsing

    public static func extractYouTubeVideoID(from urlString: String) -> String? {
        guard let url = URL(string: urlString),
              let host = url.host?.lowercased() else { return nil }

        let isYT = host == "youtu.be"
            || host == "youtube.com"
            || host.hasSuffix(".youtube.com")
        guard isYT else { return nil }

        if host == "youtu.be" {
            let id = url.pathComponents.dropFirst().first ?? ""
            return sanitizeVideoID(id)
        }

        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name == "v" })?.value {
            return sanitizeVideoID(v)
        }

        let parts = url.pathComponents.filter { $0 != "/" }
        if parts.count >= 2, ["shorts", "live", "embed", "v"].contains(parts[0]) {
            return sanitizeVideoID(parts[1])
        }
        return nil
    }

    private static func sanitizeVideoID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6, trimmed.count <= 20 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    // MARK: - Public Enrichment Entrypoint

    public func fetchAndSave(for bookmark: Bookmark, paths: LibraryPaths) async -> EnrichedMetadata {
        try? paths.ensureDirectoriesExist()

        let normalizedURLString = Self.normalizeURLString(bookmark.url)
        guard let url = URL(string: normalizedURLString) else {
            return EnrichedMetadata(mediaType: bookmark.mediaType)
        }

        // 1. Direct media files (images / PDFs)
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(ext) {
            let thumb = await downloadAndSaveThumbnail(from: url, bookmarkId: bookmark.id, paths: paths)
            let fav = await downloadFavicon(for: Bookmark.extractDomain(from: normalizedURLString), paths: paths)
            return EnrichedMetadata(
                title: url.lastPathComponent,
                mediaType: .image,
                thumbnailFile: thumb,
                faviconFile: fav
            )
        }
        if ext == "pdf" {
            let fav = await downloadFavicon(for: Bookmark.extractDomain(from: normalizedURLString), paths: paths)
            return EnrichedMetadata(
                title: url.deletingPathExtension().lastPathComponent,
                mediaType: .document,
                faviconFile: fav
            )
        }

        // 2. YouTube dedicated oEmbed + HD thumbnail
        if let videoID = Self.extractYouTubeVideoID(from: normalizedURLString) {
            return await fetchYouTubeMetadata(videoID: videoID, bookmarkId: bookmark.id, paths: paths)
        }

        // 3. Generic Web / OpenGraph
        return await fetchGenericWebMetadata(url: url, bookmarkId: bookmark.id, paths: paths)
    }

    public static func normalizeURLString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        return "https://\(trimmed)"
    }

    // MARK: - YouTube

    private struct YouTubeOEmbed: Decodable {
        let title: String?
        let author_name: String?
        let thumbnail_url: String?
    }

    private func fetchYouTubeMetadata(videoID: String, bookmarkId: String, paths: LibraryPaths) async -> EnrichedMetadata {
        var title: String?
        var author: String?
        var oembedThumb: String?

        let watchURL = "https://www.youtube.com/watch?v=\(videoID)"
        if let encoded = watchURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let oembedURL = URL(string: "https://www.youtube.com/oembed?url=\(encoded)&format=json"),
           let (data, response) = try? await session.data(from: oembedURL),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let parsed = try? JSONDecoder().decode(YouTubeOEmbed.self, from: data) {
            title = parsed.title
            author = parsed.author_name
            oembedThumb = parsed.thumbnail_url
        }

        let candidateThumbURLs: [URL] = [
            "https://i.ytimg.com/vi/\(videoID)/maxresdefault.jpg",
            "https://i.ytimg.com/vi/\(videoID)/sddefault.jpg",
            "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg",
            oembedThumb ?? ""
        ].compactMap { $0.isEmpty ? nil : URL(string: $0) }

        var savedThumb: String?
        for candidate in candidateThumbURLs {
            if let file = await downloadAndSaveThumbnail(from: candidate, bookmarkId: bookmarkId, paths: paths) {
                savedThumb = file
                break
            }
        }

        let fav = await downloadFavicon(for: "youtube.com", paths: paths)
        let durationSeconds = await fetchYouTubeDurationSeconds(videoID: videoID)

        return EnrichedMetadata(
            title: title,
            excerpt: author.map { "Chaîne YouTube : \($0)" },
            author: author,
            mediaType: .video,
            durationSeconds: durationSeconds,
            thumbnailFile: savedThumb,
            faviconFile: fav
        )
    }

    public func fetchYouTubeDurationSeconds(videoID: String) async -> Int? {
        guard let url = URL(string: "https://www.youtube.com/watch?v=\(videoID)") else {
            return nil
        }
        var request = URLRequest(url: url)
        // Sans cookie de consentement, YouTube redirige les visiteurs européens vers
        // consent.youtube.com qui ne contient aucune métadonnée de durée.
        request.setValue("SOCS=CAI; CONSENT=YES+cb", forHTTPHeaderField: "Cookie")
        request.setValue("fr-FR,fr;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<400).contains(http.statusCode),
              !(http.url?.host?.lowercased().hasPrefix("consent.") ?? false) else {
            return nil
        }
        let html = String(data: data.prefix(1536 * 1024), encoding: .utf8)
            ?? String(data: data.prefix(1536 * 1024), encoding: .isoLatin1)
            ?? ""
        return Self.parseYouTubeDurationSeconds(fromHTML: html)
    }

    public static func parseYouTubeDurationSeconds(fromHTML html: String) -> Int? {
        if let regex = try? NSRegularExpression(pattern: "\"lengthSeconds\"\\s*:\\s*\"([0-9]+)\""),
           let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let range = Range(match.range(at: 1), in: html),
           let seconds = Int(html[range]), seconds > 0 {
            return seconds
        }
        if let regex = try? NSRegularExpression(pattern: "itemprop=\"duration\"\\s+content=\"PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?\""),
           let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) {
            let h = Range(match.range(at: 1), in: html).flatMap { Int(html[$0]) } ?? 0
            let m = Range(match.range(at: 2), in: html).flatMap { Int(html[$0]) } ?? 0
            let s = Range(match.range(at: 3), in: html).flatMap { Int(html[$0]) } ?? 0
            let total = h * 3600 + m * 60 + s
            if total > 0 { return total }
        }
        return nil
    }

    // MARK: - Generic OpenGraph / HTML

    private func fetchGenericWebMetadata(url: URL, bookmarkId: String, paths: LibraryPaths) async -> EnrichedMetadata {
        let domain = Bookmark.extractDomain(from: url.absoluteString)
        let isYouTube = url.host.map(YouTubeChannelResolver.isYouTubeHost) ?? false

        var request = URLRequest(url: url)
        if isYouTube {
            // Sans cookie, YouTube redirige les visiteurs européens vers sa page de
            // consentement (consent.youtube.com), qui n'a ni titre ni image utiles.
            request.setValue("SOCS=CAI; CONSENT=YES+cb", forHTTPHeaderField: "Cookie")
            request.setValue("fr-FR,fr;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        }

        var html = ""
        if let (data, response) = try? await session.data(for: request),
           let http = response as? HTTPURLResponse,
           (200..<400).contains(http.statusCode),
           !(http.url?.host?.lowercased().hasPrefix("consent.") ?? false) {
            // Les pages YouTube placent les balises meta assez loin dans le HTML.
            let prefixData = data.prefix(isYouTube ? 1024 * 1024 : 256 * 1024)
            html = String(data: prefixData, encoding: .utf8)
                ?? String(data: prefixData, encoding: .isoLatin1)
                ?? ""
        }

        var parsed = Self.parseHTMLMetadata(html: html, baseURL: url)
        if isYouTube {
            if parsed.imageURL == nil {
                parsed.imageURL = Self.extractYouTubeAvatarURL(fromHTML: html)
            }
            if let t = parsed.title {
                for suffix in [" - YouTube", " – YouTube"] where t.hasSuffix(suffix) {
                    parsed.title = String(t.dropLast(suffix.count))
                }
            }
        }
        var savedThumb: String?
        if let imageURL = parsed.imageURL {
            savedThumb = await downloadAndSaveThumbnail(from: imageURL, bookmarkId: bookmarkId, paths: paths)
        }
        let fav = await downloadFavicon(for: domain, paths: paths)

        return EnrichedMetadata(
            title: parsed.title,
            excerpt: parsed.description,
            author: parsed.author,
            mediaType: parsed.mediaType,
            thumbnailFile: savedThumb,
            faviconFile: fav
        )
    }

    /// Avatar d'une chaîne dans le HTML YouTube, si `og:image` est absent :
    /// première image yt3.googleusercontent.com / yt3.ggpht.com trouvée.
    public static func extractYouTubeAvatarURL(fromHTML html: String) -> URL? {
        let pattern = #"https://yt3\.(?:googleusercontent|ggpht)\.com/[A-Za-z0-9_\-./=]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range, in: html) else { return nil }
        return URL(string: String(html[range]))
    }

    public struct ParsedHTML: Sendable {
        public var title: String?
        public var description: String?
        public var author: String?
        public var imageURL: URL?
        public var mediaType: BookmarkMediaType
    }

    public static func parseHTMLMetadata(html: String, baseURL: URL) -> ParsedHTML {
        guard !html.isEmpty else {
            return ParsedHTML(mediaType: .link)
        }

        let ogTitle = extractMetaContent(in: html, propertyOrName: "og:title")
            ?? extractMetaContent(in: html, propertyOrName: "twitter:title")
        let htmlTitle = extractTitleTag(in: html)
        let title = decodeHTMLEntities(ogTitle ?? htmlTitle)

        let rawDesc = extractMetaContent(in: html, propertyOrName: "og:description")
            ?? extractMetaContent(in: html, propertyOrName: "twitter:description")
            ?? extractMetaContent(in: html, propertyOrName: "description")
        let description = decodeHTMLEntities(rawDesc)

        let rawAuthor = extractMetaContent(in: html, propertyOrName: "author")
            ?? extractMetaContent(in: html, propertyOrName: "og:site_name")
        let author = decodeHTMLEntities(rawAuthor)

        let rawImage = extractMetaContent(in: html, propertyOrName: "og:image")
            ?? extractMetaContent(in: html, propertyOrName: "twitter:image")
        let imageURL: URL? = rawImage.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }

        let ogType = (extractMetaContent(in: html, propertyOrName: "og:type") ?? "").lowercased()
        let mediaType: BookmarkMediaType
        if ogType.contains("video") {
            mediaType = .video
        } else if ogType.contains("article") {
            mediaType = .article
        } else {
            mediaType = .link
        }

        return ParsedHTML(
            title: title,
            description: description,
            author: author,
            imageURL: imageURL,
            mediaType: mediaType
        )
    }

    private static func extractMetaContent(in html: String, propertyOrName key: String) -> String? {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let patterns = [
            "<meta[^>]+(?:property|name)\\s*=\\s*[\"']\(escapedKey)[\"'][^>]+content\\s*=\\s*[\"']([^\"']+)[\"']",
            "<meta[^>]+content\\s*=\\s*[\"']([^\"']+)[\"'][^>]+(?:property|name)\\s*=\\s*[\"']\(escapedKey)[\"']"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                let value = String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private static func extractTitleTag(in html: String) -> String? {
        let pattern = "<title[^>]*>([\\s\\S]*?)</title>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let cleaned = String(html[range])
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func decodeHTMLEntities(_ input: String?) -> String? {
        guard var str = input, !str.isEmpty else { return nil }
        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&#x27;", "'"),
            ("&apos;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", " "),
            ("&rsquo;", "’"),
            ("&lsquo;", "‘"),
            ("&ldquo;", "«"),
            ("&rdquo;", "»"),
            ("&mdash;", "—"),
            ("&ndash;", "–")
        ]
        for (entity, replacement) in entities {
            str = str.replacingOccurrences(of: entity, with: replacement)
        }
        return str.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Image & Favicon Local Storage

    private func downloadAndSaveThumbnail(from url: URL, bookmarkId: String, paths: LibraryPaths) async -> String? {
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              data.count >= 512 else {
            return nil
        }

        // Convert & resize cleanly via ImageIO (max 960px wide, JPEG 0.85)
        let filename = "\(bookmarkId).jpg"
        let destination = paths.thumbnailsDirectory.appendingPathComponent(filename, isDirectory: false)
        if let jpegData = Self.resizeToJPEG(data: data, maxPixelSize: 960, quality: 0.85) {
            do {
                try jpegData.write(to: destination, options: .atomic)
                return filename
            } catch {
                return nil
            }
        }
        return nil
    }

    private func downloadFavicon(for domain: String, paths: LibraryPaths) async -> String? {
        guard !domain.isEmpty else { return nil }
        let safeName = domain
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9.-]", with: "_", options: .regularExpression)
        let filename = "\(safeName).png"
        let destination = paths.faviconsDirectory.appendingPathComponent(filename, isDirectory: false)
        if FileManager.default.fileExists(atPath: destination.path) {
            return filename
        }

        guard let encoded = domain.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/s2/favicons?domain=\(encoded)&sz=64"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count > 100 else {
            return nil
        }
        do {
            try data.write(to: destination, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    private static func resizeToJPEG(data: Data, maxPixelSize: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}
