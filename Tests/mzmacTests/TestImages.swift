import CoreGraphics
import Foundation

/// Small solid-color bitmaps and pixel reads for image tests.
enum TestImages {
    struct RGBA: Equatable {
        var r, g, b, a: UInt8
        static let red = RGBA(r: 255, g: 0, b: 0, a: 255)
        static let blue = RGBA(r: 0, g: 0, b: 255, a: 255)
    }

    static func solid(_ color: RGBA, width: Int, height: Int) -> CGImage {
        let context = makeContext(width: width, height: height)
        context.setFillColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255,
                             blue: CGFloat(color.b) / 255, alpha: CGFloat(color.a) / 255)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// The pixel at (x, y), counted from the top-left like the app's coordinates.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> RGBA {
        let context = makeContext(width: image.width, height: image.height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        // A bitmap context's first row in memory is the top of the image.
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let offset = y * context.bytesPerRow + x * 4
        return RGBA(r: bytes[offset], g: bytes[offset + 1], b: bytes[offset + 2], a: bytes[offset + 3])
    }

    private static func makeContext(width: Int, height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
}
