import AppKit
import BMDropCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var state: AppState

    var body: some View {
        TabView {
            storageTab
                .tabItem {
                    Label("Stockage local", systemImage: "internaldrive")
                }

            importExportTab
                .tabItem {
                    Label("Import / Export", systemImage: "arrow.up.arrow.down.circle")
                }

            shareGuideTab
                .tabItem {
                    Label("Partage YouTube", systemImage: "square.and.arrow.up")
                }
        }
        .padding(20)
        .frame(width: 540, height: 360)
    }

    private var storageTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Emplacement de la bibliothèque locale")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Label(state.paths.rootDirectory.path, systemImage: "folder.fill")
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                Text("Contient `bmdrop.sqlite` (base SQLite + FTS5) et les dossiers `thumbnails/` et `favicons/`.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button("Choisir un dossier…") {
                    chooseLibraryFolder()
                }
                .buttonStyle(.borderedProminent)

                Button("Révéler dans le Finder") {
                    state.revealLibraryInFinder()
                }
                .buttonStyle(.bordered)
            }

            Spacer()
        }
    }

    private var importExportTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Importer des signets")
                .font(.headline)
            Text("Compatible avec les exports HTML de Raindrop.io, Safari, Chrome, Firefox ainsi que les sauvegardes JSON BMDrop. Pour importer un dossier de `.webloc`, glissez-le directement sur la fenêtre principale (ou ⇧⌘I) ; pour une playlist YouTube, collez son URL dans « Nouveau signet » (⌘N).")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Depuis un navigateur…") {
                    state.isShowingBrowserImport = true
                }
                .buttonStyle(.borderedProminent)

                Button("Importer un fichier HTML ou JSON…") {
                    chooseImportFile()
                }
                .buttonStyle(.bordered)

                Button("Importer un dossier .webloc…") {
                    state.chooseWeblocFolderToImport()
                }
                .buttonStyle(.bordered)
            }

            Divider()

            Text("Exporter la bibliothèque")
                .font(.headline)
            HStack(spacing: 10) {
                Button("Exporter en JSON (complet)…") {
                    exportFile(type: .json, defaultName: "bmdrop-backup.json")
                }
                .buttonStyle(.bordered)

                Button("Exporter en HTML (Netscape)…") {
                    exportFile(type: .html, defaultName: "bmdrop-bookmarks.html")
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
    }

    private var shareGuideTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enregistrer depuis l'application YouTube")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Label(
                    "1. Extension Brave : cliquez sur le bouton « BMDrop » sous la vidéo YouTube ou dans sa fenêtre Partager pour choisir directement votre collection et vos tags.",
                    systemImage: "1.circle.fill"
                )
                Label(
                    "2. Menu Partager macOS : utilisez Fichier > Partager > BMDrop dans votre Web App YouTube ou Safari.",
                    systemImage: "2.circle.fill"
                )
                Label(
                    "3. Barre de menus : copiez un lien (Partager > Copier) puis cliquez sur l'icône BMDrop en haut de l'écran.",
                    systemImage: "3.circle.fill"
                )
            }
            .font(.system(size: 12.5))

            Button("Vérifier / installer l'extension navigateur…") {
                state.isShowingExtensionSetup = true
            }
            .buttonStyle(.borderedProminent)

            Button("Ouvrir les réglages Extensions de partage…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)

            Spacer()
        }
    }

    private func chooseLibraryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Utiliser ce dossier"
        if panel.runModal() == .OK, let url = panel.url {
            state.changeLibraryDirectory(to: url)
        }
    }

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "Importer"
        if panel.runModal() == .OK, let url = panel.url {
            state.importFile(from: url)
        }
    }

    private func exportFile(type: UTType, defaultName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = defaultName
        if panel.runModal() == .OK, let url = panel.url {
            if type == .json {
                state.exportJSON(to: url)
            } else {
                state.exportHTML(to: url)
            }
        }
    }
}
