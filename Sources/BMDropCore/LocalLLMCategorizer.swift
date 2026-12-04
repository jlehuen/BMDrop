import Foundation

public enum LocalLLMError: Error, LocalizedError {
    case unreachable
    case invalidResponse(String)
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .unreachable:
            return "Serveur Ollama local injoignable (vérifiez qu'Ollama est lancé sur 127.0.0.1:11434)."
        case .invalidResponse(let detail):
            return "Réponse LLM invalide : \(detail)"
        case .httpStatus(let code):
            return "Erreur HTTP Ollama (\(code))."
        }
    }
}

public struct LLMCategoryAssignment: Codable, Sendable, Equatable {
    public var index: Int
    public var category: String
    public var isNew: Bool?
    public var tags: [String]?

    private enum CodingKeys: String, CodingKey {
        case index
        case category
        case isNew = "is_new"
        case tags
    }

    public init(index: Int, category: String, isNew: Bool? = nil, tags: [String]? = nil) {
        self.index = index
        self.category = category
        self.isNew = isNew
        self.tags = tags
    }
}

public struct LLMNewCategoryProposal: Identifiable, Hashable, Sendable {
    public var id: String { name.lowercased() }
    public var name: String
    public var reason: String
    public var itemIds: [String]

    public init(name: String, reason: String = "", itemIds: [String] = []) {
        self.name = name
        self.reason = reason
        self.itemIds = itemIds
    }
}

public struct LLMBatchExchange: Identifiable, Sendable, Equatable {
    public let id: Int
    public let model: String
    public let temperature: Double
    public let itemCount: Int
    public let systemPrompt: String
    public let userPrompt: String
    public let rawResponse: String?

    public init(
        id: Int,
        model: String,
        temperature: Double,
        itemCount: Int,
        systemPrompt: String,
        userPrompt: String,
        rawResponse: String? = nil
    ) {
        self.id = id
        self.model = model
        self.temperature = temperature
        self.itemCount = itemCount
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
        self.rawResponse = rawResponse
    }
}

public struct LLMCategorizationResult: Sendable {
    public var items: [ScannedWebloc]
    public var newCategoryProposals: [LLMNewCategoryProposal]
    public var batchExchanges: [LLMBatchExchange]

    public init(
        items: [ScannedWebloc],
        newCategoryProposals: [LLMNewCategoryProposal],
        batchExchanges: [LLMBatchExchange] = []
    ) {
        self.items = items
        self.newCategoryProposals = newCategoryProposals
        self.batchExchanges = batchExchanges
    }
}

/// Local LLM categorizer talking to Ollama (`http://127.0.0.1:11434`).
/// Balances existing collections with proactive AI proposals for better new categories when relevant.
public struct LocalLLMCategorizer: Sendable {
    public static let defaultBaseURL = "http://127.0.0.1:11434"
    public static let defaultTemperature: Double = 0.15
    public static let defaultBatchSize: Int = 10
    public let baseURL: String

    public init(baseURL: String = LocalLLMCategorizer.defaultBaseURL) {
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private struct TagsResponse: Decodable {
        struct ModelEntry: Decodable {
            let name: String
        }
        let models: [ModelEntry]?
    }

    private struct ChatRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        struct Options: Encodable {
            let temperature: Double
        }
        let model: String
        let stream: Bool
        let format: String
        let options: Options
        let messages: [Message]
    }

