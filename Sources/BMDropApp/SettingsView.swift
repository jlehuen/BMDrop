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

            downloadsTab
                .tabItem {
                    Label("Téléchargements", systemImage: "arrow.down.circle")
                }

            shareGuideTab
                .tabItem {
                    Label("Partage YouTube", systemImage: "square.and.arrow.up")
                }
        }
        .padding(20)
        .frame(width: 560, height: 400)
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

    private var downloadsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Téléchargement vidéo HD")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("Dossier de destination")
                    .font(.subheadline.weight(.medium))

                Label(state.downloadsDirectory.path, systemImage: "folder.fill")
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 10) {
                    Button("Choisir un dossier…") {
                        chooseDownloadsFolder()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Révéler dans le Finder") {
                        state.revealDownloadsDirectoryInFinder()
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Picker("Qualité par défaut", selection: $state.defaultDownloadQuality) {
                        ForEach(VideoDownloadQuality.allCases) { q in
                            Text(q.label).tag(q)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                    .help(VideoDownloadQuality.combinedHelpText)

                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(VideoDownloadQuality.combinedHelpText)
                }
            }

            Divider()

            HStack {
                Text("Outils externes (yt-dlp & ffmpeg)")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    state.refreshDownloaderEnvironment()
                } label: {
                    Label("Réactualiser", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let env = state.downloaderEnvironment {
                VStack(alignment: .leading, spacing: 8) {
                    toolStatusRow(env.ytdlp, requiredNote: "requis pour télécharger les vidéos") {
                        if state.isInstallingYtdlp {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Button(env.ytdlp.isInstalled ? "Mettre à jour" : "Télécharger") {
                                state.installManagedYtdlp()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }

                    toolStatusRow(env.ffmpeg, requiredNote: "requis pour la fusion vidéo/audio en HD MP4") {
                        if !env.ffmpeg.isInstalled || env.ffmpeg.isOutdated {
                            if state.isInstallingFFmpeg {
                                ProgressView()
                                    .controlSize(.small)
                            } else if env.hasHomebrew {
                                Button(env.ffmpeg.isInstalled ? "Mettre à jour" : "Installer") {
                                    state.installOrUpgradeFFmpeg()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if let err = state.toolInstallError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(Theme.dangerRed)
                }

                if let brewCmd = env.recommendedBrewCommand, !env.hasHomebrew {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Commande d'installation manuelle (Homebrew) :")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            Text(brewCmd)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))

                            Button("Copier") {
                                state.copyToPasteboard(brewCmd, toast: "Commande Homebrew copiée")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            } else {
                ProgressView("Détection de yt-dlp et ffmpeg…")
                    .controlSize(.small)
            }

            Spacer()
        }
        .onAppear {
            state.refreshDownloaderEnvironment()
        }
    }

    @ViewBuilder
    private func toolStatusRow<Action: View>(
        _ status: ToolBinaryStatus,
        requiredNote: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 8) {
            if !status.isInstalled {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if status.isOutdated {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(status.name)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    if let version = status.version {
                        Text(version)
                            .font(.caption)
                            .foregroundStyle(status.isOutdated ? .orange : .secondary)
                    } else if !status.isInstalled {
                        Text("Non installé — \(requiredNote)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if status.isOutdated {
                        Text("(version ancienne)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                }
                if let path = status.path {
                    Text(path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            action()
        }
    }

    private func chooseDownloadsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = state.downloadsDirectory
        panel.prompt = "Utiliser ce dossier"
        if panel.runModal() == .OK, let url = panel.url {
            state.downloadsDirectory = url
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
