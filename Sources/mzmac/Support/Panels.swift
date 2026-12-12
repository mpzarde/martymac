import AppKit
import SwiftUI

/// Hosting view that reacts to the first click even when MartyMac isn't active.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless floating panel that can take keyboard focus without activating
/// MartyMac, so the previously active app stays frontmost (needed for paste).
final class FloatingPanel: NSPanel {
    /// Factory rather than a custom init, so all of NSPanel's initializers stay inherited.
    static func make(size: NSSize) -> FloatingPanel {
        let panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

extension NSWindow {
    /// Shows a window in front of other apps' windows. MartyMac has no Dock icon,
    /// so it's rarely the active app, and macOS may decline `NSApp.activate()` (it's
    /// cooperative), which would leave the window hidden behind the app the user is
    /// in. Ordering it front regardless keeps it visible either way; a click on it
    /// then activates MartyMac as usual.
    func showInFront() {
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}

extension NSScreen {
    /// The screen under the mouse pointer.
    static var current: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main
    }
}
