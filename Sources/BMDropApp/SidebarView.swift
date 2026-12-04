import AppKit
import BMDropCore
import SwiftUI

/// Barre latérale.
///
/// N'utilise volontairement PAS `List(selection:)` : sur macOS, la `NSTableView`
/// sous-jacente entre en concurrence avec les gestes posés sur les lignes
/// (`.draggable`, double-clic) — clics de sélection perdus une fois sur deux —
/// et intercepte les drags internes (collection → collection) pour son propre
/// réordonnancement. Ici la sélection, le double-clic, le glisser et le déposer
/// sont gérés explicitement.
struct SidebarView: View {
    @Bindable var state: AppState
    @State private var dropTargetKey: String?
    @State private var hoveredKey: String?
    @State private var springLoadTask: Task<Void, Never>?
    @FocusState private var isFocused: Bool
    @AppStorage("bmdrop.sidebar.tagsCollapsed") private var tagsCollapsed = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 1) {
                    librarySection
                    filtersSection
                    collectionsSection
                    tagsSection
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.automatic)
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                handleKey(press.key, proxy: proxy)
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var librarySection: some View {
        sidebarRow(title: "Tous les signets", icon: "tray.full.fill", color: Theme.accentBlue,
                   count: state.counts.all, tag: .all)

        sidebarRow(title: "Non triés", icon: "tray.fill", color: .orange,
                   count: state.counts.unsorted, tag: .unsorted, dropKey: "unsorted")
            .dropDestination(for: String.self) { items, _ in
                let ids = items.flatMap { state.parseDroppedIds($0) }
                state.batchMove(ids: ids, toCollectionId: nil)
                return !ids.isEmpty
            } isTargeted: { setTargeted($0, key: "unsorted") }

        sidebarRow(title: "Favoris", icon: "star.fill", color: Theme.favoriteAmber,
                   count: state.counts.favorites, tag: .favorites, dropKey: "favorites")
            .dropDestination(for: String.self) { items, _ in
                let ids = items.flatMap { state.parseDroppedIds($0) }
                state.batchMarkFavorite(ids: ids, favorite: true)
                return !ids.isEmpty
            } isTargeted: { setTargeted($0, key: "favorites") }

        sidebarRow(title: "À regarder", icon: "clock.fill", color: .indigo,
                   count: state.counts.toWatch, tag: .toWatch, dropKey: "towatch")
            .dropDestination(for: String.self) { items, _ in
                let ids = items.flatMap { state.parseDroppedIds($0) }
                state.batchMarkWatched(ids: ids, watched: false)
                return !ids.isEmpty
            } isTargeted: { setTargeted($0, key: "towatch") }

        // Dossier Importés épinglé sous À regarder (sous-collections repliables)
        ForEach(state.visibleImportCollectionNodes()) { node in
            collectionRow(node)
        }

        sidebarRow(title: "Corbeille", icon: "trash.fill", color: Theme.dangerRed,
                   count: state.counts.trash, tag: .trash, dropKey: "trash")
            .dropDestination(for: String.self) { items, _ in
                let ids = items.flatMap { state.parseDroppedIds($0) }
                state.batchMoveToTrash(ids: ids)
                return !ids.isEmpty
            } isTargeted: { setTargeted($0, key: "trash") }
    }

    @ViewBuilder
    private var filtersSection: some View {
        sectionHeader("Filtres")
        sidebarRow(title: "Vidéos", icon: "play.rectangle.fill", color: Theme.youtubeRed,
                   count: state.counts.videos, tag: .videos)
        channelsGroup
        sidebarRow(title: "Articles", icon: "doc.text.fill", color: .teal,
                   count: state.counts.articles, tag: .articles)
        sidebarRow(title: "Images", icon: "photo.fill", color: .purple,
                   count: state.counts.images, tag: .images)
        if state.counts.broken > 0 || state.selection == .broken {
            sidebarRow(title: "Liens morts", icon: "exclamationmark.triangle.fill", color: Theme.dangerRed,
                       count: state.counts.broken, tag: .broken)
        }
    }

    /// « Chaînes YouTube » : signets dont l'URL est une page de chaîne (youtube.com/@pseudo…).
    @ViewBuilder
    private var channelsGroup: some View {
        if state.channelCount > 0 || state.selection == .channels {
            sidebarRow(title: "Chaînes", icon: "person.crop.rectangle.stack.fill",
                       color: Theme.youtubeRed, count: state.channelCount, tag: .channels)
        }
    }

    @ViewBuilder
    private var collectionsSection: some View {
        HStack(spacing: 6) {
            Text("Collections")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            if dropTargetKey == "col-root" {
                Text("Racine")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.accentColor.opacity(0.22), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            Spacer()
            Button {
                state.newSubcollectionParentId = nil
                state.editingCollection = nil
                state.isCreatingCollection = true
            } label: {
                Image(systemName: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Nouvelle collection (déposez une collection ici pour la remettre à la racine)")
        }
        .padding(.horizontal, 6)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(dropTargetKey == "col-root" ? Color.accentColor.opacity(0.22) : Color.clear)
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            if let draggedColId = items.compactMap({ state.parseDraggedCollectionId($0) }).first {
                return state.moveCollection(id: draggedColId, toParentId: nil)
            }
            return false
        } isTargeted: { setTargeted($0, key: "col-root") }

        ForEach(state.visibleRegularCollectionNodes()) { node in
            collectionRow(node)
        }
    }

    @ViewBuilder
    private var tagsSection: some View {
        if !state.tags.isEmpty {
            tagsHeader
            if !tagsCollapsed {
                ForEach(state.tags) { tag in
                    let key = "tag:\(tag.name)"
                    selectableRow(tag: .tag(tag.name), key: key, dropKey: key) {
                        HStack(spacing: 8) {
                            Image(systemName: "number")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text(tag.name)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(tag.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .dropDestination(for: String.self) { items, _ in
                        let ids = items.flatMap { state.parseDroppedIds($0) }
                        state.batchAddTag(ids: ids, tag: tag.name)
                        return !ids.isEmpty
                    } isTargeted: { setTargeted($0, key: key) }
                    .contextMenu {
                        Button(role: .destructive) {
                            state.deleteTag(named: tag.name)
                        } label: {
                            Text("Supprimer le tag")
                                .foregroundStyle(Theme.dangerRed)
                        }
                    }
                }
            }
        }
    }

    /// En-tête « Tags » cliquable : replie / déplie la liste (état mémorisé).
    private var tagsHeader: some View {
        HStack(spacing: 6) {
            Text("Tags")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            // Chevron puis nombre de tags à droite, comme pour les collections
            Image(systemName: "chevron.right")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(tagsCollapsed ? 0 : 90))
                .frame(width: 12, height: 14)
            Text("\(state.tags.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                tagsCollapsed.toggle()
            }
        }
        .help(tagsCollapsed ? "Afficher les tags" : "Masquer les tags")
        .contextMenu {
            Button("Supprimer tous les tags…", role: .destructive) {
                state.isConfirmingDeleteAllTags = true
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Rows

    /// Ligne cliquable : sélection au simple clic (sans délai), surlignage
    /// de sélection, de survol et de cible de dépôt.
    private func selectableRow<Content: View>(
        tag: SidebarSelection,
        key: String,
        dropKey: String?,
        onDoubleClick: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isSelected = state.selection == tag
        let isDropTarget = dropKey != nil && dropTargetKey == dropKey
        return content()
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(rowFill(selected: isSelected, dropTarget: isDropTarget, hovered: hoveredKey == key))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: isDropTarget ? 1.5 : 0)
            )
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { hoveredKey = key } else if hoveredKey == key { hoveredKey = nil }
            }
            // Un seul TapGesture : le nombre de clics est lu sur l'événement
            // AppKit, ce qui évite le délai/la perte de clic d'un TapGesture(count: 2).
            .onTapGesture {
                isFocused = true
                let clicks = NSApp.currentEvent?.clickCount ?? 1
                if state.selection != tag {
                    state.selection = tag
                }
                if clicks >= 2 {
                    onDoubleClick?()
                }
            }
            .id(tag)
    }

    private func rowFill(selected: Bool, dropTarget: Bool, hovered: Bool) -> Color {
        if dropTarget { return Color.accentColor.opacity(0.25) }
        if selected { return Color.accentColor.opacity(isFocused ? 0.28 : 0.16) }
        if hovered { return Color.primary.opacity(0.05) }
        return .clear
    }

    private func sidebarRow(
        title: String,
        icon: String,
        color: Color,
        count: Int,
        tag: SidebarSelection,
        dropKey: String? = nil
    ) -> some View {
        selectableRow(tag: tag, key: dropKey ?? title, dropKey: dropKey) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(color)
                    .frame(width: 18)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func collectionRow(_ node: CollectionRowNode) -> some View {
        let collection = node.collection
        let displayCount = (node.isCollapsed && node.hasChildren)
            ? state.recursiveBookmarkCount(for: collection.id)
            : collection.bookmarkCount
        let key = "col:\(collection.id)"

        let row = selectableRow(
            tag: .collection(collection.id),
            key: key,
            dropKey: key,
            onDoubleClick: node.hasChildren ? { () -> Void in toggle(collection.id) } : nil
        ) {
            HStack(spacing: 8) {  // même espacement que les autres lignes
                if node.depth > 0 {
                    Spacer().frame(width: CGFloat(node.depth) * 14)
                }

                Image(systemName: collection.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.color(fromHex: collection.colorHex))
                    .frame(width: 18)
                Text(collection.name)
                    .lineLimit(1)
                Spacer(minLength: 4)
                // Chevron à droite (avant le compteur, pour que les compteurs
                // restent alignés en colonne) : les icônes restent alignées à gauche.
                if node.hasChildren {
                    disclosureChevron(node)
                }
                if displayCount > 0 {
                    Text("\(displayCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .dropDestination(for: String.self) { items, _ in
            if let draggedColId = items.compactMap({ state.parseDraggedCollectionId($0) }).first {
                return state.moveCollection(id: draggedColId, toParentId: collection.id)
            }
            let ids = items.flatMap { state.parseDroppedIds($0) }
            state.batchMove(ids: ids, toCollectionId: collection.id)
            return !ids.isEmpty
        } isTargeted: { targeted in
            setTargeted(targeted, key: key)
            // Ouverture automatique d'une collection repliée survolée pendant un drag
            if targeted && node.hasChildren && node.isCollapsed {
                scheduleSpringLoad(collectionId: collection.id, key: key)
            }
        }
        .contextMenu {
            if node.hasChildren {
                Button(node.isCollapsed ? "Déplier" : "Replier") {
                    toggle(collection.id)
                }
                Divider()
            }
            if !node.isPinnedImportRoot {
                Button("Modifier la collection…") {
                    state.editingCollection = collection
                }
            }
            Button("Nouvelle sous-collection…") {
                state.newSubcollectionParentId = collection.id
                state.editingCollection = nil
                state.isCreatingCollection = true
            }
            if !node.isPinnedImportRoot && collection.parentId != nil {
                Button("Déplacer à la racine") {
                    state.moveCollection(id: collection.id, toParentId: nil)
                }
            }
            if !node.isPinnedImportRoot {
                Divider()
                Button(role: .destructive) {
                    state.deleteCollection(collection)
                } label: {
                    Text("Supprimer la collection")
                        .foregroundStyle(Theme.dangerRed)
                }
            }
        }

        if node.isPinnedImportRoot {
            row
        } else {
            row.draggable(state.collectionDragPayload(for: collection.id)) {
                HStack(spacing: 6) {
                    Image(systemName: collection.icon)
                        .foregroundStyle(Theme.color(fromHex: collection.colorHex))
                    Text(collection.name)
                        .font(.system(size: 12.5, weight: .medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }

    private func disclosureChevron(_ node: CollectionRowNode) -> some View {
        Button {
            toggle(node.collection.id)
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(node.isCollapsed ? 0 : 90))
                .frame(width: 12, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(node.isCollapsed ? "Déplier la collection" : "Replier la collection")
    }

    // MARK: - Drop helpers

    private func setTargeted(_ targeted: Bool, key: String) {
        if targeted {
            dropTargetKey = key
        } else if dropTargetKey == key {
            dropTargetKey = nil
            springLoadTask?.cancel()
            springLoadTask = nil
        }
    }

    private func scheduleSpringLoad(collectionId: String, key: String) {
        springLoadTask?.cancel()
        springLoadTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, dropTargetKey == key,
                  state.isCollectionCollapsed(collectionId) else { return }
            withAnimation(.easeInOut(duration: 0.15)) {
                state.toggleCollectionExpanded(collectionId)
            }
        }
    }

    private func toggle(_ collectionId: String) {
        withAnimation(.easeInOut(duration: 0.15)) {
            state.toggleCollectionExpanded(collectionId)
        }
    }

    // MARK: - Keyboard navigation

    /// Ordre visuel des entrées sélectionnables, pour ↑ / ↓.
    private var navigationOrder: [SidebarSelection] {
        var order: [SidebarSelection] = [.all, .unsorted, .favorites, .toWatch]
        order += state.visibleImportCollectionNodes().map { .collection($0.collection.id) }
        order.append(.trash)
        order.append(.videos)
        if state.channelCount > 0 || state.selection == .channels { order.append(.channels) }
        order += [.articles, .images]
        if state.counts.broken > 0 || state.selection == .broken { order.append(.broken) }
        order += state.visibleRegularCollectionNodes().map { .collection($0.collection.id) }
        if !tagsCollapsed { order += state.tags.map { .tag($0.name) } }
        return order
    }

    private func handleKey(_ key: KeyEquivalent, proxy: ScrollViewProxy) -> KeyPress.Result {
        switch key {
        case .upArrow, .downArrow:
            let order = navigationOrder
            guard !order.isEmpty else { return .ignored }
            let current = order.firstIndex(of: state.selection) ?? 0
            let next = key == .upArrow ? max(0, current - 1) : min(order.count - 1, current + 1)
            guard next != current else { return .handled }
            state.selection = order[next]
            proxy.scrollTo(order[next])
            return .handled
        case .leftArrow, .rightArrow:
            guard case .collection(let cid) = state.selection,
                  !state.childCollections(of: cid).isEmpty else { return .ignored }
            let collapsed = state.isCollectionCollapsed(cid)
            if (key == .leftArrow && !collapsed) || (key == .rightArrow && collapsed) {
                toggle(cid)
            }
            return .handled
        default:
            return .ignored
        }
    }
}
