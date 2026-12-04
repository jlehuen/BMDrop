import AppKit
import BMDropCore
import SwiftUI
import WebKit

/// Live JavaScript bridge to the embedded YT.Player inside QuickLookSheet.
@MainActor
final class YouTubePlayerBridge {
    weak var webView: WKWebView?

    func getCurrentTimeSeconds() async -> Int {
        guard let webView else { return 0 }
        do {
            let value = try await webView.evaluateJavaScript("window.bmdropGetTime ? window.bmdropGetTime() : 0")
            if let num = value as? NSNumber {
                return max(0, num.intValue)
            }
        } catch {
            return 0
        }
        return 0
    }

    func seek(to seconds: Int) {
        guard let webView else { return }
        webView.evaluateJavaScript("window.bmdropSeekTo && window.bmdropSeekTo(\(max(0, seconds)))")
    }
}

/// Quick Look preview sheet:
/// - For YouTube videos: distraction-free YT.Player + live timestamp capture (⌘T) + instant seekTo without reload.
/// - For web pages/articles: offline Reader Mode (archived text) + live Web preview toggle.
/// Aperçu présenté en fenêtre **modale** : déplaçable et redimensionnable, mais
/// le reste de l'application est bloqué tant qu'elle est ouverte.
@MainActor
enum QuickLookPresenter {
    private static var window: NSWindow?
    private static var delegate: CloseDelegate?

    /// Ferme l'aperçu (bouton Fermer, Échap).
    static func close() {
        window?.close()
    }

    /// Lance l'aperçu au prochain tour de la boucle d'événements.
    ///
    /// Ne pas appeler `present` depuis un `Task` ou un `DispatchQueue.main.async` :
    /// `runModal` bloquerait alors la file principale de GCD (non réentrante), et
    /// tout ce qui y passe — tâches SwiftUI, chargement du lecteur — resterait figé.
    static func presentSoon(state: AppState) {
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { present(state: state) }
        }
    }

    static func present(state: AppState) {
        guard window == nil, state.quickLookBookmark != nil else { return }

        let host = NSHostingController(rootView: QuickLookModalContent(state: state))
        let win = NSWindow(contentViewController: host)
        win.title = "Aperçu"
        win.styleMask = [.titled, .closable, .resizable]
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 1020, height: 640))
        win.contentMinSize = NSSize(width: 620, height: 480)
        win.setFrameAutosaveName("BMDropQuickLook")   // retrouve position et taille
        if let bookmark = state.quickLookBookmark,
           let ratio = QuickLookSheet.videoAspectRatio(for: bookmark) {
            // Vidéo : fenêtre taillée pour que le lecteur ait exactement son format.
            win.setContentSize(videoWindowSize(ratio: ratio, screen: win.screen ?? NSScreen.main))
            win.center()
        } else if win.frame.origin == .zero {
            win.center()
        }

        let closeDelegate = CloseDelegate()
        win.delegate = closeDelegate
        delegate = closeDelegate
        window = win

        // Boucle modale : rend la main quand la fenêtre se ferme.
        NSApp.runModal(for: win)

        win.orderOut(nil)
        window = nil
        delegate = nil
        state.quickLookBookmark = nil
    }

    /// Taille de contenu pour un lecteur de format `ratio` (largeur / hauteur),
    /// à côté du panneau de notes, en tenant dans ~85 % de l'écran.
    private static func videoWindowSize(ratio: CGFloat, screen: NSScreen?) -> NSSize {
        let visible = screen?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let notes = QuickLookSheet.notesPanelWidth + 1
        let header = QuickLookSheet.headerHeight
        let maxW = visible.width * 0.85 - notes
        let maxH = visible.height * 0.85 - header

        // Vidéo horizontale : hauteur de référence 540 ; Short vertical : 720.
        var playerH = min(ratio >= 1 ? 540 : 720, maxH)
        var playerW = playerH * ratio
        if playerW > maxW {
            playerW = maxW
            playerH = playerW / ratio
        }
        return NSSize(width: max(620, (playerW + notes).rounded()),
                      height: max(480, (playerH + header).rounded()))
    }

    private final class CloseDelegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            NSApp.stopModal()
        }
    }
}

/// Contenu de la fenêtre modale d'aperçu.
private struct QuickLookModalContent: View {
    @Bindable var state: AppState

    var body: some View {
        if let bm = state.quickLookBookmark {
            QuickLookSheet(bookmark: bm, state: state)
                .id(bm.id)
        } else {
            Color.clear.frame(width: 1, height: 1)
        }
    }
}

struct QuickLookSheet: View {
    let bookmark: Bookmark
    @Bindable var state: AppState

