import AppKit
import BMDropCore
import SwiftUI

public struct WeblocImportDraft: Identifiable, Sendable {
    public let id = UUID()
    public let rootName: String
    public let items: [ScannedWebloc]
    public let skippedInvalidCount: Int
    public let existingCollections: [ExistingCollectionContext]
}

/// Interactive preview modal shown after dropping a folder or .webloc files.
/// Automatically invokes local Ollama (when running) to classify items into the user's existing collections,
/// surfaces explicit AI proposals for new categories, and lets the user create custom categories anywhere.
struct WeblocImportSheet: View {
    private static let createCategorySentinel = "__bmdrop_create_new_category__"

    let draft: WeblocImportDraft
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var items: [ScannedWebloc]
    @State private var selectedCategoryFilter: String? = nil // nil = all
    @State private var customCategories: [String] = []
    @State private var renamingCategory: String? = nil
    @State private var renameDraftText: String = ""
    @State private var isAddingNewCategory: Bool = false
    @State private var creatingCategoryForItemIndex: Int? = nil
    @State private var newCategoryName: String = ""

    // Local Ollama LLM state
    @State private var ollamaModels: [String] = []
    @State private var selectedModel: String = ""
    @State private var isCheckingOllama: Bool = true
    @State private var isRunningLLM: Bool = false
    @State private var llmCompletedOnce: Bool = false
    @State private var llmProgressText: String = ""
    @State private var llmErrorText: String? = nil
    @State private var llmTask: Task<Void, Never>? = nil
    @State private var aiNewCategoryProposals: [LLMNewCategoryProposal] = []
    @State private var llmExchanges: [LLMBatchExchange] = []
    @State private var isShowingPromptViewer: Bool = false

    init(draft: WeblocImportDraft, state: AppState) {
        self.draft = draft
        self.state = state
        _items = State(initialValue: draft.items)
    }

