import AppKit
import CryptoKit
import ImageIO

enum ImageUtil {
    /// PNG data that remembers the point size (DPI), so Retina images paste at the right size.
    static func pngData(_ image: CGImage, pointSize: CGSize) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = pointSize
        return rep.representation(using: .png, properties: [:])
    }

    /// Writes PNG (and a TIFF copy, which some apps prefer) to the general pasteboard.
    static func writeToPasteboard(pngData: Data) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)
        if let rep = NSBitmapImageRep(data: pngData), let tiff = rep.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    static func load(_ url: URL) -> (image: CGImage, pointSize: CGSize)? {
        guard let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data),
              let image = rep.cgImage else { return nil }
        return (image, rep.size)
    }

    static func thumbnail(_ url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Small in-memory cache of downscaled images for the history panel.
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.countLimit = 300
    }

    func image(for item: ClipItem, url: URL, maxPixelSize: Int) -> CGImage? {
        let key = "\(item.id.uuidString)-\(maxPixelSize)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = ImageUtil.thumbnail(url, maxPixelSize: maxPixelSize) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func remove(_ id: UUID) {
        for size in [ThumbnailCache.stripSize, ThumbnailCache.previewSize] {
            cache.removeObject(forKey: "\(id.uuidString)-\(size)" as NSString)
        }
    }

    func removeAll() { cache.removeAllObjects() }

    static let stripSize = 320
    static let previewSize = 2000
}
