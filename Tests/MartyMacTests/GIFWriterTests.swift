import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import MartyMac

private let red: UInt32 = 0xFFFF_0000
private let blue: UInt32 = 0xFF00_00FF

private func frame(_ width: Int, _ height: Int, _ color: UInt32,
                   square: (x: Int, y: Int, size: Int, color: UInt32)? = nil) -> GIFFrame {
    var pixels = [UInt32](repeating: color, count: width * height)
    if let square {
        for y in square.y..<(square.y + square.size) {
            for x in square.x..<(square.x + square.size) { pixels[y * width + x] = square.color }
        }
    }
    return GIFFrame(width: width, height: height, pixels: pixels)
}

@Suite("GIF writer")
struct GIFWriterTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("MartyMacTests-\(UUID().uuidString).gif")

    @Test func findsTheChangedRectangle() {
        let old = frame(10, 8, red).pixels
        #expect(GIFWriter.changedRect(from: old, to: old, width: 10, height: 8) == nil)
        let new = frame(10, 8, red, square: (x: 3, y: 2, size: 4, color: blue)).pixels
        #expect(GIFWriter.changedRect(from: old, to: new, width: 10, height: 8)
                == GIFWriter.PixelRect(x: 3, y: 2, width: 4, height: 4))
        var corners = old
        corners[0] = blue
        corners[79] = blue
        #expect(GIFWriter.changedRect(from: old, to: corners, width: 10, height: 8)
                == GIFWriter.PixelRect(x: 0, y: 0, width: 10, height: 8))
    }

    @Test func writesAnAnimationThatPlaysBack() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try GIFWriter(url: url, width: 40, height: 30)
        try writer.add(frame(40, 30, red), at: 100.0)
        try writer.add(frame(40, 30, red, square: (x: 10, y: 5, size: 8, color: blue)), at: 100.5)
        // Nothing changed: the frame before just stays longer.
        try writer.add(frame(40, 30, red, square: (x: 10, y: 5, size: 8, color: blue)), at: 100.8)
        try writer.add(frame(40, 30, red), at: 101.25)
        try writer.finish(at: 102.0)
        #expect(writer.frameCount == 3)

        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 3)
        let delays = (0..<3).map { index -> Double in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? -1
        }
        #expect(delays == [0.5, 0.75, 0.75])

        // Each frame as shown: later frames are only the changed part, drawn over the earlier ones.
        let second = try #require(CGImageSourceCreateImageAtIndex(source, 1, nil))
        #expect(second.width == 40 && second.height == 30)
        #expect(TestImages.pixel(second, x: 12, y: 7) == .blue)
        #expect(TestImages.pixel(second, x: 2, y: 2) == .red)
        #expect(TestImages.pixel(second, x: 39, y: 29) == .red)
        let third = try #require(CGImageSourceCreateImageAtIndex(source, 2, nil))
        #expect(TestImages.pixel(third, x: 12, y: 7) == .red)
    }

    @Test func recordingsAreOnePixelPerPointUpToALimit() {
        #expect(ScreenRecorder.outputSize(for: CGSize(width: 640, height: 400)) == (640, 400))
        #expect(ScreenRecorder.outputSize(for: CGSize(width: 2560, height: 1440)) == (1280, 720))
        #expect(ScreenRecorder.outputSize(for: CGSize(width: 900, height: 1800)) == (640, 1280))
    }

    @Test func refusesFramesOfAnotherSize() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try GIFWriter(url: url, width: 40, height: 30)
        #expect(throws: GIFWriter.Failure.wrongSize) { try writer.add(frame(20, 30, red), at: 0) }
        writer.abandon()
    }

    @Test func aRecordingNeedsAFrame() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try GIFWriter(url: url, width: 40, height: 30)
        #expect(throws: GIFWriter.Failure.noFrames) { try writer.finish(at: 1) }
    }
}
