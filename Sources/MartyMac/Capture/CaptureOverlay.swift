import AppKit
import ScreenCaptureKit

/// A window the overlay can pick. Frames are in the display's top-left point
/// coordinates; `frame` may extend past the display, `visible` is clipped to it.
struct PickableWindow {
    let id: CGWindowID
    /// The app it belongs to, e.g. "Finder".
    let app: String
    let frame: CGRect
    let visible: CGRect
    /// The window on its own, unobscured; loaded in the background.
    var image: CGImage?
}

/// One stop when scrolling through what's under the pointer: a window (raised
/// over the windows covering it, or as it is) or, with no window, the whole screen.
struct CaptureStep: Equatable {
    var window: Int?
    var raised: Bool
}

/// The capture's pure logic, kept apart from the overlay so it can be tested.
enum CaptureGeometry {
    /// Front window as it is; then, if something covers it, the same window
    /// raised; then each window behind it, raised. With no window under the
    /// pointer, the whole screen.
    static func steps(at point: CGPoint, in windows: [PickableWindow]) -> [CaptureStep] {
        let under = windows.indices.filter { windows[$0].visible.contains(point) }
        guard let front = under.first else { return [CaptureStep(window: nil, raised: false)] }
        var steps = [CaptureStep(window: front, raised: false)]
        let covered = windows[..<front].contains { $0.visible.intersects(windows[front].visible) }
        if covered { steps.append(CaptureStep(window: front, raised: true)) }
        steps += under.dropFirst().map { CaptureStep(window: $0, raised: true) }
        return steps
    }

    /// A rectangle in points as whole pixels of an image at `scale`.
    static func pixelRect(_ rect: CGRect, scale: CGFloat) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale,
               width: rect.width * scale, height: rect.height * scale).integral
    }

    /// History name for a region: "Screen" when it covers the whole display.
    static func regionLabel(_ rect: CGRect, displaySize: CGSize) -> String {
        rect.size == displaySize ? "Screen" : "Region"
    }

    /// Ordinary app windows from a CGWindowList listing (front to back) that
    /// show on this display, in the display's top-left point coordinates.
    static func pickableWindows(from list: [[String: Any]], displayBounds: CGRect, ownPID: pid_t) -> [PickableWindow] {
        list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != ownPID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict),
                  bounds.width >= 20, bounds.height >= 20 else { return nil }
            let visible = bounds.intersection(displayBounds)
            guard !visible.isNull, !visible.isEmpty else { return nil }
            let offset = { (rect: CGRect) in rect.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY) }
            let app = info[kCGWindowOwnerName as String] as? String ?? "Window"
            return PickableWindow(id: id, app: app, frame: offset(bounds), visible: offset(visible))
        }
    }
}

enum OverlayChoice {
    case window(Int)
    /// A region of what was on screen, with the window raised at the time (if any)
    /// drawn on top, as the user saw it.
    case region(CGRect, raised: Int?)
}

/// Snagit-style capture: freezes the screen under the pointer, highlights the
/// window under the cursor, and switches to a region as soon as the user drags.
/// Scrolling (or Tab / arrow keys) steps back through the windows under the
/// pointer, raising each over the ones covering it. A key (F unless changed in
/// Settings) selects the whole screen. Click or Return takes the selection. A click without dragging takes
/// the highlighted window, or the whole screen when no window is under the cursor. The record key (⌘G
/// unless changed) records a GIF of the selection instead; pressed during a drag, of the region dragged.
@MainActor
enum FrozenCapture {
    enum Failure: Error { case noScreen, noDisplay, snapshot(Error) }

    enum Outcome {
        case image(CaptureResult)
        case recording(RecordingTarget)
    }

