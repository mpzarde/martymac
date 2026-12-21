import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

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

    /// Puts a GIF on the pasteboard as a file, the way Finder copies one: most
    /// apps (Slack, Messages, Mail, browsers) only keep a pasted GIF animated when
    /// it comes as a file. The GIF data goes along for apps that take image data.
    /// The file is a copy named `name`.gif, since apps show or upload it by name.
    static func writeGIFToPasteboard(_ url: URL, name: String) {
        // Only the latest copy is needed: whatever was on the pasteboard before is gone.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MartyMac Pasteboard", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent(name).appendingPathExtension("gif")
        let fileURL = (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : url

        let item = NSPasteboardItem()
        item.setString(fileURL.absoluteString, forType: .fileURL)
        if let data = try? Data(contentsOf: url) {
            item.setData(data, forType: NSPasteboard.PasteboardType(UTType.gif.identifier))
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    /// "Screenshot 2026-12-11 at 14.03.22", like macOS names screenshots.
    static func fileName(kind: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(kind) \(formatter.string(from: date))"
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
