import AppKit

struct CaptureResult {
    let cgImage: CGImage
    let pointSize: CGSize
    let pngData: Data
    /// What was captured, for the history: the window's app, "Screen" or "Region".
    var label: String
}

/// The one capture action: hover picks a window, dragging picks a region, on a
/// frozen image of the screen under the pointer (see FrozenCapture). The record
/// key turns it into a GIF recording of what's picked.
final class ScreenCapture {
    private var isRunning = false

    /// A screenshot, or what to record as a GIF; nil if cancelled or it failed.
    @MainActor
    func run() async -> FrozenCapture.Outcome? {
        guard !isRunning else { return nil }
        isRunning = true
        defer { isRunning = false }

        // Without Screen Recording, captures only show the wallpaper.
        guard Permissions.shared.ensure(.screenRecording) else { return nil }

        do {
            let result = try await FrozenCapture.run()
            switch result {
            case nil: Log.info("capture: cancelled")
            case .image: Log.info("capture: done")
            case .recording: Log.info("capture: recording picked")
            }
            return result
        } catch {
            // Almost always Screen Recording not being in effect for MartyMac.
            Log.info("capture failed: \(error)")
            Permissions.shared.explainFailure(.screenRecording)
            return nil
        }
    }
}
