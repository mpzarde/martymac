import AppKit
import CoreMedia
import ScreenCaptureKit

/// What to record, as picked in the capture overlay.
struct RecordingTarget {
    let filter: SCContentFilter
    /// The part of the display to record, in its top-left points; nil for a window.
    let sourceRect: CGRect?
    /// The size recorded, in points.
    let pointSize: CGSize
    /// For the history: the window's app, "Screen" or "Region".
    let label: String
    /// Where it is on screen, in AppKit screen coordinates, for the indicator.
    let screenFrame: CGRect
}

/// Records a window or part of a display into a GIF with ScreenCaptureKit.
/// Frames come only when something on screen changes, at most `framesPerSecond`.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let framesPerSecond = 15
    /// GIFs have no notion of Retina: recordings are made at one pixel per point,
    /// shrunk further if the long side would be bigger than this.
    static let maxPixelSide = 1280

    /// The GIF's size in pixels for something `pointSize` big.
    static func outputSize(for pointSize: CGSize) -> (width: Int, height: Int) {
        let longSide = max(pointSize.width, pointSize.height, 1)
        let scale = min(1, CGFloat(maxPixelSide) / longSide)
        return (max(2, Int((pointSize.width * scale).rounded())), max(2, Int((pointSize.height * scale).rounded())))
    }

    struct Recording {
        let url: URL
        let width: Int
        let height: Int
    }

    /// Called on the main queue if the stream stops by itself (e.g. the window closed).
    var onStop: ((Error?) -> Void)?

    private let queue = DispatchQueue(label: "MartyMac.recorder", qos: .userInitiated)
    private var stream: SCStream?
    // Used only on `queue`.
    private var writer: GIFWriter?
    private var failure: Error?
    private let url: URL

    init(url: URL) {
        self.url = url
    }

    func start(_ target: RecordingTarget) async throws {
        let size = Self.outputSize(for: target.pointSize)
        writer = try GIFWriter(url: url, width: size.width, height: size.height)

        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        if let rect = target.sourceRect { config.sourceRect = rect }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = true
        config.queueDepth = 5
        config.ignoreShadowsSingleWindow = true

        let stream = SCStream(filter: target.filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    /// Stops and finishes the GIF. Nil if nothing usable was recorded.
    func finish() async -> Recording? {
        let end = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        await stopStream()
        return queue.sync {
            guard let writer else { return nil }
            self.writer = nil
            do {
                if let failure { throw failure }
                try writer.finish(at: end)
                Log.info("recording: \(writer.frameCount) frames, \(writer.width)×\(writer.height)")
                return Recording(url: url, width: writer.width, height: writer.height)
            } catch {
                Log.info("recording failed: \(error)")
                try? FileManager.default.removeItem(at: url)
                return nil
            }
        }
    }

    /// Stops and throws the recording away.
    func discard() async {
        await stopStream()
        queue.sync {
            writer?.abandon()
            writer = nil
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func stopStream() async {
        guard let stream else { return }
        self.stream = nil
        try? await stream.stopCapture()
    }

    // MARK: SCStreamOutput, on `queue`

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, failure == nil, let writer, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: rawStatus) == .complete,
              let pixelBuffer = sampleBuffer.imageBuffer,
              let frame = Self.frame(from: pixelBuffer, width: writer.width, height: writer.height)
        else { return }
        do {
            try writer.add(frame, at: sampleBuffer.presentationTimeStamp.seconds)
        } catch {
            failure = error
        }
    }

    /// Copies the pixels out, so the stream can reuse its buffer.
    private static func frame(from buffer: CVPixelBuffer, width: Int, height: Int) -> GIFFrame? {
        guard CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = [UInt32](unsafeUninitializedCapacity: width * height) { out, count in
            let destination = UnsafeMutableRawPointer(out.baseAddress!)
            for row in 0..<height {
                destination.advanced(by: row * width * 4)
                    .copyMemory(from: base.advanced(by: row * bytesPerRow), byteCount: width * 4)
            }
            count = width * height
        }
        return GIFFrame(width: width, height: height, pixels: pixels)
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Log.info("recording stream stopped: \(error)")
        DispatchQueue.main.async { [weak self] in self?.onStop?(error) }
    }
}
