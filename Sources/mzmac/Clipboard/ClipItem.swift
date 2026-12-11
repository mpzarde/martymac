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

    var isPinned: Bool { pinned ?? false }

    /// Case- and diacritic-insensitive match against the text and the source app name.
    func matches(_ query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if let text, text.range(of: query, options: options) != nil { return true }
        if let source, source.range(of: query, options: options) != nil { return true }
        return false
    }

    var dimensions: String? {
        guard let pixelWidth, let pixelHeight else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }
}
