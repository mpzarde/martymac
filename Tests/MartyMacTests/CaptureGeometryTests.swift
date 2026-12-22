import AppKit
import Testing
@testable import MartyMac

private func window(_ id: CGWindowID, _ app: String, _ frame: CGRect) -> PickableWindow {
    PickableWindow(id: id, app: app, frame: frame, visible: frame)
}

/// Finder in front, partly covering Teams (front to back, as CGWindowList lists them).
private let finder = window(1, "Finder", CGRect(x: 100, y: 0, width: 400, height: 300))
private let teams = window(2, "Microsoft Teams", CGRect(x: 0, y: 100, width: 600, height: 400))
private let editor = window(3, "Editor", CGRect(x: 0, y: 0, width: 800, height: 600))

@Suite("Scroll steps under the pointer")
struct StepTests {
    @Test func frontWindowThenTheOneBehindIt() {
        let steps = CaptureGeometry.steps(at: CGPoint(x: 150, y: 150), in: [finder, teams])
        #expect(steps == [CaptureStep(window: 0, raised: false), CaptureStep(window: 1, raised: true)])
    }

    @Test func coveredFrontWindowCanBeBroughtForward() {
        // The pointer is on the visible part of Teams; Finder covers another part of it.
        let steps = CaptureGeometry.steps(at: CGPoint(x: 50, y: 450), in: [finder, teams])
        #expect(steps == [CaptureStep(window: 1, raised: false), CaptureStep(window: 1, raised: true)])
    }

    @Test func uncoveredWindowAloneHasOneStep() {
        let steps = CaptureGeometry.steps(at: CGPoint(x: 450, y: 50), in: [finder, teams])
        #expect(steps == [CaptureStep(window: 0, raised: false)])
    }

    @Test func windowsBehindFollowFrontToBack() {
        let steps = CaptureGeometry.steps(at: CGPoint(x: 150, y: 150), in: [finder, teams, editor])
        #expect(steps.map(\.window) == [0, 1, 2])
        #expect(steps.map(\.raised) == [false, true, true])
    }

    @Test func noWholeScreenStepAfterTheLastWindow() {
        let steps = CaptureGeometry.steps(at: CGPoint(x: 150, y: 150), in: [finder, teams, editor])
        #expect(steps.allSatisfy { $0.window != nil })
    }

    @Test func desktopMeansWholeScreen() {
        let steps = CaptureGeometry.steps(at: CGPoint(x: 900, y: 900), in: [finder, teams])
        #expect(steps == [CaptureStep(window: nil, raised: false)])
    }

    @Test func noWindowsAtAll() {
        #expect(CaptureGeometry.steps(at: .zero, in: []) == [CaptureStep(window: nil, raised: false)])
    }
}

@Suite("Points to pixels and labels")
struct GeometryTests {
    @Test func pixelRectAtRetina() {
        let rect = CaptureGeometry.pixelRect(CGRect(x: 1, y: 2, width: 3, height: 4), scale: 2)
        #expect(rect == CGRect(x: 2, y: 4, width: 6, height: 8))
    }

    @Test func pixelRectAtOneX() {
        let rect = CaptureGeometry.pixelRect(CGRect(x: 10, y: 20, width: 30, height: 40), scale: 1)
        #expect(rect == CGRect(x: 10, y: 20, width: 30, height: 40))
    }

    @Test func pixelRectRoundsOutwardToWholePixels() {
        let rect = CaptureGeometry.pixelRect(CGRect(x: 0.5, y: 0.5, width: 1, height: 1), scale: 1)
        #expect(rect == CGRect(x: 0, y: 0, width: 2, height: 2))
    }

    @Test func regionCoveringTheDisplayIsScreen() {
        let display = CGSize(width: 1512, height: 982)
        #expect(CaptureGeometry.regionLabel(CGRect(origin: .zero, size: display), displaySize: display) == "Screen")
        #expect(CaptureGeometry.regionLabel(CGRect(x: 0, y: 0, width: 1511, height: 982), displaySize: display) == "Region")
        #expect(CaptureGeometry.regionLabel(CGRect(x: 10, y: 10, width: 100, height: 100), displaySize: display) == "Region")
    }
}

@Suite("Which windows can be picked")
struct PickableWindowTests {
    private static let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
    private static let display = CGRect(x: 0, y: 0, width: 1000, height: 800)

    private static func info(id: Int, pid: Int = 1, layer: Int = 0, alpha: Double = 1,
                             name: String? = "App", bounds: CGRect) -> [String: Any] {
        var info: [String: Any] = [
            kCGWindowNumber as String: NSNumber(value: id),
            kCGWindowOwnerPID as String: NSNumber(value: pid),
            kCGWindowLayer as String: NSNumber(value: layer),
            kCGWindowAlpha as String: NSNumber(value: alpha),
            kCGWindowBounds as String: bounds.dictionaryRepresentation as NSDictionary,
        ]
        if let name { info[kCGWindowOwnerName as String] = name }
        return info
    }

    private func pick(_ list: [[String: Any]], display: CGRect = Self.display) -> [PickableWindow] {
        CaptureGeometry.pickableWindows(from: list, displayBounds: display)
    }

    @Test func keepsOrdinaryWindowsInOrder() {
        let windows = pick([
            Self.info(id: 1, name: "Finder", bounds: CGRect(x: 10, y: 10, width: 300, height: 200)),
            Self.info(id: 2, name: "Microsoft Teams", bounds: CGRect(x: 50, y: 50, width: 300, height: 200)),
        ])
        #expect(windows.map(\.id) == [1, 2])
        #expect(windows.map(\.app) == ["Finder", "Microsoft Teams"])
    }