    @State private var noteText: String = ""
    @State private var playerBridge = YouTubePlayerBridge()
    @State private var previewMode: WebPreviewTab = .reader
    @State private var youtubeMode: YouTubeViewTab = .embed

    private enum WebPreviewTab: String, CaseIterable {
        case reader = "Mode Lecture"
        case web = "Page Web"
    }

    private enum YouTubeViewTab: String, CaseIterable {
        case embed = "Lecteur"
        case watchPage = "Page YouTube"
    }

    /// Format du lecteur : 9:16 pour un Short YouTube, 16:9 pour les autres vidéos,
    /// nil si le signet n'est pas une vidéo YouTube.
    static func videoAspectRatio(for bookmark: Bookmark) -> CGFloat? {
        guard MetadataFetcher.extractYouTubeVideoID(from: bookmark.url) != nil else { return nil }
        return bookmark.url.lowercased().contains("/shorts/") ? 9.0 / 16.0 : 16.0 / 9.0
    }

    /// Largeur du panneau de notes à droite du lecteur.
    static let notesPanelWidth: CGFloat = 315
    /// Hauteur approximative de l'en-tête (titre, boutons).
    static let headerHeight: CGFloat = 64

    private var youtubeVideoID: String? {
        MetadataFetcher.extractYouTubeVideoID(from: bookmark.url)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 12) {
                FaviconView(filename: bookmark.faviconFile, paths: state.paths, isYouTube: bookmark.isYouTube)
                VStack(alignment: .leading, spacing: 2) {
                    Text(bookmark.title)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Text(bookmark.author.isEmpty ? bookmark.domain : "\(bookmark.author) · \(bookmark.domain)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let dur = bookmark.formattedDuration {
                            Text("· \(dur)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()

                if bookmark.isYouTube || bookmark.mediaType == .video {
                    Button {
                        state.toggleWatched(bookmark)
                    } label: {
                        Label(
                            bookmark.isWatched ? "Vu" : "Marquer vu",
                            systemImage: bookmark.isWatched ? "checkmark.circle.fill" : "circle"
                        )
                    }
                    .buttonStyle(.bordered)
                    .tint(bookmark.isWatched ? .green : .secondary)
                }

                if youtubeVideoID != nil {
                    Picker("Affichage", selection: $youtubeMode) {
                        ForEach(YouTubeViewTab.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                } else {
                    Picker("Mode", selection: $previewMode) {
                        ForEach(WebPreviewTab.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                Button {
                    state.openBookmarkInBrowser(bookmark)
                } label: {
                    Label("Ouvrir", systemImage: "arrow.up.right")
                }
                .buttonStyle(.bordered)

                Button("Fermer") {
                    commitNote()
                    QuickLookPresenter.close()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            if let videoID = youtubeVideoID {
                youtubeQuickLookBody(videoID: videoID)
            } else {
                webQuickLookBody
            }
        }
        .frame(minWidth: 620, idealWidth: 1020, minHeight: 480, idealHeight: 640)
        .onAppear {
            noteText = bookmark.note
            previewMode = bookmark.hasOfflineArchive ? .reader : .web
        }
        // Fenêtre fermée par le bouton rouge, ou autre signet ouvert dans l'aperçu :
        // on n'oublie pas la note en cours.
        .onDisappear {
            commitNote()
        }
    }

    @ViewBuilder
    private func youtubeQuickLookBody(videoID: String) -> some View {
        HStack(spacing: 0) {
            if youtubeMode == .embed {
                // Le lecteur garde le format de la vidéo quand on redimensionne la fenêtre.
                YouTubeEmbedWebView(videoID: videoID, bridge: playerBridge)
                    .aspectRatio(Self.videoAspectRatio(for: bookmark) ?? 16.0 / 9.0, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black)
            } else if let watchURL = URL(string: "https://www.youtube.com/watch?v=\(videoID)") {
                EmbeddedWebView(url: watchURL, reloadToken: 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            // Live Timestamped Notes Side Panel
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Notes horodatées", systemImage: "clock.badge.checkmark")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Sauvegarder") {
                        commitNote()
                        state.showToast("Notes enregistrées")
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }

                Button {
                    captureLiveTimestamp()
                } label: {
                    Label("Capturer l'horodatage courant (⌘T)", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.youtubeRed)
                .keyboardShortcut("t", modifiers: .command)

                let parsedTimestamps = Self.extractTimestamps(from: noteText)
                if !parsedTimestamps.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(parsedTimestamps, id: \.label) { ts in
                                Button {
                                    playerBridge.seek(to: ts.seconds)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 8))
                                        Text(ts.label)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Theme.youtubeRed.opacity(0.14), in: Capsule())
                                    .foregroundStyle(Theme.youtubeRed)
                                }
                                .buttonStyle(.plain)
                                .help("Sauter instantanément à \(ts.label)")
                            }
                        }
                    }
                }

                TextEditor(text: $noteText)
                    .font(.system(size: 13))
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )

                Text("Appuie sur ⌘T pendant la lecture pour capturer la seconde exacte. Clique sur une pastille pour y sauter sans recharger la vidéo.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: Self.notesPanelWidth)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    @ViewBuilder
    private var webQuickLookBody: some View {
        switch previewMode {
        case .reader:
            if bookmark.hasOfflineArchive {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("Archive locale hors-ligne", systemImage: "book.closed.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.teal)
                            if let date = bookmark.archivedAt {
                                Text("· sauvegardée le \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Actualiser l'archive") {
                                state.archiveArticleAsync(bookmark)
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                        }

                        Text(bookmark.title)
                            .font(.system(size: 24, weight: .bold))

                        Divider()

                        Text(bookmark.archivedText)
                            .font(.system(size: 15, weight: .regular))
                            .lineSpacing(6)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: 700, alignment: .leading)
                    .padding(32)
                    .frame(maxWidth: .infinity)
                }
                .background(Color(nsColor: .textBackgroundColor))
            } else {
                VStack(spacing: 14) {
                    ContentUnavailableView(
                        "Aucune copie hors-ligne",
                        systemImage: "arrow.down.doc",
                        description: Text("Archivez le texte épuré de cette page en local pour la relire hors-ligne et l'indexer dans la recherche plein texte.")
                    )
                    Button {
                        state.archiveArticleAsync(bookmark)
                    } label: {
                        if state.archivingIds.contains(bookmark.id) {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Archiver cette page hors-ligne", systemImage: "arrow.down.circle.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.archivingIds.contains(bookmark.id))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

        case .web:
            if let url = URL(string: bookmark.url) {
                EmbeddedWebView(url: url, reloadToken: 0)
            } else {
                ContentUnavailableView("URL invalide", systemImage: "exclamationmark.triangle")
            }
        }
    }

    private func captureLiveTimestamp() {
        Task { @MainActor in
            let sec = await playerBridge.getCurrentTimeSeconds()
            let formatted = Self.formatTimestamp(seconds: sec)
            let prefix = noteText.isEmpty || noteText.hasSuffix("\n") ? "" : "\n"
            noteText += "\(prefix)[\(formatted)] "
            commitNote()
        }
    }

    private func commitNote() {
        guard noteText != bookmark.note else { return }
        var updated = bookmark
        updated.note = noteText
        state.updateBookmark(updated)
    }

    static func formatTimestamp(seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let rem = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, rem)
        }
        return String(format: "%02d:%02d", m, rem)
    }

    struct ParsedTimestamp: Hashable {
        let label: String
        let seconds: Int
    }

    static func extractTimestamps(from text: String) -> [ParsedTimestamp] {
        guard let regex = try? NSRegularExpression(pattern: "\\[(\\d{1,2}:\\d{2}(?::\\d{2})?)\\]") else {
            return []
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var seen = Set<String>()
        var result: [ParsedTimestamp] = []
        for match in matches {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            let label = String(text[r])
            if seen.contains(label) { continue }
            let parts = label.split(separator: ":").compactMap { Int($0) }
            let total: Int
            if parts.count == 2 {
                total = parts[0] * 60 + parts[1]
            } else if parts.count == 3 {
                total = parts[0] * 3600 + parts[1] * 60 + parts[2]
            } else {
                continue
            }
            seen.insert(label)
            result.append(ParsedTimestamp(label: label, seconds: total))
        }
        return result
    }
}

private struct YouTubeEmbedWebView: NSViewRepresentable {
    let videoID: String
    let bridge: YouTubePlayerBridge

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.setValue(false, forKey: "drawsBackground")
        bridge.webView = webView
        loadEmbed(in: webView, context: context)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        bridge.webView = webView
        if context.coordinator.lastVideoID != videoID {
            loadEmbed(in: webView, context: context)
        }
    }

    private func loadEmbed(in webView: WKWebView, context: Context) {
        context.coordinator.lastVideoID = videoID
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = "localhost"
        comps.port = Int(LocalAPIServer.defaultPort)
        comps.path = "/embed/youtube"
        comps.queryItems = [URLQueryItem(name: "v", value: videoID)]
        if let url = comps.url {
            webView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastVideoID: String = ""
    }
}

private struct EmbeddedWebView: NSViewRepresentable {
    let url: URL
    let reloadToken: Int

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastURL != url || context.coordinator.lastToken != reloadToken {
            context.coordinator.lastURL = url
            context.coordinator.lastToken = reloadToken
            webView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastURL: URL?
        var lastToken: Int = -1
    }
}
