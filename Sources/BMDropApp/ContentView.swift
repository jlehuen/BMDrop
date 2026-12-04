import AppKit
import BMDropCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var state: AppState
    @State private var isDropTargeted = false
    @AppStorage("bmdrop.showSidebar") private var showSidebar = true
    @Environment(\.displayScale) private var displayScale

    private let gridColumns = [
        GridItem(.adaptive(minimum: 255, maximum: 330), spacing: 16, alignment: .top)
    ]

    var body: some View {
        // Colonnes sous la barre d'outils (pas de NavigationSplitView / .inspector, qui
        // montent jusqu'en haut de la fenêtre) : la barre reste libre sur toute la largeur.
        VStack(spacing: 0) {
            // Trait horizontal d'un pixel (couleur de séparateur système, comme les
            // séparateurs verticaux des colonnes) sous la barre d'outils.
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1 / displayScale)

            HStack(spacing: 0) {
                HSplitView {
                    if showSidebar {
                        SidebarView(state: state)
                            .frame(minWidth: 205, idealWidth: 235, maxWidth: 290, maxHeight: .infinity)
                            .background(SidebarMaterial())
                    }

                    ZStack(alignment: .bottom) {
                    mainBookmarkArea

                    VStack(spacing: 10) {
                        if state.selectedBookmarkIds.count >= 2 {
                            batchSelectionBar
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        if let toast = state.toastMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text(toast)
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.ultraThickMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .padding(.bottom, 18)
                }
                .overlay {
                    if isDropTargeted {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                VStack(spacing: 8) {
                                    Image(systemName: "arrow.down.doc.fill")
                                        .font(.system(size: 36))
                                        .foregroundStyle(Color.accentColor)
                                    Text("Déposez un lien, un fichier .webloc ou un dossier à importer")
                                        .font(.headline)
                                }
                            }
                            .padding(16)
                    }
                }
                .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $isDropTargeted) { providers in
                    handleDrop(providers: providers)
                }
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                }

                if state.showInspector {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: 1 / displayScale)

                    Group {
                        if let selected = state.selectedBookmark {
                            BookmarkInspectorView(bookmark: selected, state: state)
                        } else {
                            ContentUnavailableView(
                                "Aucun signet sélectionné",
                                systemImage: "sidebar.right",
                                description: Text("Sélectionnez un signet pour afficher ses détails, ses tags et vos notes.")
                            )
                        }
                    }
                    .frame(width: 400)
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .navigationTitle(state.currentHeaderTitle)
        .navigationSubtitle("\(state.bookmarks.count) \(state.bookmarks.count > 1 ? "éléments" : "élément")")
        // Barre d'outils opaque : sinon les séparateurs des colonnes, placés dessous,
        // se voient à travers elle (traits verticaux à gauche et à droite).
        .toolbarBackground(.visible, for: .windowToolbar)
        .searchable(text: $state.searchQuery, placement: .toolbar, prompt: "Rechercher titre, chaîne, tag, note…")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showSidebar.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .help("Afficher/masquer la barre latérale")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if state.selection == .trash && !state.bookmarks.isEmpty {
                    Button {
                        state.emptyTrash()
                    } label: {
                        Label("Vider la corbeille", systemImage: "trash.slash")
                            .foregroundStyle(Theme.dangerRed)
                    }
                }

                if state.isCheckingHealth {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.small)
                        Text("\(state.healthCheckedCount)/\(state.healthTotalCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                } else {
                    Button {
                        state.runLinkHealthCheck()
                    } label: {
                        Image(systemName: "stethoscope")
                    }
                    .help("Vérifier les liens morts et vidéos indisponibles")
                }

                Button {
                    if let current = state.selectedBookmark {
                        state.quickLookBookmark = current
                    }
                } label: {
                    Image(systemName: (state.selectedBookmark?.isYouTube ?? false) ? "play.tv" : "eye")
                }
                .disabled(state.selectedBookmark == nil)
                .keyboardShortcut(.space, modifiers: [])
                .help("Aperçu rapide (Espace)")

                Picker("Affichage", selection: $state.viewMode) {
                    ForEach(BookmarkViewMode.allCases, id: \.self) { mode in
                        Image(systemName: mode.sfSymbol)
                            .tag(mode)
                            .help(mode.label)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 108)

                Menu {
                    Picker("Trier par", selection: $state.sortOrder) {
                        ForEach(BookmarkSortOrder.allCases, id: \.self) { order in
                            Text(order.label).tag(order)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .help("Trier")

                Button {
                    state.isAddingBookmark = true
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .help("Ajouter un signet (⌘N)")

                Button {
                    // Ouverture / fermeture instantanée, sans animation
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        state.showInspector.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Afficher/masquer l'inspecteur")
            }
        }
        .sheet(isPresented: $state.isAddingBookmark) {
            AddBookmarkSheet(state: state)
        }
        .sheet(isPresented: $state.isCreatingCollection) {
            CollectionEditorSheet(
                state: state,
                existing: nil,
                defaultParentId: state.newSubcollectionParentId
            )
        }
        .sheet(item: $state.editingCollection) { col in
            CollectionEditorSheet(state: state, existing: col, defaultParentId: col.parentId)
        }
        // L'aperçu s'ouvre dans une fenêtre modale déplaçable (voir QuickLookPresenter).
        .onChange(of: state.quickLookBookmark?.id) { _, newId in
            if newId != nil {
                QuickLookPresenter.presentSoon(state: state)
            }
        }
        .sheet(isPresented: $state.isShowingExtensionSetup) {
            BrowserExtensionSheet(state: state)
        }
        .sheet(isPresented: $state.isShowingBrowserImport) {
            BrowserImportSheet(state: state)
        }
        .sheet(item: $state.pendingWeblocDraft) { draft in
            WeblocImportSheet(draft: draft, state: state)
        }
        .sheet(item: $state.downloadingSheetBookmark) { bm in
            VideoDownloadSheet(bookmark: bm, state: state)
        }
        .confirmationDialog(
            "Supprimer tous les tags ?",
            isPresented: $state.isConfirmingDeleteAllTags,
            titleVisibility: .visible
        ) {
            Button("Supprimer les \(state.tags.count) tags", role: .destructive) {
                state.deleteAllTags()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les tags sont retirés de tous les signets. Les signets eux-mêmes sont conservés. Cette action est irréversible.")
        }
        .alert("Erreur", isPresented: Binding(
            get: { state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            Button("OK") { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var mainBookmarkArea: some View {
        if state.bookmarks.isEmpty {
            VStack(spacing: 14) {
                ContentUnavailableView(
                    state.searchQuery.isEmpty ? "Aucun signet ici" : "Aucun résultat",
                    systemImage: state.searchQuery.isEmpty ? "bookmark.slash" : "magnifyingglass",
                    description: Text(
                        state.searchQuery.isEmpty
                            ? "Ajoutez un lien avec ⌘N, glissez une URL ici, ou utilisez le bouton Partager depuis YouTube."
                            : "Aucun signet ne correspond à « \(state.searchQuery) »."
                    )
                )
                if state.searchQuery.isEmpty && state.selection != .trash {
                    Button {
                        state.isAddingBookmark = true
                    } label: {
                        Label("Ajouter un signet", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                switch state.viewMode {
                case .grid:
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(state.bookmarks) { bookmark in
                            BookmarkCardView(
                                bookmark: bookmark,
                                isSelected: state.isBookmarkSelected(bookmark.id),
                                isEnriching: state.enrichingIds.contains(bookmark.id),
                                state: state
                            )
                        }
                    }
                    .padding(18)

                case .list:
                    LazyVStack(spacing: 6) {
                        ForEach(state.bookmarks) { bookmark in
                            BookmarkListRowView(
                                bookmark: bookmark,
                                isSelected: state.isBookmarkSelected(bookmark.id),
                                state: state
                            )
                        }
                    }
                    .padding(14)

                case .compact:
                    LazyVStack(spacing: 2) {
                        ForEach(state.bookmarks) { bookmark in
                            BookmarkCompactRowView(
                                bookmark: bookmark,
                                isSelected: state.isBookmarkSelected(bookmark.id),
                                state: state
                            )
                        }
                    }
                    .padding(12)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var batchSelectionBar: some View {
        let ids = Array(state.selectedBookmarkIds)
        return HStack(spacing: 12) {
            Text("\(ids.count) sélectionnés")
                .font(.system(size: 12.5, weight: .semibold))

            Divider().frame(height: 16)

            if state.selection == .trash {
                Button {
                    state.batchRestoreFromTrash(ids: ids)
                } label: {
                    Label("Restaurer", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    state.batchDeletePermanently(ids: ids)
                } label: {
                    Label("Supprimer définitivement", systemImage: "trash.slash")
                        .foregroundStyle(Theme.dangerRed)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Menu("Déplacer vers…") {
                    Button("Non triés") {
                        state.batchMove(ids: ids, toCollectionId: nil)
                    }
                    Divider()
                    ForEach(state.collections) { col in
                        Button(col.name) {
                            state.batchMove(ids: ids, toCollectionId: col.id)
                        }
                    }
                }
                .controlSize(.small)

                Button {
                    state.batchMarkFavorite(ids: ids, favorite: true)
                } label: {
                    Label("Favoris", systemImage: "star.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    state.batchMoveToTrash(ids: ids)
                } label: {
                    Label("Corbeille", systemImage: "trash")
                        .foregroundStyle(Theme.dangerRed)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                state.clearBookmarkSelection()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Tout désélectionner")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }

        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileProviders.isEmpty {
            let group = DispatchGroup()
            let lock = NSLock()
            var collectedURLs: [URL] = []

            for provider in fileProviders {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    let resolved: URL?
                    if let url = item as? URL {
                        resolved = url
                    } else if let data = item as? Data {
                        resolved = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let str = item as? String {
                        resolved = URL(string: str)
                    } else {
                        resolved = nil
                    }
                    if let resolved, resolved.isFileURL {
                        lock.lock()
                        collectedURLs.append(resolved)
                        lock.unlock()
                    }
                }
            }

            group.notify(queue: .main) {
                if !collectedURLs.isEmpty {
                    state.startWeblocScan(from: collectedURLs)
                }
            }
            return true
        }

        var handled = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    if url.isFileURL {
                        Task { @MainActor in
                            state.startWeblocScan(from: [url])
                        }
                    } else {
                        let urlStr = url.absoluteString
                        Task { @MainActor in
                            state.addBookmark(rawURL: urlStr)
                        }
                    }
                }
                handled = true
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text,
                          text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") else {
                        return
                    }
                    Task { @MainActor in
                        state.addBookmark(rawURL: text)
                    }
                }
                handled = true
            }
        }
        return handled
    }
}

/// Fond translucide « barre latérale » de macOS.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
