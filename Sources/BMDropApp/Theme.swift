import AppKit
import BMDropCore
import SwiftUI

public enum Theme {
    /// Destructive action red matching user UI preference: rgb(205, 35, 35).
    public static let dangerRed = Color(red: 205.0 / 255.0, green: 35.0 / 255.0, blue: 35.0 / 255.0)
    public static let accentBlue = Color(red: 37.0 / 255.0, green: 99.0 / 255.0, blue: 235.0 / 255.0)
    public static let youtubeRed = Color(red: 225.0 / 255.0, green: 29.0 / 255.0, blue: 72.0 / 255.0)
    public static let favoriteAmber = Color(red: 245.0 / 255.0, green: 158.0 / 255.0, blue: 11.0 / 255.0)

    public static let collectionPalette: [(name: String, hex: String)] = [
        ("Bleu", "#3B82F6"),
        ("Indigo", "#6366F1"),
        ("Violet", "#8B5CF6"),
        ("Rose", "#EC4899"),
        ("Rouge", "#EF4444"),
        ("Orange", "#F97316"),
        ("Ambre", "#F59E0B"),
        ("Émeraude", "#10B981"),
        ("Sarcelle", "#14B8A6"),
        ("Ardoise", "#64748B")
    ]

    /// Icônes proposées pour les collections, regroupées par thème.
    public static let collectionIconGroups: [(title: String, symbols: [String])] = [
        ("Général", [
            "folder.fill", "tray.full.fill", "archivebox.fill", "bookmark.fill",
            "star.fill", "heart.fill", "flag.fill", "tag.fill", "pin.fill",
            "paperclip", "link", "lightbulb.fill", "sparkles", "bolt.fill",
            "checkmark.seal.fill", "exclamationmark.triangle.fill", "questionmark.circle.fill",
            "flame.fill", "crown.fill", "trophy.fill"
        ]),
        ("Médias", [
            "play.rectangle.fill", "film.fill", "tv.fill", "video.fill",
            "music.note", "music.note.list", "headphones", "mic.fill",
            "waveform", "radio.fill", "camera.fill", "photo.fill",
            "photo.on.rectangle.angled", "gamecontroller.fill", "theatermasks.fill",
            "popcorn.fill", "dice.fill", "puzzlepiece.fill"
        ]),
        ("Savoir", [
            "book.fill", "books.vertical.fill", "text.book.closed.fill", "book.closed.fill",
            "graduationcap.fill", "newspaper.fill", "doc.text.fill", "doc.richtext.fill",
            "list.bullet.clipboard.fill", "quote.bubble.fill", "brain.head.profile",
            "magnifyingglass", "globe", "function", "sum", "atom",
            "flask.fill", "testtube.2", "studentdesk", "building.columns.fill"
        ]),
        ("Tech", [
            "cpu.fill", "memorychip.fill", "terminal.fill",
            "chevron.left.forwardslash.chevron.right", "curlybraces",
            "desktopcomputer", "laptopcomputer", "iphone", "keyboard",
            "server.rack", "externaldrive.fill", "network", "wifi",
            "antenna.radiowaves.left.and.right", "cloud.fill", "gearshape.fill",
            "wrench.and.screwdriver.fill", "hammer.fill", "ladybug.fill",
            "lock.fill", "key.fill", "apple.logo"
        ]),
        ("Création", [
            "paintbrush.fill", "paintbrush.pointed.fill", "paintpalette.fill",
            "pencil", "square.and.pencil", "scissors", "ruler.fill",
            "camera.aperture", "wand.and.stars", "cube.fill", "photo.artframe",
            "textformat", "rectangle.3.group.fill", "square.grid.2x2.fill"
        ]),
        ("Vie pratique", [
            "house.fill", "cart.fill", "bag.fill", "creditcard.fill",
            "banknote.fill", "chart.line.uptrend.xyaxis", "briefcase.fill",
            "building.2.fill", "calendar", "clock.fill", "gift.fill",
            "fork.knife", "cup.and.saucer.fill", "wineglass.fill",
            "cross.case.fill", "pills.fill", "stethoscope", "bed.double.fill"
        ]),
        ("Personnes & communication", [
            "person.fill", "person.2.fill", "person.3.fill", "figure.and.child.holdinghands",
            "envelope.fill", "bubble.left.and.bubble.right.fill", "phone.fill",
            "megaphone.fill", "bell.fill", "at", "hand.thumbsup.fill", "hands.sparkles.fill"
        ]),
        ("Sport, nature & voyage", [
            "figure.run", "figure.hiking", "bicycle", "dumbbell.fill",
            "sportscourt.fill", "soccerball", "tennis.racket", "pawprint.fill",
            "leaf.fill", "tree.fill", "mountain.2.fill", "sun.max.fill",
            "moon.fill", "cloud.sun.fill", "snowflake", "drop.fill",
            "car.fill", "airplane", "tram.fill", "sailboat.fill",
            "map.fill", "mappin.and.ellipse", "globe.europe.africa.fill", "suitcase.fill"
        ])
    ]

    /// Liste à plat (compatibilité).
    public static var collectionIcons: [String] {
        collectionIconGroups.flatMap(\.symbols)
    }

    public static func color(fromHex hex: String) -> Color {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return accentBlue
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

/// Lightweight in-memory NSImage cache for local thumbnails and favicons.
@MainActor
public final class LocalImageCache {
    public static let shared = LocalImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 400
    }

    public func image(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard FileManager.default.fileExists(atPath: url.path),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        cache.setObject(img, forKey: key)
        return img
    }

    public func invalidate(url: URL?) {
        guard let url else { return }
        cache.removeObject(forKey: url.path as NSString)
    }
}

public extension Date {
    var relativeFrenchString: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}
