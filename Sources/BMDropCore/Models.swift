import Foundation

public enum BookmarkMediaType: String, Codable, CaseIterable, Sendable, Hashable {
    case link
    case video
    case article
    case image
    case document

    public var label: String {
        switch self {
        case .link: return "Lien"
        case .video: return "Vidéo"
        case .article: return "Article"
        case .image: return "Image"
        case .document: return "Document"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .link: return "link"
        case .video: return "play.rectangle.fill"
        case .article: return "doc.text.fill"
        case .image: return "photo.fill"
        case .document: return "doc.richtext.fill"
        }
    }
}

public struct Bookmark: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var url: String
    public var title: String
    public var excerpt: String
    public var note: String
    public var domain: String
    public var author: String
    public var mediaType: BookmarkMediaType
    public var collectionId: String?
    public var thumbnailFile: String?
    public var faviconFile: String?
    public var isFavorite: Bool
    public var isTrashed: Bool
    public var isBroken: Bool
    public var isWatched: Bool
    public var rating: Int
    public var durationSeconds: Int?
    public var archivedText: String
    public var archivedAt: Date?
    public var tags: [String]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        url: String,
        title: String,
        excerpt: String = "",
        note: String = "",
        domain: String = "",
        author: String = "",
        mediaType: BookmarkMediaType = .link,
        collectionId: String? = nil,
        thumbnailFile: String? = nil,
        faviconFile: String? = nil,
        isFavorite: Bool = false,
        isTrashed: Bool = false,
        isBroken: Bool = false,
        isWatched: Bool = false,
        rating: Int = 0,
        durationSeconds: Int? = nil,
        archivedText: String = "",
        archivedAt: Date? = nil,
        tags: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.excerpt = excerpt
        self.note = note
        self.domain = domain.isEmpty ? Self.extractDomain(from: url) : domain
        self.author = author
        self.mediaType = mediaType
        self.collectionId = collectionId
        self.thumbnailFile = thumbnailFile
        self.faviconFile = faviconFile
        self.isFavorite = isFavorite
        self.isTrashed = isTrashed
        self.isBroken = isBroken
        self.isWatched = isWatched
        self.rating = Self.clampedRating(rating)
        self.durationSeconds = durationSeconds
        self.archivedText = archivedText
        self.archivedAt = archivedAt
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var isYouTube: Bool {
        let host = domain.lowercased()
        return host.contains("youtube.com") || host.contains("youtu.be")
    }

    public var formattedDuration: String? {
        guard let seconds = durationSeconds, seconds > 0 else { return nil }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    public var hasOfflineArchive: Bool {
        !archivedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func clampedRating(_ value: Int) -> Int {
        min(max(value, 0), 5)
    }

    private enum CodingKeys: String, CodingKey {
        case id, url, title, excerpt, note, domain, author, mediaType,
             collectionId, thumbnailFile, faviconFile, isFavorite, isTrashed,
             isBroken, isWatched, rating, durationSeconds, archivedText,
             archivedAt, tags, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        url = try c.decode(String.self, forKey: .url)
        title = try c.decode(String.self, forKey: .title)
        excerpt = try c.decodeIfPresent(String.self, forKey: .excerpt) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        let decodedDomain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        domain = decodedDomain.isEmpty ? Self.extractDomain(from: url) : decodedDomain
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        mediaType = try c.decodeIfPresent(BookmarkMediaType.self, forKey: .mediaType) ?? .link
        collectionId = try c.decodeIfPresent(String.self, forKey: .collectionId)
        thumbnailFile = try c.decodeIfPresent(String.self, forKey: .thumbnailFile)
        faviconFile = try c.decodeIfPresent(String.self, forKey: .faviconFile)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isTrashed = try c.decodeIfPresent(Bool.self, forKey: .isTrashed) ?? false
        isBroken = try c.decodeIfPresent(Bool.self, forKey: .isBroken) ?? false
        isWatched = try c.decodeIfPresent(Bool.self, forKey: .isWatched) ?? false
        rating = Self.clampedRating(try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds)
        archivedText = try c.decodeIfPresent(String.self, forKey: .archivedText) ?? ""
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public static func extractDomain(from urlString: String) -> String {
        guard let url = URL(string: urlString), let host = url.host else {
            return ""
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

public struct CollectionItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var parentId: String?
    public var icon: String
    public var colorHex: String
    public var sortOrder: Int
    public var bookmarkCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        parentId: String? = nil,
        icon: String = "folder.fill",
        colorHex: String = "#3B82F6",
        sortOrder: Int = 0,
        bookmarkCount: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.parentId = parentId
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.bookmarkCount = bookmarkCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct TagItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { name.lowercased() }
    public var name: String
    public var count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

public enum SidebarSelection: Hashable, Sendable {
    case all
    case unsorted
    case favorites
    case toWatch
    case videos
    case articles
    case images
    case broken
    case trash
    case collection(String)
    case tag(String)
    /// Signets qui sont des pages de chaîne YouTube (youtube.com/@pseudo…).
    case channels
}

public enum BookmarkViewMode: String, CaseIterable, Codable, Sendable {
    case grid
    case list
    case compact

    public var label: String {
        switch self {
        case .grid: return "Cartes"
        case .list: return "Liste"
        case .compact: return "Compact"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet.below.rectangle"
        case .compact: return "list.bullet"
        }
    }
}

public enum BookmarkSortOrder: String, CaseIterable, Codable, Sendable {
    case newestFirst
    case oldestFirst
    case ratingDescending
    case durationAscending
    case durationDescending
    case titleAscending
    case domainAscending

    public var label: String {
        switch self {
        case .newestFirst: return "Plus récents"
        case .oldestFirst: return "Plus anciens"
        case .ratingDescending: return "Mieux notés"
        case .durationAscending: return "Durée (courtes → longues)"
        case .durationDescending: return "Durée (longues → courtes)"
        case .titleAscending: return "Titre (A → Z)"
        case .domainAscending: return "Domaine (A → Z)"
        }
    }
}

public struct SidebarCounts: Sendable, Equatable {
    public var all: Int = 0
    public var unsorted: Int = 0
    public var favorites: Int = 0
    public var toWatch: Int = 0
    public var videos: Int = 0
    public var articles: Int = 0
    public var images: Int = 0
    public var broken: Int = 0
    public var trash: Int = 0

    public init(
        all: Int = 0,
        unsorted: Int = 0,
        favorites: Int = 0,
        toWatch: Int = 0,
        videos: Int = 0,
        articles: Int = 0,
        images: Int = 0,
        broken: Int = 0,
        trash: Int = 0
    ) {
        self.all = all
        self.unsorted = unsorted
        self.favorites = favorites
        self.toWatch = toWatch
        self.videos = videos
        self.articles = articles
        self.images = images
        self.broken = broken
        self.trash = trash
    }
}
