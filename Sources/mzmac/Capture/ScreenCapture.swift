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
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            return nil
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mzmac-\(UUID().uuidString).png")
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
                NSLog("mzmac: screencapture failed to start: \(error)")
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
}
