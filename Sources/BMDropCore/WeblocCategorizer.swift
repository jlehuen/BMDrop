import Foundation

/// Snapshot of an existing user collection with its hierarchical parent path, leaf status,
/// and sample bookmark titles so the local LLM understands the user's real taxonomy.
public struct ExistingCollectionContext: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var parentPath: String?
    public var isLeaf: Bool
    public var icon: String
    public var colorHex: String
    public var sampleTitles: [String]

    public var fullPath: String {
        if let parentPath, !parentPath.isEmpty {
            return "\(parentPath) > \(name)"
        }
        return name
    }

    public init(
        id: String,
        name: String,
        parentPath: String? = nil,
        isLeaf: Bool = true,
        icon: String = "folder.fill",
        colorHex: String = "#3B82F6",
        sampleTitles: [String] = []
    ) {
        self.id = id
        self.name = name
        self.parentPath = parentPath
        self.isLeaf = isLeaf
        self.icon = icon
        self.colorHex = colorHex
        self.sampleTitles = sampleTitles
    }
}

/// Fast local pre-categorizer (zero external JSON) used before / when local LLM (Ollama) is unavailable.
/// Uses the user's existing AutoRules, existing collection names, and source subfolders.
public struct WeblocCategorizer: Sendable {
    public static let defaultFallbackCategory = "À trier"

    /// Nom de la collection racine épinglée qui reçoit les imports.
    public static let importRootName = "Importés"
    /// Ancien nom, encore reconnu (renommé automatiquement au lancement).
    public static let legacyImportRootName = "Import"

    public static func isImportRootName(_ name: String) -> Bool {
        [importRootName, legacyImportRootName].contains {
            name.compare($0, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }

    public init() {}

    /// Builds the hierarchical context of existing collections (excluding the staging "Import" root and its descendants)
    /// along with up to 5 recent bookmark titles per collection. Leaf sub-collections are listed first.
    public static func buildExistingCollectionContexts(from database: DatabaseManager) -> [ExistingCollectionContext] {
        guard let collections = try? database.fetchCollections() else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })

        let importRootIds = Set(
            collections
                .filter { $0.parentId == nil && isImportRootName($0.name) }
                .map(\.id)
        )

        func isInsideImport(_ col: CollectionItem) -> Bool {
            var cur: CollectionItem? = col
            var hops = 0
            while let node = cur, hops < 20 {
                if importRootIds.contains(node.id) { return true }
                cur = node.parentId.flatMap { byId[$0] }
                hops += 1
            }
            return false
        }

        let relevant = collections.filter { !isInsideImport($0) }
        let parentIdsWithChildren = Set(relevant.compactMap(\.parentId))

        func ancestorPath(for col: CollectionItem) -> String? {
            var parts: [String] = []
            var curParentId = col.parentId
            var hops = 0
            while let pid = curParentId, let parent = byId[pid], hops < 20 {
                parts.append(parent.name)
                curParentId = parent.parentId
                hops += 1
            }
            guard !parts.isEmpty else { return nil }
            return parts.reversed().joined(separator: " > ")
        }

        let allBookmarks = (try? database.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst)) ?? []
        let byCollection = Dictionary(grouping: allBookmarks, by: { $0.collectionId })

        let contexts = relevant.map { col in
            let samples = (byCollection[col.id] ?? []).prefix(5).map(\.title)
            return ExistingCollectionContext(
                id: col.id,
                name: col.name,
                parentPath: ancestorPath(for: col),
                isLeaf: !parentIdsWithChildren.contains(col.id),
                icon: col.icon,
                colorHex: col.colorHex,
                sampleTitles: samples
            )
        }

        // Leaf sub-collections first so the LLM prioritizes specific sub-categories over broad parents
        return contexts.sorted { lhs, rhs in
            if lhs.isLeaf != rhs.isLeaf { return lhs.isLeaf }
            return lhs.fullPath.localizedCaseInsensitiveCompare(rhs.fullPath) == .orderedAscending
        }
    }

    public func categorize(
        items: [ScannedWebloc],
        existingCollections: [ExistingCollectionContext] = []
    ) -> [ScannedWebloc] {
        return items.map { item in
            var copy = item
            copy.suggestedCategory = proposeFallbackCategory(
                for: item,
                existingCollections: existingCollections
            )
            return copy
        }
    }

    private func proposeFallbackCategory(
        for item: ScannedWebloc,
        existingCollections: [ExistingCollectionContext]
    ) -> String {
        // 1. Direct match against user's existing collection names (leaf collections checked first)
        let searchable = [
            item.sourceSubfolder ?? "",
            item.title,
            item.domain
        ].joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        for col in existingCollections {
            let needle = col.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            guard needle.count >= 3 else { continue }
            if searchable.contains(needle) {
                return col.name
            }
        }

        // 2. Meaningful subfolder name if the user already grouped files on disk
        if let sub = item.sourceSubfolder?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sub.isEmpty,
           !Self.genericFolderNames.contains(sub.lowercased()) {
            return sub
        }

        // 3. Neutral staging bucket
        return Self.defaultFallbackCategory
    }

    private func normalizeTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for t in tags {
            let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let k = clean.lowercased()
            if !seen.contains(k) {
                seen.insert(k)
                result.append(clean)
            }
        }
        return result
    }

    private static let genericFolderNames: Set<String> = [
        "import", "liens", "links", "bookmarks", "favoris", "signets",
        "divers", "misc", "autres", "temp", "tmp", "bureau", "desktop",
        "downloads", "téléchargements", "new folder", "nouveau dossier"
    ]
}