    /// Nil when the user cancelled.
    static func run() async throws -> Outcome? {
        guard let screen = NSScreen.current,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { throw Failure.noScreen }
        let displayID = CGDirectDisplayID(number.uint32Value)
        // Global top-left coordinates, the same space CGWindowList and SCWindow use.
        let displayBounds = CGDisplayBounds(displayID)
        let backingScale = screen.backingScaleFactor

        let windows = pickableWindows(on: displayBounds)
        let content: SCShareableContent
        let screenImage: CGImage
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            screenImage = try await snapshot(displayID: displayID, content: content,
                                             size: displayBounds.size, scale: backingScale)
        } catch {
            throw Failure.snapshot(error)
        }
        let scale = CGFloat(screenImage.width) / displayBounds.width

        let overlay = CaptureOverlayController(screen: screen, image: screenImage, windows: windows,
                                               fullScreenKey: AppController.shared.hotKeys.fullScreenKey,
                                               recordKey: AppController.shared.hotKeys.recordKey)

        // Each window on its own, front to back, so scrolling can raise it.
        let scWindows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        let loader = Task { @MainActor in
            for (index, window) in windows.enumerated() {
                if Task.isCancelled { return }
                guard let scWindow = scWindows[window.id],
                      let image = try? await captureWindow(scWindow, scale: scale) else { continue }
                if Task.isCancelled { return }
                overlay.setImage(image, forWindowAt: index)
            }
        }
        defer { loader.cancel() }

        guard let picked = await overlay.run() else { return nil }

