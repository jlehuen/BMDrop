import AppKit
import BMDropCore
import SwiftUI

struct MenuBarView: View {
    @Bindable var state: AppState
    @State private var selectedCollectionId: String?
    @State private var clipboardURL: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(Theme.accentBlue)
                Text("BMDrop — Capture rapide")
                    .font(.headline)
                Spacer()
                Button("Ouvrir") {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            Divider()

            if let url = clipboardURL {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        let isYT = MetadataFetcher.extractYouTubeVideoID(from: url) != nil
                        Image(systemName: isYT ? "play.rectangle.fill" : "link")
                            .foregroundStyle(isYT ? Theme.youtubeRed : Theme.accentBlue)
                        Text(isYT ? "Lien YouTube détecté" : "Lien détecté dans le presse-papiers")
                            .font(.caption.weight(.semibold))
                    }
                    Text(url)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack(spacing: 8) {
                        Picker("Collection", selection: $selectedCollectionId) {
                            Text("Non triés").tag(String?.none)
                            ForEach(state.collections) { col in
                                Text(col.name).tag(Optional(col.id))
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)

                        Button("Enregistrer") {
                            state.addBookmark(rawURL: url, collectionId: selectedCollectionId)
                            clipboardURL = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("Copiez une URL (ex. Partager > Copier sur YouTube) pour l'enregistrer ici en 1 clic.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !state.bookmarks.isEmpty {
                Divider()
                Text("Récents")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(state.bookmarks.prefix(5)) { bm in
                    Button {
                        state.openBookmarkInBrowser(bm)
                    } label: {
                        HStack(spacing: 8) {
                            FaviconView(filename: bm.faviconFile, paths: state.paths, isYouTube: bm.isYouTube)
                            Text(bm.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            clipboardURL = state.clipboardURLString()
            state.reloadAll()
        }
    }
}
