import AppKit
import BMDropCore
import SwiftUI

/// Dialogue intermédiaire avant le lancement d'un téléchargement vidéo HD :
/// choix de la qualité, dossier de destination et vérification/installation de `yt-dlp` et `ffmpeg`.
struct VideoDownloadSheet: View {
    let bookmark: Bookmark
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedQuality: VideoDownloadQuality
    @State private var destinationDirectory: URL

    init(bookmark: Bookmark, state: AppState) {
        self.bookmark = bookmark
        self.state = state
        _selectedQuality = State(initialValue: state.defaultDownloadQuality)
        _destinationDirectory = State(initialValue: state.downloadsDirectory)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // En-tête vidéo
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.accentBlue)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Télécharger la vidéo")
                        .font(.headline)
                    Text(bookmark.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        Text(bookmark.domain)
                        if let dur = bookmark.formattedDuration {
                            Text("·")
                            Text(dur)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                }
            }

            Divider()

            // Qualité
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text("Qualité")
                        .font(.subheadline.weight(.medium))
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(VideoDownloadQuality.combinedHelpText)
                }

                Picker("Qualité", selection: $selectedQuality) {
                    ForEach(VideoDownloadQuality.allCases) { quality in
                        Text(quality.label).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help(selectedQuality.helpText)
            }

            // Dossier de destination
            VStack(alignment: .leading, spacing: 6) {
                Text("Enregistrer dans")
                    .font(.subheadline.weight(.medium))

                HStack(spacing: 8) {
                    Label(destinationDirectory.path, systemImage: "folder.fill")
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))

                    Button("Choisir…") {
                        chooseFolder()
                    }
                    .buttonStyle(.bordered)
                }
            }

            // État des outils (yt-dlp & ffmpeg)
            toolsSection

            Divider()

            // Actions
            HStack {
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                let canDownload = (state.downloaderEnvironment?.ytdlp.isInstalled == true)
                    && !state.isInstallingYtdlp
                    && !state.isInstallingFFmpeg

                Button("Télécharger") {
                    state.defaultDownloadQuality = selectedQuality
                    state.downloadsDirectory = destinationDirectory
                    let targetBookmark = bookmark
                    let quality = selectedQuality
                    dismiss()
                    state.downloadVideo(targetBookmark, quality: quality, outputDirectory: destinationDirectory)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canDownload)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            state.refreshDownloaderEnvironment()
        }
    }

    @ViewBuilder
    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Outils requis")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button {
                    state.refreshDownloaderEnvironment()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Revérifier yt-dlp et ffmpeg")
            }

            if let env = state.downloaderEnvironment {
                // yt-dlp
                HStack(spacing: 8) {
                    Image(systemName: env.ytdlp.isInstalled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(env.ytdlp.isInstalled ? .green : .orange)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text("yt-dlp")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            if let version = env.ytdlp.version {
                                Text(version)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Non installé (requis)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }

                    Spacer()

                    if !env.ytdlp.isInstalled {
                        if state.isInstallingYtdlp {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Téléchargement…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Button("Télécharger yt-dlp") {
                                state.installManagedYtdlp()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                // ffmpeg
                HStack(spacing: 8) {
                    let ffmpegOK = env.ffmpeg.isInstalled && !env.ffmpeg.isOutdated
                    Image(systemName: ffmpegOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ffmpegOK ? .green : .orange)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text("ffmpeg")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            if let version = env.ffmpeg.version {
                                Text(version)
                                    .font(.caption)
                                    .foregroundStyle(env.ffmpeg.isOutdated ? .orange : .secondary)
                                if env.ffmpeg.isOutdated {
                                    Text("(version ancienne)")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.orange)
                                }
                            } else {
                                Text("Non installé (fusion HD MP4)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }

                    Spacer()

                    if !ffmpegOK {
                        if state.isInstallingFFmpeg {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Installation…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else if env.hasHomebrew {
                            Button(env.ffmpeg.isInstalled ? "Mettre à jour ffmpeg" : "Installer ffmpeg") {
                                state.installOrUpgradeFFmpeg()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button("Copier commande") {
                                state.copyToPasteboard("brew install ffmpeg", toast: "Commande copiée")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                if let err = state.toolInstallError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(Theme.dangerRed)
                        .padding(.top, 2)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Vérification de yt-dlp et ffmpeg…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = destinationDirectory
        panel.prompt = "Choisir ce dossier"
        if panel.runModal() == .OK, let url = panel.url {
            destinationDirectory = url
        }
    }
}
