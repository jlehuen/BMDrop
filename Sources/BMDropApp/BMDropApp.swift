import AppKit
import BMDropCore
import SwiftUI

@main
struct BMDropApplication: App {
    @State private var state = AppState()

    var body: some Scene {
        WindowGroup("BMDrop") {
            ContentView(state: state)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear { ScrollWheelRouter.install() }
                .onOpenURL { url in
                    state.handleIncomingURL(url)
                }
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .help) {
                ManualMenuButton()
            }

            CommandGroup(replacing: .newItem) {
                Button("Nouveau signet…") {
                    state.isAddingBookmark = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Nouvelle collection…") {
                    state.newSubcollectionParentId = nil
                    state.editingCollection = nil
                    state.isCreatingCollection = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("Importer depuis un navigateur…") {
                    state.isShowingBrowserImport = true
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Button("Installer l'extension navigateur…") {
                    state.isShowingExtensionSetup = true
                }

                Button("Importer un dossier .webloc…") {
                    state.chooseWeblocFolderToImport()
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Divider()

                Button("Révéler la bibliothèque dans le Finder") {
                    state.revealLibraryInFinder()
                }

                Divider()

                Button("Supprimer tous les tags…") {
                    state.isConfirmingDeleteAllTags = true
                }
                .disabled(state.tags.isEmpty)
            }
        }

        Window("Manuel de BMDrop", id: ManualView.windowID) {
            ManualView()
        }
        .defaultSize(width: 980, height: 780)

        Settings {
            SettingsView(state: state)
        }

        MenuBarExtra("BMDrop", systemImage: "bookmark.fill") {
            MenuBarView(state: state)
        }
        .menuBarExtraStyle(.window)
    }
}