    @Test func keepsMartyMacsOwnWindows() {
        let bounds = CGRect(x: 10, y: 10, width: 300, height: 200)
        let windows = pick([
            Self.info(id: 1, name: "Finder", bounds: bounds),
            Self.info(id: 2, pid: Self.ownPID, name: "MartyMac", bounds: bounds), // Settings or an editor
            Self.info(id: 3, name: "Microsoft Teams", bounds: bounds),
        ])
        #expect(windows.map(\.id) == [1, 2, 3])
        #expect(windows.map(\.app) == ["Finder", "MartyMac", "Microsoft Teams"])
    }

    @Test func skipsMenusPanelsInvisibleAndTinyOnes() {
        let bounds = CGRect(x: 10, y: 10, width: 300, height: 200)
        let ownPanel = { (id: Int, level: NSWindow.Level) in
            Self.info(id: id, pid: Self.ownPID, layer: level.rawValue, bounds: bounds)
        }
        let windows = pick([
            Self.info(id: 1, layer: 25, bounds: bounds),                       // menu bar, Dock…
            ownPanel(2, .floating),                                            // thumbnail, history
            ownPanel(3, .statusBar),                                           // recording outline, countdown, bar
            ownPanel(4, .screenSaver),                                         // capture overlay
            Self.info(id: 5, alpha: 0, bounds: bounds),                        // invisible
            Self.info(id: 6, bounds: CGRect(x: 10, y: 10, width: 10, height: 300)), // too small
            Self.info(id: 7, bounds: CGRect(x: 2000, y: 10, width: 300, height: 200)), // other display
            Self.info(id: 8, pid: Self.ownPID, bounds: bounds),                // Settings or an editor
            Self.info(id: 9, bounds: bounds),
        ])
        #expect(windows.map(\.id) == [8, 9])
    }

    @Test func clipsToTheDisplayButKeepsTheFullFrame() {
        let windows = pick([Self.info(id: 1, bounds: CGRect(x: 900, y: 700, width: 300, height: 200))])
        #expect(windows.first?.frame == CGRect(x: 900, y: 700, width: 300, height: 200))
        #expect(windows.first?.visible == CGRect(x: 900, y: 700, width: 100, height: 100))
    }

    @Test func secondDisplayUsesItsOwnCoordinates() {
        let second = CGRect(x: 1000, y: -200, width: 1920, height: 1080)
        let windows = pick([Self.info(id: 1, bounds: CGRect(x: 1100, y: -100, width: 400, height: 300))],
                           display: second)
        #expect(windows.first?.frame == CGRect(x: 100, y: 100, width: 400, height: 300))
    }

    @Test func missingAppNameFallsBack() {
        let windows = pick([Self.info(id: 1, name: nil, bounds: CGRect(x: 0, y: 0, width: 100, height: 100))])
        #expect(windows.first?.app == "Window")
    }
}

@Suite("Cropping and raising windows")
@MainActor
struct CaptureImageTests {
    @Test func cropAtRetinaKeepsPointSize() throws {
        let screen = TestImages.solid(.red, width: 40, height: 20)   // 20 × 10 points at 2×
        let result = try #require(FrozenCapture.crop(screen, to: CGRect(x: 1, y: 1, width: 5, height: 4),
                                                     scale: 2, label: "Region"))
        #expect(result.cgImage.width == 10)
        #expect(result.cgImage.height == 8)
        #expect(result.pointSize == CGSize(width: 5, height: 4))
        #expect(result.label == "Region")
        #expect(!result.pngData.isEmpty)
    }

    @Test func raisedWindowIsDrawnWhereItBelongs() throws {
        let screen = TestImages.solid(.red, width: 20, height: 20)   // 10 × 10 points at 2×
        let windowImage = TestImages.solid(.blue, width: 4, height: 4)
        var window = PickableWindow(id: 1, app: "Teams", frame: CGRect(x: 2, y: 1, width: 2, height: 2),
                                    visible: CGRect(x: 2, y: 1, width: 2, height: 2))
        window.image = windowImage
        let composed = try #require(FrozenCapture.compose(screen, raising: window, scale: 2))

        // The window covers pixels x 4..<8, y 2..<6, counted from the top.
        #expect(TestImages.pixel(composed, x: 5, y: 3) == .blue)
        #expect(TestImages.pixel(composed, x: 4, y: 2) == .blue)
        #expect(TestImages.pixel(composed, x: 7, y: 5) == .blue)
        #expect(TestImages.pixel(composed, x: 3, y: 3) == .red)
        #expect(TestImages.pixel(composed, x: 5, y: 1) == .red)
        // Mirror image of the window's spot if the y-flip were wrong.
        #expect(TestImages.pixel(composed, x: 5, y: 16) == .red)
    }

    @Test func composeNeedsTheWindowImage() {
        let screen = TestImages.solid(.red, width: 20, height: 20)
        let window = PickableWindow(id: 1, app: "Teams", frame: CGRect(x: 0, y: 0, width: 5, height: 5),
                                    visible: CGRect(x: 0, y: 0, width: 5, height: 5))
        #expect(FrozenCapture.compose(screen, raising: window, scale: 2) == nil)
    }
}
