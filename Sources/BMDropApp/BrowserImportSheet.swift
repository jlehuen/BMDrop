import AppKit
import BMDropCore
import SwiftUI

/// Liste des navigateurs trouvés sur le Mac, avec un bouton « Importer » par ligne.
struct BrowserImportSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    private struct Row: Identifiable {
        let source: BrowserBookmarkSource
        var count: Int?
        var error: BrowserImportError?
        var imported = false
        var id: String { source.id }
    }

    @State private var rows: [Row] = []
    @State private var isLoading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Importer depuis un navigateur")
                .font(.headline)
            Text("Les dossiers de favoris deviennent des collections, rangées sous une collection au nom du navigateur. Les liens déjà présents sont ignorés ; vignettes et métadonnées sont récupérées ensuite en arrière-plan.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                if isLoading {
                    ProgressView("Recherche des navigateurs…")
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else if rows.isEmpty {
                    Text("Aucun navigateur pris en charge n'a été trouvé (Safari, Chrome, Brave, Edge, Vivaldi, Chromium, Opera, Firefox).")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    VStack(spacing: 0) {
                        ForEach($rows) { $row in
                            rowView($row)
                            if row.id != rows.last?.id { Divider() }
                        }
                    }
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                Spacer()
                Button("Fermer") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .task { load() }
    }

    @ViewBuilder
    private func rowView(_ row: Binding<Row>) -> some View {
        let r = row.wrappedValue
        HStack(spacing: 10) {
            Image(systemName: r.source.browser == .safari ? "safari" : "globe")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.source.displayName)
                if case .needsFullDiskAccess? = r.error {
                    Text("Accès complet au disque requis pour lire les signets Safari.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if let error = r.error {
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                } else if let count = r.count {
                    Text(count == 0 ? "Aucun signet" : "\(count) signet\(count > 1 ? "s" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if case .needsFullDiskAccess? = r.error {
                Button("Ouvrir les réglages") { openFullDiskAccessSettings() }
                Button("Réessayer") { load() }
            } else if r.imported {
                Label("Importé", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Importer") {
                    if state.importFromBrowser(r.source) {
                        row.wrappedValue.imported = true
                    }
                }
                .disabled((r.count ?? 0) == 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func load() {
        isLoading = true
        rows = BrowserBookmarkImporter.detectSources().map { source in
            do {
                let tree = try BrowserBookmarkImporter.loadTree(from: source)
                return Row(source: source, count: BrowserBookmarkImporter.linkCount(tree))
            } catch let error as BrowserImportError {
                return Row(source: source, count: nil, error: error)
            } catch {
                return Row(source: source, count: nil, error: .unreadable(error.localizedDescription))
            }
        }
        isLoading = false
    }

    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