    private struct ChatResponse: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message?
    }

    public struct RawNewCategorySuggestion: Decodable, Sendable, Equatable {
        public let name: String
        public let reason: String?
        public let indices: [Int]?
    }

    public struct ParsedBatchResponse: Sendable {
        public let items: [LLMCategoryAssignment]
        public let suggestedNewCategories: [RawNewCategorySuggestion]
    }

    private struct AssignmentEnvelope: Decodable {
        let items: [LLMCategoryAssignment]?
        let suggestedNewCategories: [RawNewCategorySuggestion]?

        private enum CodingKeys: String, CodingKey {
            case items
            case suggestedNewCategories = "suggested_new_categories"
        }
    }

    /// Selects the best default Ollama model: saved preference if installed, otherwise prefers
    /// generalist multilingual models (qwen2.5, mistral, llama, gemma) over code-specialized models.
    public static func preferredModel(from models: [String], savedModel: String?) -> String {
        if let saved = savedModel, !saved.isEmpty, models.contains(saved) {
            return saved
        }
        let nonCoder = models.filter { !$0.lowercased().contains("coder") && !$0.lowercased().contains("embed") }
        let preferredPrefixes = ["qwen2.5:", "mistral-nemo", "mistral", "llama3", "gemma"]
        for prefix in preferredPrefixes {
            if let match = nonCoder.first(where: { $0.lowercased().hasPrefix(prefix) }) {
                return match
            }
        }
        return nonCoder.first ?? models.first ?? ""
    }

    /// Queries Ollama `/api/tags` with a short timeout to list locally installed models.
    public func fetchAvailableModels() async -> [String] {
        guard let url = URL(string: "\(baseURL)/api/tags") else { return [] }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.0
        cfg.timeoutIntervalForResource = 3.0
        let session = URLSession(configuration: cfg)

        do {
            let (data, resp) = try await session.data(from: url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
            let decoded = try JSONDecoder().decode(TagsResponse.self, from: data)
            return (decoded.models ?? []).map(\.name).sorted()
        } catch {
            return []
        }
    }

    /// Builds the exact system prompt sent to Ollama for a given collection hierarchy and previously proposed categories.
    public static func buildSystemPrompt(
        existingCollections: [ExistingCollectionContext],
        alreadyProposedNames: [String] = []
    ) -> String {
        let existingDescription = formatHierarchyForPrompt(existingCollections)
        let sortedProposed = alreadyProposedNames.sorted()
        let alreadyProposedHint = sortedProposed.isEmpty
            ? ""
            : "\nNouvelles catégories déjà proposées sur les lots précédents (réutilise-les si pertinent) : \(sortedProposed.joined(separator: ", "))."

        return """
        Tu es un assistant intelligent de classement de signets web et vidéos en français.
        \(existingDescription)\(alreadyProposedHint)

        Règles :
        1. COLLECTIONS EXISTANTES : Utilise une collection existante (en privilégiant la sous-collection feuille la plus précise) UNIQUEMENT si elle correspond réellement au sujet du lien. Mets alors son nom exact (sans chemin parent) et "is_new": false.
        2. MEILLEURE NOUVELLE CATÉGORIE : Ne force JAMAIS un lien dans une collection existante trop vague ou hors sujet. Si une nouvelle catégorie courte en français (1 à 3 mots, majuscule initiale) décrit nettement mieux un lien ou un groupe de liens, propose-la directement avec "is_new": true !
        3. PROPOSITIONS EXPLICITES : Liste dans "suggested_new_categories" toutes les nouvelles catégories que tu juges pertinentes à créer pour ce lot (avec leur nom, une courte raison en français et les indices des liens concernés). Tu peux aussi y suggérer une catégorie plus précise même pour des liens provisoirement mis dans une collection générale.
        4. FORMAT JSON STRICT UNIQUEMENT :
        {"items":[{"index":0,"category":"NomCatégorie","is_new":false}],"suggested_new_categories":[{"name":"NouvelleCatégorie","reason":"Courte justification","indices":[0,1]}]}
        """
    }

    /// Builds the exact user prompt sent to Ollama for a single batch slice.
    public static func buildUserPrompt(for slice: [ScannedWebloc]) -> String {
        let promptLines = slice.enumerated().map { offset, item -> String in
            let folderInfo = item.sourceSubfolder.map { " | dossier: \($0)" } ?? ""
            let kindInfo = item.mediaType == .video ? " [vidéo]" : ""
            return "[\(offset)]\(kindInfo) titre: \(item.title) | domaine: \(item.domain)\(folderInfo) | url: \(item.url.prefix(120))"
        }.joined(separator: "\n")

        return "Classe ces \(slice.count) liens et propose de nouvelles catégories si pertinent :\n\(promptLines)"
    }

    /// Generates a read-only preview of all batch prompts that will be sent to Ollama.
    public static func previewExchanges(
        items: [ScannedWebloc],
        existingCollections: [ExistingCollectionContext],
        model: String,
        batchSize: Int = LocalLLMCategorizer.defaultBatchSize
    ) -> [LLMBatchExchange] {
        guard !items.isEmpty, batchSize > 0 else { return [] }
        let baseSystemPrompt = buildSystemPrompt(existingCollections: existingCollections)
        var previews: [LLMBatchExchange] = []
        var batchNumber = 1
        for start in stride(from: 0, to: items.count, by: batchSize) {
            let end = min(start + batchSize, items.count)
            let slice = Array(items[start..<end])
            previews.append(LLMBatchExchange(
                id: batchNumber,
                model: model,
                temperature: defaultTemperature,
                itemCount: slice.count,
                systemPrompt: baseSystemPrompt,
                userPrompt: buildUserPrompt(for: slice),
                rawResponse: nil
            ))
            batchNumber += 1
        }
        return previews
    }

    /// Classifies scanned `.webloc` items in compact batches (10 items) against the user's real collection hierarchy
    /// AND collects explicit AI proposals for new categories when existing ones are not ideal.
    public func categorize(
        items: [ScannedWebloc],
        existingCollections: [ExistingCollectionContext],
        model: String,
        batchSize: Int = LocalLLMCategorizer.defaultBatchSize,
        onBatchProgress: (@Sendable (Int, Int) -> Void)? = nil,
        onBatchExchange: (@Sendable (LLMBatchExchange) -> Void)? = nil
    ) async throws -> LLMCategorizationResult {
        guard !items.isEmpty else {
            return LLMCategorizationResult(items: items, newCategoryProposals: [], batchExchanges: [])
        }
        guard let chatURL = URL(string: "\(baseURL)/api/chat") else {
            throw LocalLLMError.unreachable
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 90
        cfg.timeoutIntervalForResource = 180
        let session = URLSession(configuration: cfg)

        var existingCanonical: [String: String] = [:]
        for col in existingCollections {
            existingCanonical[col.name.lowercased()] = col.name
            existingCanonical[col.fullPath.lowercased()] = col.name
        }

        var result = items
        let total = items.count
        var processed = 0
        var proposalsByLower: [String: LLMNewCategoryProposal] = [:]
        var batchExchanges: [LLMBatchExchange] = []
        var batchNumber = 0

        for start in stride(from: 0, to: total, by: batchSize) {
            batchNumber += 1
            let end = min(start + batchSize, total)
            let slice = Array(result[start..<end])

            let alreadyProposedNames = proposalsByLower.values.map(\.name)
            let systemPrompt = Self.buildSystemPrompt(
                existingCollections: existingCollections,
                alreadyProposedNames: alreadyProposedNames
            )
            let userPrompt = Self.buildUserPrompt(for: slice)

            let reqBody = ChatRequest(
                model: model,
                stream: false,
                format: "json",
                options: .init(temperature: Self.defaultTemperature),
                messages: [
                    .init(role: "system", content: systemPrompt),
                    .init(role: "user", content: userPrompt)
                ]
            )

            var request = URLRequest(url: chatURL)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(reqBody)

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw LocalLLMError.unreachable
            }

            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw LocalLLMError.httpStatus(http.statusCode)
            }

            let chatResp = try JSONDecoder().decode(ChatResponse.self, from: data)
            guard let content = chatResp.message?.content, !content.isEmpty else {
                throw LocalLLMError.invalidResponse("contenu vide")
            }

            let exchange = LLMBatchExchange(
                id: batchNumber,
                model: model,
                temperature: Self.defaultTemperature,
                itemCount: slice.count,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                rawResponse: content
            )
            batchExchanges.append(exchange)
            onBatchExchange?(exchange)

            let parsed = try Self.parseLLMFullResponse(content)

            // 1. Apply per-item assignments
            for assign in parsed.items {
                let targetIdx = start + assign.index
                guard targetIdx >= start && targetIdx < end else { continue }
                var cleanCat = assign.category.trimmingCharacters(in: .whitespacesAndNewlines)
                if let resolvedFull = existingCanonical[cleanCat.lowercased()] {
                    cleanCat = resolvedFull
                } else if cleanCat.contains(">"),
                          let leaf = cleanCat.split(separator: ">").last?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !leaf.isEmpty {
                    cleanCat = existingCanonical[leaf.lowercased()] ?? leaf
                }

                if !cleanCat.isEmpty {
                    let resolvedCat = existingCanonical[cleanCat.lowercased()] ?? cleanCat
                    result[targetIdx].suggestedCategory = resolvedCat

                    // Also track as a new category proposal if not already an existing collection
                    if existingCanonical[resolvedCat.lowercased()] == nil &&
                        resolvedCat != WeblocCategorizer.defaultFallbackCategory {
                        let key = resolvedCat.lowercased()
                        let itemId = result[targetIdx].id
                        if var existingProp = proposalsByLower[key] {
                            if !existingProp.itemIds.contains(itemId) {
                                existingProp.itemIds.append(itemId)
                                proposalsByLower[key] = existingProp
                            }
                        } else {
                            proposalsByLower[key] = LLMNewCategoryProposal(
                                name: resolvedCat,
                                reason: "Catégorie inférée par l'IA",
                                itemIds: [itemId]
                            )
                        }
                    }
                }
                // Les tags éventuellement renvoyés par le modèle sont ignorés :
                // seul l'utilisateur décide des tags.
            }

            // 2. Merge explicit suggested_new_categories returned by the LLM
            for rawProp in parsed.suggestedNewCategories {
                let cleanName = rawProp.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanName.isEmpty,
                      existingCanonical[cleanName.lowercased()] == nil,
                      cleanName != WeblocCategorizer.defaultFallbackCategory else {
                    continue
                }
                let matchedIds: [String] = (rawProp.indices ?? []).compactMap { offset in
                    let targetIdx = start + offset
                    guard targetIdx >= start && targetIdx < end else { return nil }
                    return result[targetIdx].id
                }
                let reason = (rawProp.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let key = cleanName.lowercased()
                if var existingProp = proposalsByLower[key] {
                    if !reason.isEmpty && (existingProp.reason.isEmpty || existingProp.reason == "Catégorie inférée par l'IA") {
                        existingProp.reason = reason
                    }
                    for mid in matchedIds where !existingProp.itemIds.contains(mid) {
                        existingProp.itemIds.append(mid)
                    }
                    proposalsByLower[key] = existingProp
                } else {
                    proposalsByLower[key] = LLMNewCategoryProposal(
                        name: cleanName,
                        reason: reason.isEmpty ? "Nouvelle catégorie suggérée par l'IA" : reason,
                        itemIds: matchedIds
                    )
                }
            }

            processed = end
            onBatchProgress?(processed, total)
        }

        let sortedProposals = proposalsByLower.values.sorted { lhs, rhs in
            if lhs.itemIds.count != rhs.itemIds.count {
                return lhs.itemIds.count > rhs.itemIds.count
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return LLMCategorizationResult(
            items: result,
            newCategoryProposals: sortedProposals,
            batchExchanges: batchExchanges
        )
    }

    public static func formatHierarchyForPrompt(_ collections: [ExistingCollectionContext]) -> String {
        guard !collections.isEmpty else {
            return "L'utilisateur n'a pas encore de collection : propose des catégories thématiques courtes et cohérentes en français."
        }
        let leaves = collections.filter(\.isLeaf)
        let parents = collections.filter { !$0.isLeaf }

        var sections: [String] = []
        if !leaves.isEmpty {
            let lines = leaves.map { col -> String in
                let parentHint = col.parentPath.map { " (sous \($0))" } ?? ""
                let sampleHint = col.sampleTitles.isEmpty
                    ? ""
                    : " — exemples : \(col.sampleTitles.prefix(3).joined(separator: " ; "))"
                return "- \(col.name)\(parentHint)\(sampleHint)"
            }.joined(separator: "\n")
            sections.append("Sous-collections et collections spécifiques existantes :\n\(lines)")
        }
        if !parents.isEmpty {
            let lines = parents.map { col -> String in
                let parentHint = col.parentPath.map { " (sous \($0))" } ?? ""
                return "- \(col.name)\(parentHint) (dossier parent général)"
            }.joined(separator: "\n")
            sections.append("Dossiers parents généraux (uniquement si le lien est vraiment général) :\n\(lines)")
        }
        return sections.joined(separator: "\n\n")
    }

    public static func parseLLMJSONResponse(_ raw: String) throws -> [LLMCategoryAssignment] {
        try parseLLMFullResponse(raw).items
    }

    public static func parseLLMFullResponse(_ raw: String) throws -> ParsedBatchResponse {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let firstNL = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNL)...])
            }
            if cleaned.hasSuffix("```") {
                cleaned = String(cleaned.dropLast(3))
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let data = cleaned.data(using: .utf8) else {
            throw LocalLLMError.invalidResponse("encodage UTF-8")
        }

        if let env = try? JSONDecoder().decode(AssignmentEnvelope.self, from: data),
           let items = env.items {
            return ParsedBatchResponse(
                items: items,
                suggestedNewCategories: env.suggestedNewCategories ?? []
            )
        }
        if let arr = try? JSONDecoder().decode([LLMCategoryAssignment].self, from: data) {
            return ParsedBatchResponse(items: arr, suggestedNewCategories: [])
        }
        throw LocalLLMError.invalidResponse("structure JSON inattendue")
    }
}
