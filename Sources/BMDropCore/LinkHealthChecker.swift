import Foundation

public struct LinkHealthResult: Sendable {
    public let bookmarkId: String
    public let isBroken: Bool
    public let statusCode: Int?

    public init(bookmarkId: String, isBroken: Bool, statusCode: Int? = nil) {
        self.bookmarkId = bookmarkId
        self.isBroken = isBroken
        self.statusCode = statusCode
    }
}

/// Checks whether bookmarks (including YouTube videos) are still reachable or dead/private.
public struct LinkHealthChecker: Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 8
            cfg.timeoutIntervalForResource = 12
            cfg.httpAdditionalHeaders = [
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
            ]
            self.session = URLSession(configuration: cfg)
        }
    }

    public func check(bookmark: Bookmark) async -> LinkHealthResult {
        // Dedicated YouTube check via oEmbed (accurately detects deleted/private videos!)
        if let videoID = MetadataFetcher.extractYouTubeVideoID(from: bookmark.url) {
            let watchURL = "https://www.youtube.com/watch?v=\(videoID)"
            if let encoded = watchURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let oembedURL = URL(string: "https://www.youtube.com/oembed?url=\(encoded)&format=json") {
                do {
                    let (_, response) = try await session.data(from: oembedURL)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    let broken = (code == 401 || code == 403 || code == 404)
                    return LinkHealthResult(bookmarkId: bookmark.id, isBroken: broken, statusCode: code)
                } catch {
                    return LinkHealthResult(bookmarkId: bookmark.id, isBroken: true, statusCode: nil)
                }
            }
        }

        guard let url = URL(string: MetadataFetcher.normalizeURLString(bookmark.url)) else {
            return LinkHealthResult(bookmarkId: bookmark.id, isBroken: true, statusCode: nil)
        }

        // Try lightweight HEAD first, fallback to GET if server rejects HEAD (405/403)
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        do {
            let (_, resp) = try await session.data(for: headReq)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<400).contains(code) {
                return LinkHealthResult(bookmarkId: bookmark.id, isBroken: false, statusCode: code)
            }
            if code == 405 || code == 403 || code == 400 {
                var getReq = URLRequest(url: url)
                getReq.httpMethod = "GET"
                let (_, getResp) = try await session.data(for: getReq)
                let getCode = (getResp as? HTTPURLResponse)?.statusCode ?? 0
                let broken = (getCode == 404 || getCode == 410 || getCode >= 500 || getCode == 0)
                return LinkHealthResult(bookmarkId: bookmark.id, isBroken: broken, statusCode: getCode)
            }
            let broken = (code == 404 || code == 410 || code >= 500 || code == 0)
            return LinkHealthResult(bookmarkId: bookmark.id, isBroken: broken, statusCode: code)
        } catch {
            return LinkHealthResult(bookmarkId: bookmark.id, isBroken: true, statusCode: nil)
        }
    }
}
