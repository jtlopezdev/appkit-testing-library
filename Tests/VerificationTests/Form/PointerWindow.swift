import AppKit

/// The same window is borrowed while hidden and presented by the reference
/// app. The normal window route deliberately swallows clicks on Undo.
@MainActor
final class PointerWindow: NSWindow {
    private var intercepting = false

    override func sendEvent(_ event: NSEvent) {
        if let pane = contentViewController as? ArchivePane {
            if event.type == .leftMouseDown { intercepting = pane.intercept(event) }
            if intercepting && [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type) {
                if event.type == .leftMouseUp { intercepting = false }
                return
            }
        }
        if event.type == .leftMouseDown, let gallery = contentViewController as? GalleryPane {
            gallery.recordWindowDown()
        }
        if event.type == .leftMouseDown, let label = contentViewController as? LabelPane {
            label.recordWindowDown()
        }
        if event.type == .leftMouseDown, let history = contentViewController as? HistoryPane {
            history.recordWindowDown()
        }
        if event.type == .leftMouseDown, let roster = contentViewController as? RosterPane {
            roster.recordWindowDown()
        }
        super.sendEvent(event)
    }
}
