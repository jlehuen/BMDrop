import AppKit
import BMDropCore
import SwiftUI

/// Vérifie la présence de l'extension BMDrop dans les navigateurs Chromium et guide
/// son installation (le navigateur exige un clic sur « Charger l'extension non empaquetée »).
struct BrowserExtensionSheet: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppState.extensionPromptDisabledKey) private var promptDisabled = false

    @State private var statuses: [BrowserExtensionStatus] = []
    @State private var installingFor: BrowserKind?
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.accentBlue)
                Text("Extension navigateur BMDrop")
                    .font(.headline)
            }
            Text("L'extension ajoute un bouton BMDrop dans la barre d'outils du navigateur et sous les vidéos YouTube, pour enregistrer une page en un clic.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if statuses.isEmpty {
                Text("Aucun navigateur compatible trouvé (Brave, Chrome, Edge, Vivaldi, Chromium, Opera).")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                VStack(spacing: 0) {
                    ForEach(statuses) { status in
                        row(status)
                        if status.id != statuses.last?.id { Divider() }
                    }
                }
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
            }

            if let browser = installingFor {
                instructions(for: browser)
            }

            if let errorText {
                Text(errorText).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Toggle("Ne plus vérifier au lancement", isOn: $promptDisabled)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Spacer()
                Button("Vérifier à nouveau") { refresh() }
                Button("Fermer") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { refresh() }
    }

    @ViewBuilder
    private func row(_ status: BrowserExtensionStatus) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .foregroundStyle(.secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.browser.displayName)
                if status.profiles.count > 1 {
                    Text(status.profiles.map { "\($0.name) \($0.isInstalled ? "✓" : "–")" }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if status.isInstalledEverywhere {
                Label("Installée", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                if status.isInstalledSomewhere {
                    Text("Partiellement").font(.caption).foregroundStyle(.orange)
                }
                Button("Installer…") { install(for: status.browser) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func instructions(for browser: BrowserKind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Dans \(browser.displayName) (page des extensions ouverte) :")
                .font(.subheadline.weight(.semibold))
            step(1, "Activez le « Mode développeur » (en haut à droite).")
            step(2, "Cliquez sur « Charger l'extension non empaquetée ».")
            step(3, "Dans la fenêtre de choix, tapez ⇧⌘G, collez (⌘V) le chemin déjà copié, puis validez « Sélectionner ».")
            step(4, "Revenez ici et cliquez sur « Vérifier à nouveau ».")
            Text(BrowserExtensionManager.installDirectory.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentBlue.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n).").bold().frame(width: 16, alignment: .trailing)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private func refresh() {
        statuses = BrowserExtensionManager.statuses()
        if let browser = installingFor,
           statuses.first(where: { $0.browser == browser })?.isInstalledEverywhere == true {
            installingFor = nil
        }
    }

    /// Prépare le dossier, copie son chemin, ouvre la page des extensions du navigateur.
    private func install(for browser: BrowserKind) {
        errorText = nil
        guard let bundled = AppState.bundledExtensionURL else {
            errorText = "L'extension n'est pas incluse dans cette copie de BMDrop (recompilez avec build_app.sh)."
            return
        }
        do {
            let folder = try BrowserExtensionManager.prepareInstallFolder(from: bundled)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(folder.path, forType: .string)

            if let id = browser.bundleIdentifier,
               let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
               let page = browser.extensionsPageURL {
                NSWorkspace.shared.open([page], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([folder])
            }
            installingFor = browser
        } catch {
            errorText = "Impossible de préparer l'extension : \(error.localizedDescription)"
        }
    }
}
