import AppKit
import BMDropCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@objc(ShareViewController)
public final class ShareViewController: NSViewController {
    private var model = ShareSheetModel()

    public override func loadView() {
        let rootView = ShareSheetView(
            model: model,
            onCancel: { [weak self] in self?.cancelShare() },
            onSave: { [weak self] in self?.performSave() }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 310)
        self.view = hosting
        self.preferredContentSize = NSSize(width: 420, height: 310)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        extractSharedItem()
    }

    private func extractSharedItem() {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            return
        }

        for item in extensionItems {
            if let attrTitle = item.attributedTitle?.string, !attrTitle.isEmpty, model.title.isEmpty {
                model.title = attrTitle
            }
            if let attrText = item.attributedContentText?.string, !attrText.isEmpty, model.title.isEmpty {
                if !attrText.lowercased().hasPrefix("http") {
                    model.title = attrText
                }
            }
            guard let attachments = item.attachments else { continue }
            for provider in attachments {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] data, _ in
                        let resolvedURL: URL?
                        if let u = data as? URL {
                            resolvedURL = u
                        } else if let nsData = data as? Data,
                                  let str = String(data: nsData, encoding: .utf8) {
                            resolvedURL = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines))
                        } else if let str = data as? String {
                            resolvedURL = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines))
                        } else {
                            resolvedURL = nil
                        }
                        if let resolvedURL {
                            Task { @MainActor [weak self] in
                                self?.applyDetectedURL(resolvedURL.absoluteString)
                            }
                        }
                    }
                    return
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] data, _ in
                        guard let text = data as? String else { return }
                        if let found = Self.extractFirstURL(in: text) {
                            Task { @MainActor [weak self] in
                                self?.applyDetectedURL(found)
                            }
                        }
                    }
                    return
                }
            }
        }
    }

    @MainActor
    private func applyDetectedURL(_ urlString: String) {
        model.url = urlString
        model.isYouTube = MetadataFetcher.extractYouTubeVideoID(from: urlString) != nil
        if model.title.isEmpty {
            model.title = Bookmark.extractDomain(from: urlString)
        }
    }

    private static func extractFirstURL(in text: String) -> String? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url?.absoluteString
    }

    @MainActor
    private func performSave() {
        let normalized = MetadataFetcher.normalizeURLString(model.url)
        guard URL(string: normalized) != nil else {
            model.errorText = "URL invalide."
            return
        }

        var components = URLComponents()
        components.scheme = "bmdrop"
        components.host = "add"
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "url", value: normalized)
        ]

        let cleanTitle = model.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            queryItems.append(URLQueryItem(name: "title", value: cleanTitle))
        }
        let cleanTags = model.tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ",")
        if !cleanTags.isEmpty {
            queryItems.append(URLQueryItem(name: "tags", value: cleanTags))
        }
        let cleanNote = model.noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanNote.isEmpty {
            queryItems.append(URLQueryItem(name: "note", value: cleanNote))
        }
        components.queryItems = queryItems
        // URLComponents laisse les « + » tels quels ; l'app lit « + » comme une espace
        // (convention des formulaires), donc on encode les vrais « + » (ex. « C++ »).
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")

        guard let handoffURL = components.url else {
            model.errorText = "Impossible de préparer le transfert vers BMDrop."
            return
        }

        // Deliver directly to BMDrop.app via URL scheme (works cleanly from macOS App Sandbox).
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open(handoffURL, configuration: config) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            }
        }
    }

    private func cancelShare() {
        let err = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        extensionContext?.cancelRequest(withError: err)
    }
}

@MainActor
@Observable
private final class ShareSheetModel {
    var url: String = ""
    var title: String = ""
    var tagsText: String = ""
    var noteText: String = ""
    var isYouTube: Bool = false
    var errorText: String?
}

private struct ShareSheetView: View {
    @Bindable var model: ShareSheetModel
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 37/255, green: 99/255, blue: 235/255))
                Text("Enregistrer dans BMDrop")
                    .font(.headline)
                Spacer()
                if model.isYouTube {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                        Text("YouTube")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(red: 225/255, green: 29/255, blue: 72/255), in: Capsule())
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                TextField("Titre", text: $model.title)
                    .textFieldStyle(.roundedBorder)

                TextField("URL", text: $model.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                TextField("Tags (séparés par des virgules)", text: $model.tagsText)
                    .textFieldStyle(.roundedBorder)

                TextField("Note (optionnelle)", text: $model.noteText)
                    .textFieldStyle(.roundedBorder)
            }

            if let err = model.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(Color(red: 205/255, green: 35/255, blue: 35/255))
            }

            Spacer(minLength: 4)

            HStack {
                Button("Annuler", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer", action: onSave)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 420, height: 310)
    }
}
