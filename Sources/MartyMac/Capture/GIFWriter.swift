import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One frame of a recording: 32-bit pixels, rows top to bottom, bytes in
/// B, G, R, X order (a little-endian 0xXXRRGGBB per pixel), as ScreenCaptureKit
/// delivers them.
struct GIFFrame {
    let width: Int
    let height: Int
    var pixels: [UInt32]
}

/// Writes an animated GIF a frame at a time.
///
/// ImageIO's own multi-frame GIF writer keeps every frame until the end and then
/// needs about 12 MB per large frame, gigabytes for a 30-second recording. Here
/// ImageIO only encodes one frame at a time (choosing its 256 colors and
/// compressing it, as a one-frame GIF), and this splices those frames into one
/// file as they arrive. A frame after the first holds only the rectangle that
/// changed, drawn over the frames before it, which also keeps files small: most
/// of the screen is still in a typical recording.
final class GIFWriter {
    enum Failure: Error, Equatable {
        case cannotCreate
        case wrongSize
        case encode
        case malformed
        case noFrames
    }

    let width: Int
    let height: Int
    private let handle: FileHandle
    private var previous: [UInt32]?
    /// The newest frame, encoded but not written: its delay is only known once the
    /// next changed frame (or the end) comes.
    private var pending: (block: EncodedFrame, x: Int, y: Int, time: TimeInterval)?
    private var startTime: TimeInterval?
    /// Total of the delays written so far, in hundredths of a second (GIF's unit).
    private var writtenCentiseconds = 0
    private(set) var frameCount = 0

    /// Browsers and most apps play delays under 2 hundredths as 10.
    static let minimumDelay = 2

    init(url: URL, width: Int, height: Int) throws {
        guard width > 0, height > 0, width <= 0xFFFF, height <= 0xFFFF,
              FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else { throw Failure.cannotCreate }
        self.width = width
        self.height = height
        self.handle = handle

        var header = Data("GIF89a".utf8)
        header.appendUInt16(width)
        header.appendUInt16(height)
        header.append(contentsOf: [0x70, 0, 0]) // no global color table: each frame brings its own
        // Loop forever.
        header.append(contentsOf: [0x21, 0xFF, 0x0B])
        header.append(Data("NETSCAPE2.0".utf8))
        header.append(contentsOf: [0x03, 0x01, 0x00, 0x00, 0x00])
        try handle.write(contentsOf: header)
    }

    /// Adds a frame shown from `time` (seconds, any origin) until the next one.
    /// A frame identical to the last is dropped: the last one just stays longer.
    func add(_ frame: GIFFrame, at time: TimeInterval) throws {
        guard frame.width == width, frame.height == height, frame.pixels.count == width * height else {
            throw Failure.wrongSize
        }
        let rect: PixelRect
        if let previous {
            guard let changed = Self.changedRect(from: previous, to: frame.pixels, width: width, height: height)
            else { return }
            rect = changed
        } else {
            rect = PixelRect(x: 0, y: 0, width: width, height: height)
        }
        let block = try Self.encode(frame, rect: rect)
        try flushPending(until: time)
        if startTime == nil { startTime = time }
        pending = (block, rect.x, rect.y, time)
        previous = frame.pixels
    }

    /// Writes the last frame, shown until `time`, and closes the file.
    func finish(at time: TimeInterval) throws {
        defer { try? handle.close() }
        guard pending != nil else { throw Failure.noFrames }
        try flushPending(until: time)
        try handle.write(contentsOf: Data([0x3B]))
    }

    /// Closes the file without finishing it (for a discarded recording).
    func abandon() {
        try? handle.close()
    }

    private func flushPending(until time: TimeInterval) throws {
        guard let pending, let startTime else { return }
        // Delays from the running total, so rounding doesn't add up over many frames.
        let end = Int(((time - startTime) * 100).rounded())
        let delay = min(max(end - writtenCentiseconds, Self.minimumDelay), 0xFFFF)
        writtenCentiseconds += delay

        var data = Data()
        // Graphic control extension: keep what's drawn (disposal 1), the delay, transparency.
        let transparent = pending.block.transparentIndex
        data.append(contentsOf: [0x21, 0xF9, 0x04, (1 << 2) | (transparent == nil ? 0 : 1)])
        data.appendUInt16(delay)
        data.append(contentsOf: [transparent ?? 0, 0x00])
        // Image descriptor with a local color table.
        data.append(0x2C)
        data.appendUInt16(pending.x)
        data.appendUInt16(pending.y)
        data.appendUInt16(pending.block.width)
        data.appendUInt16(pending.block.height)
        data.append(0x80 | (pending.block.interlaced ? 0x40 : 0) | pending.block.tableSizeBits)
        data.append(pending.block.colorTable)
        data.append(pending.block.imageData)
        try handle.write(contentsOf: data)
        frameCount += 1
        self.pending = nil
    }

    // MARK: Changed area

