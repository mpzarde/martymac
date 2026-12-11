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

    var dimensions: String? {
        guard let pixelWidth, let pixelHeight else { return nil }
        return "\(pixelWidth) × \(pixelHeight)"
    }
}
