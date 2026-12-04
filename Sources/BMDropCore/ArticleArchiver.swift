import Foundation

/// Extracts clean, readable offline text from web pages for Reader Mode and FTS5 full-text search.
public struct ArticleArchiver: Sendable {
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

    public func fetchReadableText(from urlString: String) async throws -> String {
        guard let url = URL(string: MetadataFetcher.normalizeURLString(urlString)) else {
            return ""
        }
        let (data, _) = try await session.data(from: url)
        let html = String(data: data.prefix(1024 * 1024), encoding: .utf8)
            ?? String(data: data.prefix(1024 * 1024), encoding: .isoLatin1)
            ?? ""
        return Self.extractReadableText(fromHTML: html)
    }

    public static func extractReadableText(fromHTML html: String) -> String {
        guard !html.isEmpty else { return "" }

        // Prefer <article>, then <main>, then <body>
        var body = extractInnerHTML(tag: "article", in: html)
            ?? extractInnerHTML(tag: "main", in: html)
            ?? extractInnerHTML(tag: "body", in: html)
            ?? html

        // Strip non-content blocks
        let noisyTags = ["script", "style", "noscript", "nav", "header", "footer", "aside", "svg", "form", "iframe"]
        for tag in noisyTags {
            body = replacingRegex(in: body, pattern: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: "")
        }

        // Preserve block structure
        body = replacingRegex(in: body, pattern: "<h1\\b[^>]*>", with: "\n\n# ")
        body = replacingRegex(in: body, pattern: "<h2\\b[^>]*>", with: "\n\n## ")
        body = replacingRegex(in: body, pattern: "<h3\\b[^>]*>", with: "\n\n### ")
        body = replacingRegex(in: body, pattern: "</h[1-6]>", with: "\n")
        body = replacingRegex(in: body, pattern: "<li\\b[^>]*>", with: "\n• ")
        body = replacingRegex(in: body, pattern: "<(?:p|div|section|blockquote|pre|tr|br)\\b[^>]*/?>", with: "\n")
        body = replacingRegex(in: body, pattern: "</(?:p|div|section|blockquote|pre|li|tr)>", with: "\n")

        // Strip remaining HTML tags
        body = replacingRegex(in: body, pattern: "<[^>]+>", with: "")

        // Decode entities
        let decoded = MetadataFetcher.decodeHTMLEntities(body) ?? body

        // Normalize whitespace into clean paragraphs
        let rawLines = decoded.components(separatedBy: .newlines)
        var cleaned: [String] = []
        for line in rawLines {
            let trimmed = line
                .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if cleaned.last != "" {
                    cleaned.append("")
                }
            } else {
                cleaned.append(trimmed)
            }
        }
        return cleaned.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractInnerHTML(tag: String, in html: String) -> String? {
        let pattern = "<\(tag)\\b[^>]*>([\\s\\S]*?)</\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        let content = String(html[range])
        return content.count > 120 ? content : nil
    }

    private static func replacingRegex(in text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
