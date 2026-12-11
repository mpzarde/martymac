import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class EditorModel: ObservableObject {
    let image: CGImage
    let pointSize: CGSize
    let pixelated: CGImage

    @Published var annotations: [Annotation] = []
    @Published private(set) var redoStack: [Annotation] = []
    @Published var tool: Tool = .arrow
    @Published var color: MarkColor = .red
    @Published var draft: Annotation?
    @Published var pendingTextOrigin: CGPoint?
    @Published var pendingText = ""

    /// Called with the flattened image when the user copies or finishes.
    var onCopy: ((CGImage, CGSize) -> Void)?
    var onClose: (() -> Void)?

    init(image: CGImage, pointSize: CGSize) {
        self.image = image
        self.pointSize = pointSize
        self.pixelated = Renderer.pixelated(image)
    }

    var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }

    /// Pixels per point (2 for Retina captures).
    var backingScale: CGFloat { pointSize.width > 0 ? pixelSize.width / pointSize.width : 1 }

    var lineWidth: CGFloat { max(3, 3 * backingScale, min(pixelSize.width, pixelSize.height) / 220) }

    var fontSize: CGFloat { max(16 * backingScale, min(pixelSize.width, pixelSize.height) / 28) }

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
        case .arrow: return .arrow(start, end)
        case .highlight: return .highlight(rect)
        case .blur: return .blur(rect)
        case .text: return .text(end, "", fontSize)
        }
    }

    private func add(_ annotation: Annotation) {
        annotations.append(annotation)
        redoStack.removeAll()
    }

    func undo() {
        if pendingTextOrigin != nil {
            cancelPendingText()
        } else if let last = annotations.popLast() {
            redoStack.append(last)
        }
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        annotations.append(next)
    }

    // MARK: Output

    func flattened() -> CGImage? {
        commitPendingText()
        if annotations.isEmpty { return image }
        return Renderer.render(base: image, pixelated: pixelated, annotations: annotations, lineWidth: lineWidth)
    }

    func copy() {
        guard let result = flattened() else { return }
        onCopy?(result, pointSize)
    }

    func done() {
        copy()
        onClose?()
    }

    func save() {
        guard let result = flattened(), let png = ImageUtil.pngData(result, pointSize: pointSize) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        panel.nameFieldStringValue = "Screenshot \(formatter.string(from: Date())).png"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
