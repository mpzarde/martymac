import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
/// Observable (not ObservableObject): SwiftUI re-renders only the views that read
/// a property that changed, so e.g. drawing doesn't rebuild the toolbar buttons
/// (rebuilding them under a visible tooltip left the tooltip stuck on screen).
@Observable
final class EditorModel {
    let image: CGImage
    let pointSize: CGSize
    let pixelated: CGImage

    var annotations: [Annotation] = []
    private(set) var redoStack: [Annotation] = []
    var tool: Tool = .arrow
    var color: MarkColor = .yellow
    var arrowWidth: ArrowWidth = .medium
    var draft: Annotation?
    var pendingTextOrigin: CGPoint?
    var pendingText = ""
    /// True when there are annotations that haven't been copied or saved.
    private(set) var isDirty = false {
        didSet { if isDirty != oldValue { onDirtyChange?(isDirty) } }
    }

    /// Called with the flattened image when the user copies or finishes.
    @ObservationIgnored var onCopy: ((CGImage, CGSize) -> Void)?
    /// Closes the window unconditionally (after Done).
    @ObservationIgnored var onClose: (() -> Void)?
    /// Asks the window to close; it confirms first if there are unsaved changes.
    @ObservationIgnored var onRequestClose: (() -> Void)?
    /// Called when `isDirty` changes.
    @ObservationIgnored var onDirtyChange: ((Bool) -> Void)?

    /// The image's name, e.g. "Screenshot 2026-12-11 at 14.03.22": the window title
    /// and the name the Save panel suggests.
    let name: String

    init(image: CGImage, pointSize: CGSize, name: String) {
        self.image = image
        self.pointSize = pointSize
        self.name = name
        self.pixelated = Renderer.pixelated(image)
    }

    var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }

    /// Pixels per point (2 for Retina captures).
    var backingScale: CGFloat { pointSize.width > 0 ? pixelSize.width / pointSize.width : 1 }

    /// The Medium arrow width for this image; Thin and Thick scale it.
    private var baseLineWidth: CGFloat { max(3, 3 * backingScale, min(pixelSize.width, pixelSize.height) / 220) }

    var fontSize: CGFloat { max(16 * backingScale, min(pixelSize.width, pixelSize.height) / 28) }

    /// Unsaved work, including text still being typed.
    var hasUnsavedChanges: Bool {
        isDirty || !pendingText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var canUndo: Bool { !annotations.isEmpty || pendingTextOrigin != nil }
    var canRedo: Bool { !redoStack.isEmpty }

    // MARK: Drawing

    func dragChanged(from start: CGPoint, to current: CGPoint) {
        guard tool != .text else { return }
        draft = Annotation(kind: kind(from: start, to: current), color: color)
    }

    func dragEnded(from start: CGPoint, to end: CGPoint) {
        draft = nil
        if tool == .text {
            commitPendingText()
            pendingTextOrigin = end
            pendingText = ""
            return
        }
        let newKind = kind(from: start, to: end)
        guard newKind.isMeaningful else { return }
        add(Annotation(kind: newKind, color: color))
    }

    func commitPendingText() {
        defer {
            pendingTextOrigin = nil
            pendingText = ""
        }
        guard let origin = pendingTextOrigin else { return }
        let annotation = Annotation(kind: .text(origin, pendingText, fontSize), color: color)
        if annotation.kind.isMeaningful { add(annotation) }
    }

    func cancelPendingText() {
        pendingTextOrigin = nil
        pendingText = ""
    }

    private func kind(from start: CGPoint, to end: CGPoint) -> Annotation.Kind {
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x - start.x), height: abs(end.y - start.y))
        switch tool {
        case .arrow: return .arrow(start, end, max(1, baseLineWidth * arrowWidth.scale))
        case .highlight: return .highlight(rect)
        case .blur: return .blur(rect)
        case .text: return .text(end, "", fontSize)
        }
    }

    private func add(_ annotation: Annotation) {
        annotations.append(annotation)
        redoStack.removeAll()
        isDirty = true
    }

    func undo() {
        if pendingTextOrigin != nil {
            cancelPendingText()
        } else if let last = annotations.popLast() {
            redoStack.append(last)
            isDirty = true
        }
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        annotations.append(next)
        isDirty = true
    }

    // MARK: Output

    func flattened() -> CGImage? {
        commitPendingText()
        if annotations.isEmpty { return image }
        return Renderer.render(base: image, pixelated: pixelated, annotations: annotations)
    }

    func copy() {
        guard let result = flattened() else { return }
        onCopy?(result, pointSize)
        isDirty = false
    }

    func done() {
        copy()
        onClose?()
    }

    /// Esc: drop text being typed; otherwise close without copying (confirming
    /// first if there are unsaved annotations).
    func cancel() {
        if pendingTextOrigin != nil {
            cancelPendingText()
        } else {
            onRequestClose?()
        }
    }

    func save() {
        guard let result = flattened(), let png = ImageUtil.pngData(result, pointSize: pointSize) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(name).png"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            isDirty = false
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