    private var existingByLowerName: [String: ExistingCollectionContext] {
        Dictionary(
            draft.existingCollections.map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func isExistingCollection(_ name: String) -> Bool {
        existingByLowerName[name.lowercased()] != nil
    }

    private var activeCategoryNames: [String] {
        var set = Set(items.map(\.suggestedCategory))
        for c in customCategories { set.insert(c) }
        return set.sorted { lhs, rhs in
            let lExisting = isExistingCollection(lhs)
            let rExisting = isExistingCollection(rhs)
            if lExisting != rExisting { return lExisting }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    /// Choices shown in each item's Picker: all active categories + all existing collections + AI proposed categories.
    private var pickerCategoryChoices: [String] {
        var set = Set(activeCategoryNames)
        for col in draft.existingCollections {
            set.insert(col.name)
        }
        for prop in aiNewCategoryProposals {
            set.insert(prop.name)
        }
        return set.sorted { lhs, rhs in
            let lExisting = isExistingCollection(lhs)
            let rExisting = isExistingCollection(rhs)
            if lExisting != rExisting { return lExisting }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    private var filteredItemIndices: [Int] {
        items.indices.filter { idx in
            guard let cat = selectedCategoryFilter else { return true }
            return items[idx].suggestedCategory == cat
        }
    }

    private var selectedCount: Int {
        items.filter(\.isSelected).count
    }

    private var duplicateCount: Int {
        items.filter(\.isDuplicate).count
    }

    private var displayedExchanges: [LLMBatchExchange] {
        let modelLabel = selectedModel.isEmpty ? "qwen2.5:7b" : selectedModel
        let previews = LocalLLMCategorizer.previewExchanges(
            items: items,
            existingCollections: draft.existingCollections,
            model: modelLabel
        )
        let executedByBatch = Dictionary(
            llmExchanges.map { ($0.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        return previews.map { executedByBatch[$0.id] ?? $0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ollamaBar
            if !aiNewCategoryProposals.isEmpty {
                Divider()
                aiProposalsBar
            }
            Divider()

            HSplitView {
                categorySidebar
                    .frame(minWidth: 235, idealWidth: 265, maxWidth: 315)
                itemsListPane
                    .frame(minWidth: 500)
            }

            Divider()
            footerBar
        }
        .frame(width: 920, height: 640)
        .task {
            await initializeOllamaAndAutoClassify()
        }
        .onDisappear {
            llmTask?.cancel()
        }
        .alert("Renommer ou fusionner la catégorie", isPresented: Binding(
            get: { renamingCategory != nil },
            set: { if !$0 { renamingCategory = nil } }
        )) {
            TextField("Nouveau nom", text: $renameDraftText)
            Button("Annuler", role: .cancel) { renamingCategory = nil }
            Button("Valider") { applyCategoryRename() }
        } message: {
            Text("Saisissez un nouveau nom pour « \(renamingCategory ?? "") ». S'il existe déjà, les deux catégories seront fusionnées.")
        }
        .alert("Créer une nouvelle catégorie sous Importés", isPresented: $isAddingNewCategory) {
            TextField("Nom de la catégorie (ex. Cuisine, IA, Plongée…)", text: $newCategoryName)
            Button("Annuler", role: .cancel) {
                newCategoryName = ""
                creatingCategoryForItemIndex = nil
            }
            Button("Créer") {
                commitManualCategoryCreation()
            }
        } message: {
            if let idx = creatingCategoryForItemIndex, items.indices.contains(idx) {
                Text("Cette nouvelle catégorie sera créée sous Importés et immédiatement assignée à « \(items[idx].title) ».")
            } else {
                Text("La nouvelle catégorie sera disponible sous Importés et dans le sélecteur de chaque lien.")
            }
        }
        .sheet(isPresented: $isShowingPromptViewer) {
            LLMPromptViewerSheet(
                exchanges: displayedExchanges,
                isRunningLLM: isRunningLLM
            )
        }
    }

    // MARK: - Header & Ollama Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down.on.square.fill")
                .font(.system(size: 24))
                .foregroundStyle(Theme.accentBlue)

            VStack(alignment: .leading, spacing: 2) {
                Text("Importer depuis « \(draft.rootName) »")
                    .font(.headline)
                HStack(spacing: 8) {
                    Text("\(items.count) lien(s) .webloc trouvé(s)")
                    Text("·")
                    Text("\(activeCategoryNames.count) catégorie(s) sous Importés")
                    if duplicateCount > 0 {
                        Text("·")
                        Text("\(duplicateCount) doublon(s)")
                            .foregroundStyle(.orange)
                    }
                    if draft.skippedInvalidCount > 0 {
                        Text("·")
                        Text("\(draft.skippedInvalidCount) illisible(s)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var ollamaBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(ollamaModels.isEmpty ? Color.secondary : Color.purple)

            if isCheckingOllama {
                ProgressView().controlSize(.small)
                Text("Connexion au LLM local (Ollama)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else if ollamaModels.isEmpty {
                Text("Ollama non détecté sur 127.0.0.1:11434 — classement local via tes collections existantes et sous-dossiers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await initializeOllamaAndAutoClassify() }
                } label: {
                    Label("Re-tester Ollama", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            } else {
                Text("IA locale (Ollama) :")
                    .font(.caption.weight(.semibold))

                Picker("Modèle", selection: $selectedModel) {
                    ForEach(ollamaModels, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 210)
                .onChange(of: selectedModel) { _, newValue in
                    if !newValue.isEmpty {
                        UserDefaults.standard.set(newValue, forKey: "bmdrop.ollamaModel")
                    }
                }

                if isRunningLLM {
                    ProgressView().controlSize(.small)
                    Text(llmProgressText.isEmpty ? "Pré-classement IA en cours…" : llmProgressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Arrêter") {
                        llmTask?.cancel()
                        isRunningLLM = false
                        llmProgressText = ""
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        runLocalLLMCategorization()
                    } label: {
                        Label(
                            llmCompletedOnce ? "Relancer l'IA" : "Classer avec l'IA locale",
                            systemImage: "wand.and.stars"
                        )
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)

                    if llmCompletedOnce && llmErrorText == nil {
                        Label("Classé selon tes \(draft.existingCollections.count) collection(s)", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    Spacer()
                }

                if let err = llmErrorText {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(Theme.dangerRed)
                        .lineLimit(1)
                }
            }

            if !items.isEmpty {
                Button {
                    isShowingPromptViewer = true
                } label: {
                    Label("Prompt", systemImage: "doc.text.magnifyingglass")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Visualiser le prompt envoyé à l'IA (lecture seule)")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color.purple.opacity(ollamaModels.isEmpty ? 0.0 : 0.06))
    }

    // MARK: - AI New Category Proposals Banner

    private var aiProposalsBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Label("Nouvelles catégories suggérées par l'IA :", systemImage: "lightbulb.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.purple)
                .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(aiNewCategoryProposals) { proposal in
                        let assignedCount = items.filter { $0.suggestedCategory.caseInsensitiveCompare(proposal.name) == .orderedSame }.count
                        let isAlreadyApplied = assignedCount > 0 && (proposal.itemIds.isEmpty || assignedCount >= proposal.itemIds.count)
                        let targetCount = max(assignedCount, proposal.itemIds.count)

                        Button {
                            applyAIProposal(proposal)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isAlreadyApplied ? "checkmark.circle.fill" : "plus.circle.fill")
                                    .font(.caption)
                                Text(proposal.name)
                                    .font(.caption.weight(.semibold))
                                if targetCount > 0 {
                                    Text("(\(targetCount))")
                                        .font(.caption2.monospacedDigit())
                                        .opacity(0.85)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                isAlreadyApplied
                                    ? Color.purple.opacity(0.22)
                                    : Color.purple.opacity(0.10),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(Color.purple.opacity(0.45), lineWidth: 1)
                            )
                            .foregroundStyle(.purple)
                        }
                        .buttonStyle(.plain)
                        .help(proposal.reason.isEmpty ? "Appliquer la nouvelle catégorie « \(proposal.name) »" : "\(proposal.reason) — cliquer pour appliquer / afficher")
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color.purple.opacity(0.03))
    }

    // MARK: - Left Category Column

    private var categorySidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Importés >", systemImage: "square.and.arrow.down.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            List(selection: $selectedCategoryFilter) {
                HStack {
                    Image(systemName: "tray.full.fill")
                        .foregroundStyle(Theme.accentBlue)
                        .frame(width: 18)
                    Text("Toutes les catégories")
                    Spacer()
                    Text("\(items.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .tag(String?.none)

                ForEach(activeCategoryNames, id: \.self) { catName in
                    let existing = existingByLowerName[catName.lowercased()]
                    let count = items.filter { $0.suggestedCategory == catName }.count
                    HStack(spacing: 7) {
                        Image(systemName: existing?.icon ?? "sparkles")
                            .foregroundStyle(existing.map { Theme.color(fromHex: $0.colorHex) } ?? .purple)
                            .frame(width: 18)
                        Text(catName)
                            .lineLimit(1)
                        if existing == nil && catName != WeblocCategorizer.defaultFallbackCategory {
                            Text("Nouvelle")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.purple.opacity(0.15), in: Capsule())
                                .foregroundStyle(.purple)
                        }
                        Spacer()
                        Text("\(count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .tag(Optional(catName))
                    .help(existing?.parentPath.map { "Collection existante (sous \($0))" } ?? (existing != nil ? "Collection existante" : "Nouvelle catégorie sous Importés"))
                    .contextMenu {
                        Button("Renommer / Fusionner…") {
                            renamingCategory = catName
                            renameDraftText = catName
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            VStack(spacing: 6) {
                if let activeCat = selectedCategoryFilter {
                    Button {
                        renamingCategory = activeCat
                        renameDraftText = activeCat
                    } label: {
                        Label("Renommer « \(activeCat) »", systemImage: "pencil")
                            .font(.caption)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    creatingCategoryForItemIndex = nil
                    newCategoryName = ""
                    isAddingNewCategory = true
                } label: {
                    Label("Nouvelle catégorie…", systemImage: "folder.badge.plus")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Right Items Pane

    private var itemsListPane: some View {
        VStack(spacing: 0) {
            if filteredItemIndices.isEmpty {
                ContentUnavailableView(
                    "Aucun lien dans cette catégorie",
                    systemImage: "folder",
                    description: Text("Réaffectez des liens depuis une autre catégorie ou sélectionnez « Toutes les catégories ».")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredItemIndices, id: \.self) { idx in
                        HStack(alignment: .center, spacing: 10) {
                            Toggle("", isOn: $items[idx].isSelected)
                                .labelsHidden()
                                .toggleStyle(.checkbox)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: items[idx].mediaType.sfSymbol)
                                        .font(.caption)
                                        .foregroundStyle(items[idx].mediaType == .video ? Theme.youtubeRed : .secondary)
                                    Text(items[idx].title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    if items[idx].isDuplicate {
                                        Text("Doublon")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.18), in: Capsule())
                                            .foregroundStyle(.orange)
                                    }
                                }

                                HStack(spacing: 8) {
                                    Text(items[idx].domain)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if let sub = items[idx].sourceSubfolder {
                                        Label(sub, systemImage: "folder")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            Spacer()

                            Picker("Catégorie", selection: Binding(
                                get: { items[idx].suggestedCategory },
                                set: { newValue in
                                    if newValue == Self.createCategorySentinel {
                                        creatingCategoryForItemIndex = idx
                                        newCategoryName = ""
                                        isAddingNewCategory = true
                                    } else {
                                        items[idx].suggestedCategory = newValue
                                    }
                                }
                            )) {
                                ForEach(pickerCategoryChoices, id: \.self) { cat in
                                    let isNew = !isExistingCollection(cat) && cat != WeblocCategorizer.defaultFallbackCategory
                                    Text(isNew ? "\(cat) (nouvelle)" : cat).tag(cat)
                                }
                                Divider()
                                Label("Créer une catégorie…", systemImage: "folder.badge.plus")
                                    .tag(Self.createCategorySentinel)
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 185)
                        }
                        .padding(.vertical, 3)
                        .opacity(items[idx].isSelected ? 1.0 : 0.55)
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button("Nouveaux uniquement") {
                for i in items.indices { items[i].isSelected = !items[i].isDuplicate }
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Button("Tout cocher") {
                for i in items.indices { items[i].isSelected = true }
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Button("Tout décocher") {
                for i in items.indices { items[i].isSelected = false }
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Spacer()

            Button("Annuler") {
                llmTask?.cancel()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            Button("Importer \(selectedCount) signet\(selectedCount > 1 ? "s" : "") dans Importés") {
                llmTask?.cancel()
                let toImport = items.filter(\.isSelected)
                state.commitWeblocImport(items: toImport, existingCollections: draft.existingCollections)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(selectedCount == 0 || isRunningLLM)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Actions

    private func commitManualCategoryCreation() {
        let clean = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            newCategoryName = ""
            creatingCategoryForItemIndex = nil
            return
        }
        if !customCategories.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
            customCategories.append(clean)
        }
        if let idx = creatingCategoryForItemIndex, items.indices.contains(idx) {
            items[idx].suggestedCategory = clean
        } else {
            selectedCategoryFilter = clean
        }
        newCategoryName = ""
        creatingCategoryForItemIndex = nil
    }

    private func applyAIProposal(_ proposal: LLMNewCategoryProposal) {
        if !customCategories.contains(where: { $0.caseInsensitiveCompare(proposal.name) == .orderedSame }) {
            customCategories.append(proposal.name)
        }
        let targetIds = Set(proposal.itemIds)
        if !targetIds.isEmpty {
            for i in items.indices where targetIds.contains(items[i].id) {
                items[i].suggestedCategory = proposal.name
            }
        }
        selectedCategoryFilter = proposal.name
    }

    private func applyCategoryRename() {
        guard let oldName = renamingCategory else { return }
        let newName = renameDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != oldName else {
            renamingCategory = nil
            return
        }
        for i in items.indices where items[i].suggestedCategory == oldName {
            items[i].suggestedCategory = newName
        }
        customCategories.removeAll { $0 == oldName }
        if selectedCategoryFilter == oldName {
            selectedCategoryFilter = newName
        }
        renamingCategory = nil
    }

    private func initializeOllamaAndAutoClassify() async {
        isCheckingOllama = true
        let models = await LocalLLMCategorizer().fetchAvailableModels()
        let saved = UserDefaults.standard.string(forKey: "bmdrop.ollamaModel")
        let chosen = LocalLLMCategorizer.preferredModel(from: models, savedModel: saved)
        await MainActor.run {
            self.ollamaModels = models
            self.selectedModel = chosen
            if !chosen.isEmpty {
                UserDefaults.standard.set(chosen, forKey: "bmdrop.ollamaModel")
            }
            self.isCheckingOllama = false
            if !self.selectedModel.isEmpty && !self.llmCompletedOnce {
                self.runLocalLLMCategorization()
            }
        }
    }

    private func runLocalLLMCategorization() {
        guard !selectedModel.isEmpty, !isRunningLLM else { return }
        llmTask?.cancel()
        isRunningLLM = true
        llmErrorText = nil
        llmExchanges = []
        llmProgressText = "Analyse par \(selectedModel)…"

        let snapshot = items
        let existing = draft.existingCollections
        let model = selectedModel

        llmTask = Task {
            do {
                let llm = LocalLLMCategorizer()
                let output = try await llm.categorize(
                    items: snapshot,
                    existingCollections: existing,
                    model: model,
                    onBatchProgress: { done, total in
                        Task { @MainActor in
                            self.llmProgressText = "Analyse IA : \(done)/\(total)…"
                        }
                    },
                    onBatchExchange: { exchange in
                        Task { @MainActor in
                            self.llmExchanges.append(exchange)
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.items = output.items
                    self.aiNewCategoryProposals = output.newCategoryProposals
                    self.llmExchanges = output.batchExchanges
                    self.isRunningLLM = false
                    self.llmCompletedOnce = true
                    self.llmProgressText = ""
                    if let cur = self.selectedCategoryFilter,
                       !self.activeCategoryNames.contains(cur) {
                        self.selectedCategoryFilter = nil
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self.isRunningLLM = false
                    self.llmProgressText = ""
                    self.llmErrorText = error.localizedDescription
                }
            }
        }
    }
}

/// Read-only modal displaying the exact system prompt, user prompt, and raw JSON response for each Ollama batch.
private struct LLMPromptViewerSheet: View {
    let exchanges: [LLMBatchExchange]
    let isRunningLLM: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var selectedBatchId: Int
    @State private var copiedTag: String? = nil

    init(exchanges: [LLMBatchExchange], isRunningLLM: Bool) {
        self.exchanges = exchanges
        self.isRunningLLM = isRunningLLM
        _selectedBatchId = State(initialValue: exchanges.first?.id ?? 1)
    }

    private var currentExchange: LLMBatchExchange? {
        exchanges.first(where: { $0.id == selectedBatchId }) ?? exchanges.first
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            if exchanges.count > 1 {
                Divider()
                batchSelectorBar
            }
            Divider()

            if let exchange = currentExchange {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        promptCard(
                            title: "Message system",
                            subtitle: "Règles de classement et hiérarchie de tes collections",
                            text: exchange.systemPrompt,
                            copyKey: "system"
                        )

                        promptCard(
                            title: "Message user",
                            subtitle: "Lot \(exchange.id) · \(exchange.itemCount) lien(s) soumis au modèle",
                            text: exchange.userPrompt,
                            copyKey: "user"
                        )

                        if let raw = exchange.rawResponse {
                            promptCard(
                                title: "Réponse JSON brute",
                                subtitle: "Sortie renvoyée par \(exchange.model)",
                                text: Self.prettyPrintJSON(raw),
                                copyKey: "response"
                            )
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: isRunningLLM ? "hourglass" : "info.circle")
                                    .foregroundStyle(.secondary)
                                Text(
                                    isRunningLLM
                                        ? "En attente de la réponse de \(exchange.model) pour ce lot…"
                                        : "Aperçu en lecture seule avant exécution : la réponse JSON brute apparaîtra ici dès que l'IA aura traité ce lot."
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 1)
                            )
                        }
                    }
                    .padding(18)
                }
            } else {
                ContentUnavailableView(
                    "Aucun prompt disponible",
                    systemImage: "doc.text",
                    description: Text("Aucun lien à analyser.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 780, height: 620)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(.purple)

            VStack(alignment: .leading, spacing: 2) {
                Text("Prompt IA (lecture seule)")
                    .font(.headline)
                if let exchange = currentExchange {
                    HStack(spacing: 6) {
                        Text(exchange.model)
                            .fontWeight(.medium)
                        Text("·")
                        Text("température \(String(format: "%.2f", exchange.temperature))")
                        Text("·")
                        Text("format json")
                        Text("·")
                        Text(exchange.rawResponse != nil ? "Envoyé et reçu" : "Aperçu")
                            .foregroundStyle(exchange.rawResponse != nil ? .green : .secondary)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let exchange = currentExchange {
                Button {
                    copyToClipboard(Self.combinedText(for: exchange), key: "all")
                } label: {
                    Label(copiedTag == "all" ? "Copié" : "Copier tout", systemImage: copiedTag == "all" ? "checkmark" : "doc.on.doc")
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }

            Button("Fermer") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var batchSelectorBar: some View {
        HStack(spacing: 10) {
            Text("Lot affiché :")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Picker("Lot", selection: $selectedBatchId) {
                ForEach(exchanges) { ex in
                    let status = ex.rawResponse != nil ? " ✓" : ""
                    Text("Lot \(ex.id) (\(ex.itemCount) lien\(ex.itemCount > 1 ? "s" : ""))\(status)")
                        .tag(ex.id)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 220)

            Spacer()

            Text("\(exchanges.count) lots de \(LocalLLMCategorizer.defaultBatchSize) liens max")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color.purple.opacity(0.04))
    }

    private func promptCard(title: String, subtitle: String, text: String, copyKey: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    copyToClipboard(text, key: copyKey)
                } label: {
                    Label(copiedTag == copyKey ? "Copié" : "Copier", systemImage: copiedTag == copyKey ? "checkmark" : "doc.on.doc")
                }
                .controlSize(.mini)
                .buttonStyle(.bordered)
            }

            Text(text)
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
                )
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func copyToClipboard(_ text: String, key: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        copiedTag = key
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if copiedTag == key {
                copiedTag = nil
            }
        }
    }

    private static func prettyPrintJSON(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8) else {
            return raw
        }
        return str
    }

    private static func combinedText(for exchange: LLMBatchExchange) -> String {
        var parts = [
            "=== MODÈLE: \(exchange.model) | LOT \(exchange.id) (\(exchange.itemCount) liens) | TEMPÉRATURE: \(String(format: "%.2f", exchange.temperature)) ===",
            "\n--- SYSTEM ---\n\(exchange.systemPrompt)",
            "\n--- USER ---\n\(exchange.userPrompt)"
        ]
        if let raw = exchange.rawResponse {
            parts.append("\n--- RÉPONSE JSON ---\n\(prettyPrintJSON(raw))")
        }
        return parts.joined(separator: "\n")
    }
}
