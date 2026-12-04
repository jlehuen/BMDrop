import Foundation

/// Resolves and manages the local BMDrop library directory (SQLite DB + thumbnails + favicons).
/// Shared between the main app and the macOS Share Extension via ~/.config/bmdrop/config.json.
public struct LibraryPaths: Sendable {
    public let rootDirectory: URL
    public let databaseURL: URL
    public let thumbnailsDirectory: URL
    public let faviconsDirectory: URL

    private struct ConfigPayload: Codable {
        var libraryPath: String
    }

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        self.databaseURL = rootDirectory.appendingPathComponent("bmdrop.sqlite", isDirectory: false)
        self.thumbnailsDirectory = rootDirectory.appendingPathComponent("thumbnails", isDirectory: true)
        self.faviconsDirectory = rootDirectory.appendingPathComponent("favicons", isDirectory: true)
    }

    public static var configFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("bmdrop", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public static var defaultRootDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("BMDrop", isDirectory: true)
    }

    public static func current() -> LibraryPaths {
        if let data = try? Data(contentsOf: configFileURL),
           let payload = try? JSONDecoder().decode(ConfigPayload.self, from: data),
           !payload.libraryPath.isEmpty {
            let expanded = (payload.libraryPath as NSString).expandingTildeInPath
            return LibraryPaths(rootDirectory: URL(fileURLWithPath: expanded, isDirectory: true))
        }
        return LibraryPaths(rootDirectory: defaultRootDirectory)
    }

    public static func saveCustomRootDirectory(_ url: URL) throws {
        let dir = configFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload = ConfigPayload(libraryPath: url.path)
        let data = try JSONEncoder().encode(payload)
        try data.write(to: configFileURL, options: .atomic)
    }

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: thumbnailsDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: faviconsDirectory, withIntermediateDirectories: true)
    }

    public func thumbnailURL(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        return thumbnailsDirectory.appendingPathComponent(filename, isDirectory: false)
    }

    public func faviconURL(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        return faviconsDirectory.appendingPathComponent(filename, isDirectory: false)
    }
}
