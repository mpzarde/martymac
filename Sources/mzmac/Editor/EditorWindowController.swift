import AppKit
import SwiftUI

@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    private static var instances: [EditorWindowController] = []

    private let window: NSWindow
    private let model: EditorModel

    static func open(image: CGImage, pointSize: CGSize, onCopy: @escaping (CGImage, CGSize) -> Void) {
        let controller = EditorWindowController(image: image, pointSize: pointSize, onCopy: onCopy)
        instances.append(controller)
        NSApp.activate()
        controller.window.makeKeyAndOrderFront(nil)
    }

    private init(image: CGImage, pointSize: CGSize, onCopy: @escaping (CGImage, CGSize) -> Void) {
        model = EditorModel(image: image, pointSize: pointSize)

        // Show the image at 100% if it fits in 85% of the screen, else scale down.
        let screen = NSScreen.current?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let toolbarHeight: CGFloat = 52, padding: CGFloat = 40
        let maxContent = CGSize(width: screen.width * 0.85, height: screen.height * 0.85 - toolbarHeight)
        let fitScale = min(1, maxContent.width / max(pointSize.width, 1), maxContent.height / max(pointSize.height, 1))
        let contentSize = NSSize(
            width: max(640, pointSize.width * fitScale + padding),
            height: max(420, pointSize.height * fitScale + padding + toolbarHeight)
        )

        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        window.title = "Annotate"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingController(rootView: EditorView(model: model))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(contentSize)
        window.center()

        model.onCopy = onCopy
        model.onClose = { [weak self] in self?.window.close() }
    }

    func windowWillClose(_ notification: Notification) {
        Self.instances.removeAll { $0 === self }
    }
}
