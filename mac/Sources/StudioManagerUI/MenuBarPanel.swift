import AppKit

/// Reopens the menu bar panel. macOS's calendar permission dialog takes focus,
/// which closes the panel, so a new user who has just granted access would
/// otherwise be left looking at nothing until they found the icon again.
///
/// SwiftUI's MenuBarExtra has no API to open its window, so this clicks the
/// app's own status item. It does nothing if the panel is already open, since
/// a click would then close it.
@MainActor
enum MenuBarPanel {
    static func reopen() {
        let windows = NSApp.windows
        // A menu bar app's only other window is the panel. The permission
        // dialog belongs to another process, so isn't in this list.
        let panelOpen = windows.contains { $0.isVisible && !isStatusBarWindow($0) }
        guard !panelOpen,
              let button = windows.lazy.filter(isStatusBarWindow)
                .compactMap({ $0.contentView.flatMap(statusButton(in:)) }).first
        else { return }
        NSApp.activate()
        button.performClick(nil)
    }

    private static func isStatusBarWindow(_ window: NSWindow) -> Bool {
        String(describing: type(of: window)).contains("StatusBar")
    }

    private static func statusButton(in view: NSView) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let button = statusButton(in: subview) { return button }
        }
        return nil
    }
}
