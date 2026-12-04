import Foundation

/// Détection et préparation de l'extension navigateur BMDrop (Brave, Chrome, Edge…).
///
/// Chrome et ses dérivés n'autorisent pas une application à installer seule une
/// extension non publiée : BMDrop prépare le dossier à un emplacement fixe, ouvre la
/// page des extensions du navigateur et guide l'utilisateur (« Charger l'extension
/// non empaquetée »). La détection lit les préférences de chaque profil.
public extension BrowserKind {
    var isChromium: Bool { chromiumDataPath != nil }

    /// Identifiant de l'application, pour l'ouvrir sur sa page d'extensions.
    var bundleIdentifier: String? {
        switch self {
        case .chrome: return "com.google.Chrome"
        case .brave: return "com.brave.Browser"
        case .edge: return "com.microsoft.edgemac"
        case .vivaldi: return "com.vivaldi.Vivaldi"
        case .chromium: return "org.chromium.Chromium"
        case .opera: return "com.operasoftware.Opera"
        case .safari: return "com.apple.Safari"
        case .firefox: return "org.mozilla.firefox"
        }
    }

    /// Page des extensions du navigateur.
    var extensionsPageURL: URL? {
        switch self {
        case .chrome, .chromium: return URL(string: "chrome://extensions")
        case .brave: return URL(string: "brave://extensions")
        case .edge: return URL(string: "edge://extensions")
        case .vivaldi: return URL(string: "vivaldi://extensions")
        case .opera: return URL(string: "opera://extensions")
        case .safari, .firefox: return nil
        }
    }
}

public struct BrowserExtensionStatus: Identifiable, Sendable, Hashable {
    public let browser: BrowserKind
    /// Profils du navigateur (nom affiché) et présence de l'extension dans chacun.
    public let profiles: [Profile]

    public struct Profile: Sendable, Hashable {
        public let name: String
        public let isInstalled: Bool
    }

    public var id: String { browser.rawValue }
    public var isInstalledSomewhere: Bool { profiles.contains { $0.isInstalled } }
    public var isInstalledEverywhere: Bool { !profiles.isEmpty && profiles.allSatisfy(\.isInstalled) }
}

public enum BrowserExtensionManager {
    /// Nom déclaré dans `browser-extension/manifest.json`.
    public static let extensionName = "BMDrop"

    /// Emplacement fixe de l'extension sur le Mac (le navigateur la recharge depuis ce dossier).
    public static var installDirectory: URL {
        LibraryPaths.defaultRootDirectory.appendingPathComponent("browser-extension", isDirectory: true)
    }

    // MARK: - Détection

    /// État de l'extension pour chaque navigateur Chromium installé.
    public static func statuses(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [BrowserExtensionStatus] {
        let fm = FileManager.default
        var result: [BrowserExtensionStatus] = []
        for browser in BrowserKind.allCases where browser.isChromium {
            guard let rel = browser.chromiumDataPath else { continue }
            let root = home.appendingPathComponent(rel, isDirectory: true)
            guard fm.fileExists(atPath: root.path) else { continue }

            var profileDirs: [(name: String, url: URL)] = []
            if fm.fileExists(atPath: root.appendingPathComponent("Preferences").path) {
                profileDirs.append((browser.displayName, root))      // Opera : profil à la racine
            } else {
                let names = profileDisplayNames(root: root)
                let dirs = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? [])
                    .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
                    .filter { fm.fileExists(atPath: root.appendingPathComponent($0).appendingPathComponent("Preferences").path) }
                    .sorted { a, b in a == "Default" ? true : (b == "Default" ? false : a.localizedStandardCompare(b) == .orderedAscending) }
                profileDirs = dirs.map { (names[$0] ?? $0, root.appendingPathComponent($0, isDirectory: true)) }
            }
            guard !profileDirs.isEmpty else { continue }
            result.append(BrowserExtensionStatus(
                browser: browser,
                profiles: profileDirs.map { .init(name: $0.name, isInstalled: isInstalled(inProfile: $0.url)) }
            ))
        }
        return result
    }

    /// L'extension BMDrop est-elle chargée dans ce profil ? (préférences du profil)
    public static func isInstalled(inProfile profile: URL) -> Bool {
        for file in ["Secure Preferences", "Preferences"] {
            guard let data = try? Data(contentsOf: profile.appendingPathComponent(file)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let extensions = json["extensions"] as? [String: Any],
                  let settings = extensions["settings"] as? [String: Any] else { continue }
            for case let entry as [String: Any] in settings.values {
                if (entry["manifest"] as? [String: Any])?["name"] as? String == extensionName {
                    return true
                }
                guard let path = entry["path"] as? String, !path.isEmpty else { continue }
                let dir = path.hasPrefix("/")
                    ? URL(fileURLWithPath: path, isDirectory: true)
                    : profile.appendingPathComponent("Extensions").appendingPathComponent(path)
                if manifestName(in: dir) == extensionName { return true }
            }
        }
        return false
    }

    static func manifestName(in directory: URL) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["name"] as? String
    }

    static func manifestVersion(in directory: URL) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["version"] as? String
    }

    private static func profileDisplayNames(root: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: Any] else { return [:] }
        var names: [String: String] = [:]
        for (dir, info) in cache {
            if let name = (info as? [String: Any])?["name"] as? String { names[dir] = name }
        }
        return names
    }

    // MARK: - Préparation du dossier

    /// Copie l'extension embarquée dans l'app vers `installDirectory` (remplace la version
    /// précédente). Renvoie le dossier installé.
    @discardableResult
    public static func prepareInstallFolder(from bundled: URL, to destination: URL = installDirectory) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: bundled, to: destination)
        return destination
    }

    /// Met à jour silencieusement le dossier installé si l'app embarque une autre version
    /// (le navigateur la prend en compte au prochain rechargement de l'extension).
    /// Ne fait rien si l'extension n'a jamais été préparée.
    @discardableResult
    public static func refreshInstalledFolderIfNeeded(from bundled: URL, at destination: URL = installDirectory) -> Bool {
        guard FileManager.default.fileExists(atPath: destination.path),
              let bundledVersion = manifestVersion(in: bundled),
              manifestVersion(in: destination) != bundledVersion else { return false }
        return (try? prepareInstallFolder(from: bundled, to: destination)) != nil
    }
}
