import BMDropCore
import SwiftUI

struct AddBookmarkSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var titleText: String = ""
    @State private var collectionId: String?
    @State private var tagsText: String = ""
    @State private var noteText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "bookmark.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.accentBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ajouter un signet")
                        .font(.headline)
                    Text("Les métadonnées et la vignette (YouTube / OpenGraph) seront récupérées automatiquement.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Form {
                TextField("URL (ex. https://youtu.be/…)", text: $urlText)
                TextField("Titre (optionnel — auto-détecté)", text: $titleText)
                Picker("Collection", selection: $collectionId) {
                    Text("Non triés").tag(String?.none)
                    Divider()
                    ForEach(state.collections) { col in
                        Label(col.name, systemImage: col.icon)
                            .tag(Optional(col.id))
                    }
                }
                TextField("Tags (séparés par des virgules)", text: $tagsText)
                TextField("Note (optionnelle)", text: $noteText, axis: .vertical)
                    .lineLimit(2...4)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Enregistrer") {
                    let tags = tagsText
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    state.addBookmark(
                        rawURL: urlText,
                        title: titleText.isEmpty ? nil : titleText,
                        collectionId: collectionId,
                        tags: tags,
                        note: noteText
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if !state.prefilledAddURL.isEmpty {
                urlText = state.prefilledAddURL
                state.prefilledAddURL = ""
            } else if let clip = state.clipboardURLString() {
                urlText = clip
            }
            if case .collection(let cid) = state.selection {
                collectionId = cid
            }
        }
    }
}

struct CollectionEditorSheet: View {
    @Bindable var state: AppState
    let existing: CollectionItem?
    let defaultParentId: String?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var parentId: String?
    @State private var icon: String = "folder.fill"
    @State private var colorHex: String = "#3B82F6"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(Theme.color(fromHex: colorHex))
                    .frame(width: 34, height: 34)
                    .background(Theme.color(fromHex: colorHex).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                Text(existing == nil ? "Nouvelle collection" : "Modifier la collection")
                    .font(.headline)
            }

            VStack(alignment: .leading, spacing: 12) {
                TextField("Nom de la collection", text: $name)
                    .textFieldStyle(.roundedBorder)

                Picker("Collection parente", selection: $parentId) {
                    Text("Aucune (racine)").tag(String?.none)
                    Divider()
                    ForEach(state.collections.filter { $0.id != existing?.id }) { col in
                        Text(col.name).tag(Optional(col.id))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Couleur")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(Theme.collectionPalette, id: \.hex) { item in
                            Circle()
                                .fill(Theme.color(fromHex: item.hex))
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary, lineWidth: colorHex == item.hex ? 2.5 : 0)
                                        .padding(-3)
                                )
                                .onTapGesture { colorHex = item.hex }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Icône")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 10) {
                            // Icône actuelle hors catalogue (ex. créée par l'import .webloc)
                            if !Theme.collectionIcons.contains(icon) {
                                iconGrid(title: "Actuelle", symbols: [icon])
                            }
                            ForEach(Theme.collectionIconGroups, id: \.title) { group in
                                iconGrid(title: group.title, symbols: group.symbols)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(height: 260)
                    .padding(.horizontal, 6)
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                Spacer()
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Créer" : "Enregistrer") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    var col = existing ?? CollectionItem(name: trimmed)
                    col.name = trimmed
                    col.parentId = parentId
                    col.icon = icon
                    col.colorHex = colorHex
                    state.saveCollection(col)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 470)
        .onAppear {
            if let existing {
                name = existing.name
                parentId = existing.parentId
                icon = existing.icon
                colorHex = existing.colorHex
            } else {
                parentId = defaultParentId
            }
        }
    }

    private func iconGrid(title: String, symbols: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 10), spacing: 6) {
                ForEach(symbols, id: \.self) { symbol in
                    Image(systemName: symbol)
                        .font(.system(size: 14))
                        .foregroundStyle(icon == symbol ? .white : Theme.color(fromHex: colorHex))
                        .frame(width: 32, height: 32)
                        .background(
                            icon == symbol
                                ? Theme.color(fromHex: colorHex)
                                : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { icon = symbol }
                        .help(symbol)
                }
            }
        }
    }
}
