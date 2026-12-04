import Foundation

/// Détection des liens de chaîne YouTube : `youtube.com/@pseudo`
/// (et ses onglets), `/channel/UC…`, `/c/nom`, `/user/nom`.
public enum YouTubeChannelResolver {

    public static func isYouTubeHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "youtube.com" || h.hasSuffix(".youtube.com") || h == "youtu.be"
    }

    /// Identifiant de chaîne si l'URL est une page de chaîne : "@pseudo",
    /// "channel/UC…", "c/nom" ou "user/nom". `nil` pour une vidéo ou autre page.
    public static func channelIdentifier(fromURL urlString: String) -> String? {
        guard let url = URL(string: MetadataFetcher.normalizeURLString(urlString)),
              let host = url.host, isYouTubeHost(host), host.lowercased() != "youtu.be" else { return nil }
        if MetadataFetcher.extractYouTubeVideoID(from: url.absoluteString) != nil { return nil }

        let parts = url.pathComponents.filter { $0 != "/" }
        guard let first = parts.first else { return nil }
        if first.hasPrefix("@"), first.count > 1 {
            return first.lowercased()
        }
        if ["channel", "c", "user"].contains(first.lowercased()), parts.count >= 2 {
            let value = first.lowercased() == "channel" ? parts[1] : parts[1].lowercased()
            return "\(first.lowercased())/\(value)"
        }
        return nil
    }

    public static func isChannelURL(_ urlString: String) -> Bool {
        channelIdentifier(fromURL: urlString) != nil
    }
}