        if picked.record {
            return recordingTarget(for: picked.choice, windows: picked.windows, content: content,
                                   displayID: displayID, screen: screen).map { .recording($0) }
        }
        let image: CaptureResult?
        switch picked.choice {
        case .window(let index):
            let window = picked.windows[index]
            if let windowImage = window.image {
                image = result(windowImage, scale: scale, label: window.app)
            } else {
                image = crop(screenImage, to: window.visible, scale: scale, label: window.app)
            }
        case .region(let rect, let raised):
            var source = screenImage
            if let raised, let composed = compose(screenImage, raising: picked.windows[raised], scale: scale) {
                source = composed
            }
            let label = CaptureGeometry.regionLabel(rect, displaySize: displayBounds.size)
            image = crop(source, to: rect, scale: scale, label: label)
        }
        return image.map { .image($0) }
    }

    /// A window is recorded on its own, even where other windows cover it. A region
    /// (or the whole screen) is recorded live, as it is on screen: a window raised
    /// while picking isn't really in front, so it shows only as far as it's visible.
    private static func recordingTarget(for choice: OverlayChoice, windows: [PickableWindow],
                                        content: SCShareableContent, displayID: CGDirectDisplayID,
                                        screen: NSScreen) -> RecordingTarget? {
        let displaySize = screen.frame.size
        /// Display top-left points to AppKit screen coordinates.
        let onScreen = { (rect: CGRect) in
            CGRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY,
                   width: rect.width, height: rect.height)
        }
        if case .window(let index) = choice,
           let scWindow = content.windows.first(where: { $0.windowID == windows[index].id }) {
            let window = windows[index]
            return RecordingTarget(filter: SCContentFilter(desktopIndependentWindow: scWindow), sourceRect: nil,
                                   pointSize: scWindow.frame.size, label: window.app,
                                   screenFrame: onScreen(window.visible))
        }
        let rect: CGRect
        switch choice {
        case .window(let index): rect = windows[index].visible
        case .region(let region, _): rect = region
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        let label: String
        if case .window(let index) = choice {
            label = windows[index].app
        } else {
            label = CaptureGeometry.regionLabel(rect, displaySize: displaySize)
        }
        return RecordingTarget(filter: filter, sourceRect: rect, pointSize: rect.size, label: label,
                               screenFrame: onScreen(rect))
    }

    static func result(_ image: CGImage, scale: CGFloat, label: String) -> CaptureResult? {
        let pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        guard let png = ImageUtil.pngData(image, pointSize: pointSize) else { return nil }
        return CaptureResult(cgImage: image, pointSize: pointSize, pngData: png, label: label)
    }

    static func crop(_ image: CGImage, to rect: CGRect, scale: CGFloat, label: String) -> CaptureResult? {
        guard let cropped = image.cropping(to: CaptureGeometry.pixelRect(rect, scale: scale)) else { return nil }
        return result(cropped, scale: scale, label: label)
    }

    /// The frozen screen with one window drawn on top of everything.
    static func compose(_ screen: CGImage, raising window: PickableWindow, scale: CGFloat) -> CGImage? {
        guard let windowImage = window.image,
              let space = screen.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: screen.width, height: screen.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let height = CGFloat(screen.height)
        context.draw(screen, in: CGRect(x: 0, y: 0, width: CGFloat(screen.width), height: height))
        // CGContext is bottom-left; window frames are top-left.
        let frame = window.frame
        context.draw(windowImage, in: CGRect(x: frame.minX * scale, y: height - frame.maxY * scale,
                                             width: frame.width * scale, height: frame.height * scale))
        return context.makeImage()
    }

    /// Ordinary app windows visible on this display, front to back.
    private static func pickableWindows(on displayBounds: CGRect) -> [PickableWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        return CaptureGeometry.pickableWindows(from: list, displayBounds: displayBounds,
                                               ownPID: ProcessInfo.processInfo.processIdentifier)
    }

    /// The whole display as it is right now, without the pointer and without
    /// MartyMac's own windows (such as a capture thumbnail still on screen).
    private static func snapshot(displayID: CGDirectDisplayID, content: SCShareableContent,
                                 size: CGSize, scale: CGFloat) async throws -> CGImage {
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw Failure.noDisplay
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(size.width * scale)
        config.height = Int(size.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// One window by itself, as if nothing covered it, at the screen's scale.
    private static func captureWindow(_ window: SCWindow, scale: CGFloat) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * scale)
        config.height = Int(window.frame.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

/// Shows the frozen screen and reports what the user picked, or nil on Esc.
@MainActor
final class CaptureOverlayController {
    private let panel: FloatingPanel
    private let view: CaptureOverlayView
    private var continuation: CheckedContinuation<Picked?, Never>?
    /// The app that was active before the overlay, to hand focus back to.
    private var previousApp: NSRunningApplication?

    /// What the user picked, the windows (with their images so far), and whether to record it.
    struct Picked {
        let choice: OverlayChoice
        let windows: [PickableWindow]
        let record: Bool
    }

    init(screen: NSScreen, image: CGImage, windows: [PickableWindow], fullScreenKey: HotKey?, recordKey: HotKey?) {
        panel = FloatingPanel.make(size: screen.frame.size)
        view = CaptureOverlayView(frame: NSRect(origin: .zero, size: screen.frame.size),
                                  image: image, windows: windows,
                                  pixelScale: CGFloat(image.width) / screen.frame.width,
                                  fullScreenKey: fullScreenKey, recordKey: recordKey)
        panel.level = .screenSaver
        panel.hasShadow = false
        panel.isOpaque = true
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
        panel.setFrame(screen.frame, display: false)
        view.onFinish = { [weak self] choice in self?.finish(choice) }
    }

    func setImage(_ image: CGImage, forWindowAt index: Int) {
        view.setImage(image, forWindowAt: index)
    }

    func run() async -> Picked? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            // macOS only lets the active app change the pointer, so MartyMac
            // becomes active while the overlay is up.
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            panel.orderFrontRegardless()
            panel.makeFirstResponder(view)
            view.updateHover()
            NSCursor.crosshair.set()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, self.continuation != nil else { return }
                if !NSApp.isActive { Log.info("capture: MartyMac did not become active; pointer may stay an arrow") }
                self.panel.invalidateCursorRects(for: self.view)
                NSCursor.crosshair.set()
            }
        }
    }

    private func finish(_ choice: OverlayChoice?) {
        panel.orderOut(nil)
        NSCursor.arrow.set()
        // Back to the app the user was in, so focus and paste go where they expect.
        previousApp?.activate()
        previousApp = nil
        continuation?.resume(returning: choice.map { Picked(choice: $0, windows: view.windows, record: view.record) })
        continuation = nil
    }
}

final class CaptureOverlayView: NSView {
    var onFinish: ((OverlayChoice?) -> Void)?
    private(set) var windows: [PickableWindow]

