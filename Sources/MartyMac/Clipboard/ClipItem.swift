import Foundation

struct ClipItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case text, image
    }

    let id: UUID
    var date: Date
    let kind: Kind
    let text: String?
    let imageFile: String?
    let pixelWidth: Int?
    let pixelHeight: Int?
    let hash: String
    let source: String?
    /// Pinned items are never aged out or trimmed. Optional so older index files still decode.
    var pinned: Bool?
    /// Made by MartyMac's capture (source is then the app, "Screen" or "Region").
    /// Optional so older index files still decode.
    var captured: Bool?

    var isPinned: Bool { pinned ?? false }

    /// Older screenshots were saved with the source "Screenshot".
    var isCapture: Bool { captured ?? (source == "Screenshot") }

    /// A GIF recording. Still an image item, so the history file stays readable
    /// by versions without GIFs (they show its first frame).
    var isAnimated: Bool { kind == .image && imageFile?.lowercased().hasSuffix(".gif") == true }

    /// What it is, for window titles and the name Save… suggests.
    var kindName: String {
        if isAnimated { return "Recording" }
        return isCapture ? "Screenshot" : "Image"
    }

    /// Case- and diacritic-insensitive match against the text and the source app name.
    func matches(_ query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if let text, text.range(of: query, options: options) != nil { return true }
        if let source, source.range(of: query, options: options) != nil { return true }
        if isAnimated {
            if "Recording".range(of: query, options: options) != nil { return true }
            if "GIF".range(of: query, options: options) != nil { return true }
        } else if isCapture, "Screenshot".range(of: query, options: options) != nil {
            return true
        }
        return false
    }

    var dimensions: String? {
        guard let pixelWidth, let pixelHeight else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    /// "1 character", "1,000 characters"; nil for images.
    var characterCount: String? {
        guard let count = text?.count else { return nil }
        return count == 1 ? "1 character" : "\(count.formatted()) characters"
    }
}