    struct PixelRect: Equatable {
        var x, y, width, height: Int
    }

    /// The smallest rectangle holding every pixel that differs, or nil if none does.
    static func changedRect(from old: [UInt32], to new: [UInt32], width: Int, height: Int) -> PixelRect? {
        old.withUnsafeBufferPointer { a in
            new.withUnsafeBufferPointer { b in
                func rowDiffers(_ y: Int) -> Bool {
                    memcmp(a.baseAddress! + y * width, b.baseAddress! + y * width, width * 4) != 0
                }
                guard let top = (0..<height).first(where: rowDiffers),
                      let bottom = (top..<height).reversed().first(where: rowDiffers) else { return nil }
                var left = width, right = -1
                for y in top...bottom {
                    let row = y * width
                    var x = 0
                    while x < left, a[row + x] == b[row + x] { x += 1 }
                    if x < left { left = x }
                    x = width - 1
                    while x > right, a[row + x] == b[row + x] { x -= 1 }
                    if x > right { right = x }
                }
                guard right >= left else { return nil }
                return PixelRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
            }
        }
    }

    // MARK: One frame through ImageIO

    /// What a one-frame GIF from ImageIO holds for its image.
    struct EncodedFrame {
        var width: Int
        var height: Int
        var colorTable: Data
        /// Size field of the table: it has 2^(bits + 1) colors.
        var tableSizeBits: UInt8
        var interlaced: Bool
        var transparentIndex: UInt8?
        /// LZW minimum code size, the data sub-blocks and their terminator.
        var imageData: Data
    }

    private static func encode(_ frame: GIFFrame, rect: PixelRect) throws -> EncodedFrame {
        var bytes = Data(count: rect.width * rect.height * 4)
        bytes.withUnsafeMutableBytes { out in
            frame.pixels.withUnsafeBytes { source in
                for row in 0..<rect.height {
                    let from = ((rect.y + row) * frame.width + rect.x) * 4
                    out.baseAddress!.advanced(by: row * rect.width * 4)
                        .copyMemory(from: source.baseAddress!.advanced(by: from), byteCount: rect.width * 4)
                }
            }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: bytes as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: rect.width, height: rect.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: rect.width * 4, space: space, bitmapInfo: info, provider: provider,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Failure.encode }
        let gif = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(gif, UTType.gif.identifier as CFString, 1, nil)
        else { throw Failure.encode }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encode }
        return try parseSingleFrame(gif as Data)
    }

    /// Reads the first image of a GIF: its color table (local, or the global one)
    /// and its compressed data, ready to go into another file.
    static func parseSingleFrame(_ data: Data) throws -> EncodedFrame {
        let bytes = [UInt8](data)
        var i = 0
        func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, i + count <= bytes.count else { throw Failure.malformed }
            defer { i += count }
            return bytes[i..<(i + count)]
        }
        func byte() throws -> UInt8 { try take(1).first! }
        func uint16() throws -> Int {
            let pair = try take(2)
            return Int(pair[pair.startIndex]) | Int(pair[pair.startIndex + 1]) << 8
        }
        func skipSubBlocks() throws {
            while true {
                let size = try byte()
                if size == 0 { return }
                _ = try take(Int(size))
            }
        }

        guard try take(6).starts(with: "GIF8".utf8) else { throw Failure.malformed }
        _ = try take(4) // logical screen size
        let screenPacked = try byte()
        _ = try take(2)
        var globalTable: (Data, UInt8)?
        if screenPacked & 0x80 != 0 {
            let bits = screenPacked & 0x07
            globalTable = (Data(try take(3 << (Int(bits) + 1))), bits)
        }

        var transparentIndex: UInt8?
        while true {
            switch try byte() {
            case 0x21:
                let label = try byte()
                if label == 0xF9 {
                    let size = try byte()
                    let block = try take(Int(size))
                    if size >= 4, block[block.startIndex] & 0x01 != 0 {
                        transparentIndex = block[block.startIndex + 3]
                    }
                }
                try skipSubBlocks()
            case 0x2C:
                _ = try take(4) // position
                let width = try uint16(), height = try uint16()
                let packed = try byte()
                let table: (Data, UInt8)
                if packed & 0x80 != 0 {
                    let bits = packed & 0x07
                    table = (Data(try take(3 << (Int(bits) + 1))), bits)
                } else if let globalTable {
                    table = globalTable
                } else {
                    throw Failure.malformed
                }
                let start = i
                _ = try byte() // LZW minimum code size
                try skipSubBlocks()
                return EncodedFrame(width: width, height: height, colorTable: table.0, tableSizeBits: table.1,
                                    interlaced: packed & 0x40 != 0, transparentIndex: transparentIndex,
                                    imageData: Data(bytes[start..<i]))
            default:
                throw Failure.malformed
            }
        }
    }
}

private extension Data {
    mutating func appendUInt16(_ value: Int) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }
}