    private let image: NSImage
    private let pixelScale: CGFloat
    /// Selects the whole screen (as shown, with any raised window); pressed
    /// again, takes it.
    private let fullScreenKey: HotKey?
    private var fullScreen = false
    /// Records a GIF of what's selected; pressed while dragging, of the region
    /// once the mouse is released.
    private let recordKey: HotKey?
    private(set) var record = false
    /// What scrolling steps through at the current spot, front first; never empty.
    private var steps: [CaptureStep] = [CaptureStep(window: nil, raised: false)]
    private var depth = 0
    private var scrollAccumulator: CGFloat = 0
    private var dragStart: CGPoint?
    private var dragRect: CGRect?

    /// How far the pointer must move after mouse-down before it counts as a drag.
    private static let dragThreshold: CGFloat = 4
    /// Trackpad scrolling (in points) per step, so one swipe moves about one window.
    private static let scrollStep: CGFloat = 24

    init(frame: NSRect, image: CGImage, windows: [PickableWindow], pixelScale: CGFloat, fullScreenKey: HotKey?,
         recordKey: HotKey?) {
        self.image = NSImage(cgImage: image, size: frame.size)
        self.windows = windows
        self.pixelScale = pixelScale
        self.fullScreenKey = fullScreenKey
        self.recordKey = recordKey
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setImage(_ image: CGImage, forWindowAt index: Int) {
        windows[index].image = image
        if current.window == index && current.raised { needsDisplay = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private var current: CaptureStep { steps[depth] }

    /// The window drawn on top of the frozen screen, once its own image is in.
    private var raised: Int? {
        guard current.raised, let index = current.window, windows[index].image != nil else { return nil }
        return index
    }

    /// The selection right now: the dragged region, else the chosen window, else
    /// the whole screen.
    private var selection: CGRect {
        if let dragRect { return dragRect }
        if fullScreen { return bounds }
        if let index = current.window { return windows[index].visible }
        return bounds
    }

    // MARK: Picking

    func updateHover() {
        guard let window else { return }
        setHover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    /// Rebuilds the steps for the windows under `point`, unless the user has
    /// scrolled to something and the pointer is still on it.
    private func setHover(at point: CGPoint) {
        // The whole screen stays selected until the user scrolls or presses a key.
        if fullScreen { return }
        if depth > 0 {
            if let index = current.window, windows[index].visible.contains(point) { return }
        }
        let newSteps = CaptureGeometry.steps(at: point, in: windows)
        if newSteps != steps || depth != 0 {
            steps = newSteps
            depth = 0
            needsDisplay = true
        }
    }

    /// Positive goes further back.
    private func step(by delta: Int) {
        // Out of full screen, back to the window that was chosen.
        if fullScreen {
            fullScreen = false
            needsDisplay = true
            return
        }
        let newDepth = min(max(depth + delta, 0), steps.count - 1)
        guard newDepth != depth else { return }
        depth = newDepth
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard dragStart == nil else { return }
        // Scrolling "down" (as the user has scrolling set up) goes further back.
        if event.hasPreciseScrollingDeltas {
            // Trackpad or Magic Mouse: add up the movement, skip the coasting after a swipe.
            if !event.momentumPhase.isEmpty { return }
            if event.phase == .began { scrollAccumulator = 0 }
            scrollAccumulator += event.scrollingDeltaY
            while abs(scrollAccumulator) >= Self.scrollStep {
                let direction: CGFloat = scrollAccumulator > 0 ? 1 : -1
                step(by: direction < 0 ? 1 : -1)
                scrollAccumulator -= direction * Self.scrollStep
            }
        } else if event.scrollingDeltaY != 0 {
            // A wheel: one notch, one step.
            step(by: event.scrollingDeltaY < 0 ? 1 : -1)
        }
    }

    // MARK: Mouse and keys

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()
        guard dragStart == nil else { return }
        setHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        dragRect = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let point = clamp(convert(event.locationInWindow, from: nil))
        if dragRect == nil,
           abs(point.x - start.x) < Self.dragThreshold, abs(point.y - start.y) < Self.dragThreshold {
            return
        }
        dragRect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                          width: abs(point.x - start.x), height: abs(point.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil }
        if let region = dragRect {
            dragRect = nil
            // A drag that collapsed back to a sliver: back to picking.
            guard region.width >= 2, region.height >= 2 else {
                record = false
                needsDisplay = true
                return
            }
            onFinish?(.region(region, raised: raised))
        } else {
            takeSelection()
        }
    }

    /// Captures what's selected: the whole screen, the chosen window, or (with
    /// no window under the pointer) the whole screen.
    private func takeSelection() {
        if fullScreen {
            onFinish?(.region(bounds, raised: raised))
        } else if let index = current.window {
            onFinish?(.window(index))
        } else {
            onFinish?(.region(bounds, raised: nil))
        }
    }

    override func keyDown(with event: NSEvent) {
        if let recordKey, recordKey.matches(event) {
            record = true
            if dragStart == nil {
                takeSelection()
            } else {
                // Mid-drag: recording starts when the mouse is released.
                needsDisplay = true
            }
            return
        }
        guard dragStart == nil else { return }
        if let fullScreenKey, fullScreenKey.matches(event) {
            if fullScreen {
                takeSelection()
            } else {
                fullScreen = true
                needsDisplay = true
            }
            return
        }
        switch event.keyCode {
        case 53: onFinish?(nil)                                                  // Esc
        case 36, 76: takeSelection()                                             // Return, Enter
        case 48: step(by: event.modifierFlags.contains(.shift) ? -1 : 1)         // Tab, ⇧Tab
        case 125: step(by: 1)                                                    // ↓
        case 126: step(by: -1)                                                   // ↑
        default: super.keyDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onFinish?(nil)
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)

        if let raised, let windowImage = windows[raised].image {
            NSImage(cgImage: windowImage, size: windows[raised].frame.size)
                .draw(in: windows[raised].frame, from: .zero, operation: .sourceOver, fraction: 1,
                      respectFlipped: true, hints: nil)
        }

        let selection = self.selection
        let dim = NSBezierPath(rect: bounds)
        dim.append(NSBezierPath(rect: selection))
        dim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.35).setFill()
        dim.fill()

        let border = NSBezierPath(rect: selection.insetBy(dx: 1, dy: 1))
        border.lineWidth = 2
        (record ? NSColor.systemRed : NSColor.controlAccentColor).setStroke()
        border.stroke()

        drawSizeLabel(for: selection)
    }

    private func drawSizeLabel(for selection: CGRect) {
        // A picked window is saved whole, even the part off the screen.
        var size = selection.size
        let picking = dragRect == nil && !fullScreen
        if picking, let index = current.window, windows[index].image != nil { size = windows[index].frame.size }
        var text = "\(Int((size.width * pixelScale).rounded())) × \(Int((size.height * pixelScale).rounded()))"
        if picking, let index = current.window { text = "\(windows[index].app)   " + text }
        if fullScreen && dragRect == nil {
            text += "   Full screen: click or ↩ to take it"
            if let recordKey { text += ", \(recordKey.display) to record a GIF" }
        } else if record && dragRect != nil {
            text += "   Release to record a GIF"
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let textSize = string.size()
        let padding = CGSize(width: 8, height: 4)
        let boxSize = CGSize(width: textSize.width + padding.width * 2, height: textSize.height + padding.height * 2)

        // Centered above the selection, or just inside its top edge when there's
        // no room above; never under the camera notch.
        let top = bounds.minY + (window?.screen?.safeAreaInsets.top ?? 0) + 6
        var origin = CGPoint(x: selection.midX - boxSize.width / 2, y: selection.minY - boxSize.height - 6)
        if origin.y < top { origin.y = max(selection.minY + 6, top) }
        origin.x = min(max(origin.x, bounds.minX + 6), bounds.maxX - boxSize.width - 6)
        origin.y = min(origin.y, bounds.maxY - boxSize.height - 6)

        let box = CGRect(origin: origin, size: boxSize)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        string.draw(at: CGPoint(x: box.minX + padding.width, y: box.minY + padding.height))
    }
}
