import AppKit
import NotchCore

/// One row of the Shelf's right-click menu.
typealias ShelfMenuEntry = NotchMenuEntry

/// The Shelf's own menu: the shared notch-styled pop-up, with the Shelf's VoiceOver name.
@MainActor
final class ShelfMenuPanel {
    private let panel: NotchMenuPanel

    var isOpen: Bool { panel.isOpen }

    init(entries: [ShelfMenuEntry], at point: CGPoint, onClose: @escaping () -> Void) {
        panel = NotchMenuPanel(
            entries: entries,
            at: point,
            label: String(localized: "Shelf menu", comment: "VoiceOver name of the Shelf right-click menu"),
            onClose: onClose
        )
    }

    func handleKey(_ event: NSEvent) -> Bool { panel.handleKey(event) }

    func close() { panel.close() }
}
