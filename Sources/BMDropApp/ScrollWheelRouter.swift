import AppKit

/// Envoie chaque mouvement de molette / trackpad à la zone défilante située
/// sous le pointeur, sans qu'il faille cliquer d'abord dans cette zone
/// (focus resté dans la barre latérale, la recherche ou une autre fenêtre).
@MainActor
enum ScrollWheelRouter {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // Les moniteurs locaux sont appelés sur le fil principal.
            MainActor.assumeIsolated { route(event) } ? nil : event
        }
    }

    /// Renvoie `true` si l'événement a été transmis à la zone sous le pointeur.
    private static func route(_ event: NSEvent) -> Bool {
        let mouse = NSEvent.mouseLocation
        // Fenêtre visible la plus en avant sous le pointeur
        guard let window = NSApp.orderedWindows.first(where: { $0.isVisible && $0.frame.contains(mouse) }),
              let content = window.contentView else { return false }
        let point = content.convert(window.convertPoint(fromScreen: mouse), from: nil)
        guard let hit = content.hitTest(point),
              let scrollView = (hit as? NSScrollView) ?? hit.enclosingScrollView else { return false }
        scrollView.scrollWheel(with: event)
        return true
    }
}
