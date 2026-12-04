import Foundation

public struct YouTubePlaylistVideo: Sendable, Equatable {
    public let videoID: String
    public let title: String
    public let author: String

    public var watchURL: String {
        "https://www.youtube.com/watch?v=\(videoID)"
    }

    public init(videoID: String, title: String, author: String = "") {
        self.videoID = videoID
        self.title = title
        self.author = author
    }
}

public struct YouTubePlaylistInfo: Sendable {
    public let playlistID: String
    public let title: String
    public let videos: [YouTubePlaylistVideo]

    public init(playlistID: String, title: String, videos: [YouTubePlaylistVideo]) {
        self.playlistID = playlistID
        self.title = title
        self.videos = videos
    }
}

/// Detects and imports YouTube playlists via official YouTube Atom feed + HTML fallback.
public struct YouTubePlaylistImporter: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 12
            cfg.timeoutIntervalForResource = 20
            cfg.httpAdditionalHeaders = [
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
            ]
            self.session = URLSession(configuration: cfg)
        }
    }

    /// Returns the YouTube playlist ID only when the URL is explicitly a playlist URL (`/playlist?list=...`).
    public static func extractPlaylistID(from urlString: String) -> String? {
        guard let url = URL(string: MetadataFetcher.normalizeURLString(urlString)),
              let host = url.host?.lowercased(),
              host == "youtube.com" || host.hasSuffix(".youtube.com"),
              url.path.lowercased().contains("/playlist"),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let listId = comps.queryItems?.first(where: { $0.name == "list" })?.value,
              listId.count >= 10 else {
            return nil
        }
        return listId
    }

    public func fetchPlaylist(playlistID: String) async throws -> YouTubePlaylistInfo {
        // 1. Fetch official Atom RSS feed (fast, reliable, gives exact playlist title & channel)
        var title = "Playlist YouTube"
        var videos: [YouTubePlaylistVideo] = []
        var seen = Set<String>()

        if let feedURL = URL(string: "https://www.youtube.com/feeds/videos.xml?playlist_id=\(playlistID)"),
           let (data, resp) = try? await session.data(from: feedURL),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let xml = String(data: data, encoding: .utf8) {
            let parsed = Self.parseAtomFeedXML(xml, playlistID: playlistID)
            if !parsed.title.isEmpty { title = parsed.title }
            for v in parsed.videos where !seen.contains(v.videoID) {
                seen.insert(v.videoID)
                videos.append(v)
            }
        }

        // 2. Also inspect playlist page HTML for playlists longer than 15 videos
        if let pageURL = URL(string: "https://www.youtube.com/playlist?list=\(playlistID)"),
           let (data, resp) = try? await session.data(from: pageURL),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let html = String(data: data, encoding: .utf8) {
            let htmlVideos = Self.parsePlaylistPageHTML(html)
            for v in htmlVideos where !seen.contains(v.videoID) {
                seen.insert(v.videoID)
                videos.append(v)
            }
            if title == "Playlist YouTube",
               let parsedMeta = MetadataFetcher.parseHTMLMetadata(html: html, baseURL: pageURL).title,
               !parsedMeta.isEmpty {
                title = parsedMeta.replacingOccurrences(of: " - YouTube", with: "")
            }
        }

        return YouTubePlaylistInfo(playlistID: playlistID, title: title, videos: videos)
    }

    public static func parseAtomFeedXML(_ xml: String, playlistID: String) -> YouTubePlaylistInfo {
        // Playlist title is the first <title> before <entry>
        let headerPart = xml.components(separatedBy: "<entry>").first ?? xml
        let playlistTitle = firstCapture(in: headerPart, pattern: "<title>([\\s\\S]*?)</title>")
            .flatMap { MetadataFetcher.decodeHTMLEntities($0) } ?? "Playlist YouTube"

        let entries = xml.components(separatedBy: "<entry>").dropFirst()
        var videos: [YouTubePlaylistVideo] = []
        for entry in entries {
            guard let vid = firstCapture(in: entry, pattern: "<yt:videoId>([^<]+)</yt:videoId>") else {
                continue
            }
            let title = firstCapture(in: entry, pattern: "<title>([\\s\\S]*?)</title>")
                .flatMap { MetadataFetcher.decodeHTMLEntities($0) } ?? vid
            let author = firstCapture(in: entry, pattern: "<author>[\\s\\S]*?<name>([\\s\\S]*?)</name>")
                .flatMap { MetadataFetcher.decodeHTMLEntities($0) } ?? ""
            videos.append(YouTubePlaylistVideo(videoID: vid, title: title, author: author))
        }
        return YouTubePlaylistInfo(playlistID: playlistID, title: playlistTitle, videos: videos)
    }

    public static func parsePlaylistPageHTML(_ html: String) -> [YouTubePlaylistVideo] {
        // Matches playlistVideoRenderer entries in ytInitialData JSON
        let pattern = "\"playlistVideoRenderer\":\\{\"videoId\":\"([a-zA-Z0-9_-]{6,20})\".*?\"title\":\\{\"runs\":\\[\\{\"text\":\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return []
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var results: [YouTubePlaylistVideo] = []
        var seen = Set<String>()
        for match in matches {
            guard let idR = Range(match.range(at: 1), in: html),
                  let titleR = Range(match.range(at: 2), in: html) else { continue }
            let vid = String(html[idR])
            guard !seen.contains(vid) else { continue }
            seen.insert(vid)
            let rawTitle = String(html[titleR])
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\u0026", with: "&")
            results.append(YouTubePlaylistVideo(videoID: vid, title: rawTitle))
        }
        return results
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
