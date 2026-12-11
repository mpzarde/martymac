import AppKit

enum CaptureMode {
    case region, window
}

struct CaptureResult {
    let cgImage: CGImage
    let pointSize: CGSize
    let pngData: Data
}

/// Interactive capture via macOS's own `screencapture` tool: it already handles
/// region dragging, window picking (with shadow), multiple displays and Retina.
final class ScreenCapture {
    private var isRunning = false

    @MainActor
    func run(_ mode: CaptureMode) async -> CaptureResult? {
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }

        // First use: ask for Screen Recording, otherwise captures only show the wallpaper.
        // macOS only shows its prompt once per app (and a rebuild with a new signature
        // can drop the grant), so after that explain what's needed instead of doing nothing.
        if !CGPreflightScreenCaptureAccess() {
            if !CGRequestScreenCaptureAccess() {
                NSLog("MartyMac: Screen Recording permission missing")
                Self.explainMissingPermission()
            }
            return nil
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MartyMac-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i interactive; -s region only / -w window only
        process.arguments = mode == .region ? ["-i", "-s", url.path] : ["-i", "-w", url.path]

        let status: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                NSLog("MartyMac: screencapture failed to start: \(error)")
                continuation.resume(returning: -1)
            }
        }

        // Esc cancels: screencapture exits without writing the file.
        guard status == 0,
              let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data),
              let image = rep.cgImage else { return nil }
        return CaptureResult(cgImage: image, pointSize: rep.size, pngData: data)
    }

    @MainActor
    private static func explainMissingPermission() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "MartyMac needs Screen Recording permission"
        alert.informativeText = """
            Turn on MartyMac in System Settings > Privacy & Security > Screen & System Audio Recording, \
            then quit and reopen MartyMac. If MartyMac is already listed and on, remove it with − and add it again: \
            after a rebuild macOS treats it as a new app.
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
