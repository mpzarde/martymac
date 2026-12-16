import AppKit

struct CaptureResult {
    let cgImage: CGImage
    let pointSize: CGSize
    let pngData: Data
    /// What was captured, for the history: the window's app, "Screen" or "Region".
    var label: String
}

/// The one capture action: hover picks a window, dragging picks a region, on a
/// frozen image of the screen under the pointer (see FrozenCapture).
final class ScreenCapture {
    private var isRunning = false

    @MainActor
    func run() async -> CaptureResult? {
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }

        // Without Screen Recording, captures only show the wallpaper.
        guard Permissions.shared.ensure(.screenRecording) else { return nil }

        do {
            let result = try await FrozenCapture.run()
            Log.info("capture: \(result == nil ? "cancelled" : "done")")
            return result
        } catch {
            // Almost always Screen Recording not being in effect for MartyMac.
            Log.info("capture failed: \(error)")
            Permissions.shared.explainFailure(.screenRecording)
            return nil
        }
    }
}
