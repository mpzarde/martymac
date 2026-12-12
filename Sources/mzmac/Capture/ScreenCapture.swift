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

        // Without Screen Recording, captures only show the wallpaper.
        guard Permissions.shared.ensure(.screenRecording) else { return nil }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MartyMac-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        // -i interactive; -s region only / -w window only
        process.arguments = mode == .region ? ["-i", "-s", url.path] : ["-i", "-w", url.path]
        let errors = Pipe()
        process.standardError = errors
        Log.info("capture \(mode): starting screencapture")

        let status: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                Log.info("screencapture failed to start: \(error)")
                continuation.resume(returning: -1)
            }
        }

        let stderr = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fileExists = FileManager.default.fileExists(atPath: url.path)
        Log.info("capture \(mode): status \(status), file \(fileExists ? "written" : "missing")"
                 + (stderr.isEmpty ? "" : ", stderr: \(stderr)"))

        // Esc cancels: screencapture exits cleanly without writing the file.
        if status == 0 && !fileExists { return nil }

        guard status == 0,
              let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data),
              let image = rep.cgImage else {
            // The user picked something but no image came back: almost always
            // Screen Recording not being in effect for MartyMac.
            Permissions.shared.explainFailure(.screenRecording)
            return nil
        }
        return CaptureResult(cgImage: image, pointSize: rep.size, pngData: data)
    }
}
