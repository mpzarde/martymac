import AppKit
import SwiftUI

@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    private static var instances: [EditorWindowController] = []

    private let window: NSWindow
    private let model: EditorModel

    /// `kind` is "Screenshot" or "Image": the window title. The date goes in the
    /// subtitle and, macOS-screenshot style, in the name Save… suggests.
    static func open(image: CGImage, pointSize: CGSize, kind: String, date: Date,
                     onCopy: @escaping (CGImage, CGSize) -> Void) {
        let controller = EditorWindowController(image: image, pointSize: pointSize, kind: kind, date: date,
                                                onCopy: onCopy)
        instances.append(controller)
        controller.window.showInFront()
        // SwiftUI fills in the toolbar during the first layout.
        DispatchQueue.main.async { controller.styleDoneButton() }
    }

    private init(image: CGImage, pointSize: CGSize, kind: String, date: Date,
                 onCopy: @escaping (CGImage, CGSize) -> Void) {
        let fileDate = DateFormatter()
        fileDate.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        model = EditorModel(image: image, pointSize: pointSize, name: "\(kind) \(fileDate.string(from: date))")

        // Show the image at 100% if it fits in 85% of the screen, else scale down.
        let screen = NSScreen.current?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // The unified title bar + toolbar sits outside the content area.
        let chromeHeight: CGFloat = 52, padding: CGFloat = 40
        let maxContent = CGSize(width: screen.width * 0.85, height: screen.height * 0.85 - chromeHeight)
        let fitScale = min(1, maxContent.width / max(pointSize.width, 1), maxContent.height / max(pointSize.height, 1))
        let contentSize = NSSize(
            width: max(EditorView.minWidth, pointSize.width * fitScale + padding),
            height: max(420, pointSize.height * fitScale + padding)
        )

        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        window.title = kind
        window.subtitle = date.formatted(date: .abbreviated, time: .shortened)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingController(rootView: EditorView(model: model))
        hosting.sizingOptions = []
        // Puts the SwiftUI .toolbar into the window's real (unified) toolbar.
        hosting.sceneBridgingOptions = [.toolbars]
        window.toolbarStyle = .unified
        window.contentViewController = hosting
        window.setContentSize(contentSize)
        window.center()

        model.onCopy = onCopy
        model.onClose = { [weak self] in self?.window.close() }
        model.onRequestClose = { [weak self] in self?.window.performClose(nil) }
        // The dot in the close button, as in any window with unsaved changes.
        model.onDirtyChange = { [weak self] dirty in
            self?.window.isDocumentEdited = dirty
        }
    }

    /// Done is the main action, so it should be the prominent (accent-colored)
    /// toolbar button. SwiftUI's button styles don't reach the toolbar on macOS 26+,
    /// so this sets AppKit's own style on the toolbar item.
    private func styleDoneButton() {
        guard #available(macOS 26, *), let items = window.toolbar?.items else { return }
        Log.info("editor toolbar items: \(items.map { "\($0.itemIdentifier.rawValue) [\($0.label)]" })")
        for item in items where item.itemIdentifier.rawValue.hasSuffix("done") || item.label == "Done" {
            item.style = .prominent
        }
    }

    /// ⌘W, the close button and Esc all come here; Done closes directly.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Do you want to copy the annotated image before closing?"
        alert.informativeText = "Your annotations will be lost if you don't copy or save them."
        alert.addButton(withTitle: "Copy")
        let dontCopy = alert.addButton(withTitle: "Don't Copy")
        dontCopy.keyEquivalent = "d"
        dontCopy.keyEquivalentModifierMask = .command
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn: self.model.done()
            case .alertSecondButtonReturn: self.window.close()
            default: break
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        Self.instances.removeAll { $0 === self }
    }
}
