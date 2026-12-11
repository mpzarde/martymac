import AppKit

/// Clipboard history on disk: ~/Library/Application Support/MartyMac/
///   index.json   item metadata, newest first
///   images/      one PNG per image item
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []

    static let maxItems = 1000

    private let directory: URL
    private let imagesDirectory: URL
    private let indexURL: URL
    private var saveWork: DispatchWorkItem?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("MartyMac", isDirectory: true)
        // One-time move from the folder used before the app was renamed.
        let legacy = support.appendingPathComponent("mzmac", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: directory)
        }
        imagesDirectory = directory.appendingPathComponent("images", isDirectory: true)
        indexURL = directory.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
    }

    func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ClipItem].self, from: data) else { return }
        items = decoded.filter { item in
            guard item.kind == .image else { return true }
            guard let url = imageURL(for: item) else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    // MARK: Adding

    func addText(_ text: String, source: String?) {
        let hash = ImageUtil.sha256(Data(text.utf8))
        if bump(hash: hash) { return }
        let item = ClipItem(id: UUID(), date: Date(), kind: .text, text: text, imageFile: nil,
                            pixelWidth: nil, pixelHeight: nil, hash: hash, source: source)
        insert(item)
    }

    /// Adds PNG or TIFF data. Returns the (new or existing) item.
    @discardableResult
    func addImage(data: Data, source: String?) -> ClipItem? {
        let hash = ImageUtil.sha256(data)
        if bump(hash: hash) { return items.first }
        guard let rep = NSBitmapImageRep(data: data), let cgImage = rep.cgImage,
              let png = ImageUtil.pngData(cgImage, pointSize: rep.size) else { return nil }
        let id = UUID()
        let fileName = "\(id.uuidString).png"
        do {
            try png.write(to: imagesDirectory.appendingPathComponent(fileName), options: .atomic)
        } catch {
            NSLog("MartyMac: could not save image: \(error)")
            return nil
        }
        let item = ClipItem(id: id, date: Date(), kind: .image, text: nil, imageFile: fileName,
                            pixelWidth: cgImage.width, pixelHeight: cgImage.height, hash: hash, source: source)
        insert(item)
        return item
    }

    private func insert(_ item: ClipItem) {
        items.insert(item, at: 0)
        // Over the limit: drop the oldest unpinned items.
        var excess = items.count - Self.maxItems
        while excess > 0, let index = items.lastIndex(where: { !$0.isPinned }) {
            let old = items.remove(at: index)
            deleteFile(for: old)
            ThumbnailCache.shared.remove(old.id)
            excess -= 1
        }
        scheduleSave()
    }

    /// Moves an existing item with this hash to the top. Returns false if none exists.
    private func bump(hash: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.hash == hash }) else { return false }
        var item = items.remove(at: index)
        item.date = Date()
        items.insert(item, at: 0)
        scheduleSave()
        return true
    }

    // MARK: Using

    func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    func copyToPasteboard(_ item: ClipItem) {
        switch item.kind {
        case .text:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(item.text ?? "", forType: .string)
        case .image:
            guard let url = imageURL(for: item), let data = try? Data(contentsOf: url) else { return }
            ImageUtil.writeToPasteboard(pngData: data)
        }
        _ = bump(hash: item.hash)
    }

    func togglePin(_ item: ClipItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].pinned = items[index].isPinned ? nil : true
        scheduleSave()
    }

    // MARK: Removing

    func remove(_ item: ClipItem) {
        deleteFile(for: item)
        items.removeAll { $0.id == item.id }
        ThumbnailCache.shared.remove(item.id)
        scheduleSave()
    }

    /// Deletes every unpinned item.
    func clear() {
        for item in items where !item.isPinned {
            deleteFile(for: item)
            ThumbnailCache.shared.remove(item.id)
        }
        items.removeAll { !$0.isPinned }
        scheduleSave()
    }

    /// Drops unpinned items older than `days` (0 = keep forever).
    func prune(days: Int) {
        guard days > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        let isExpired = { (item: ClipItem) in !item.isPinned && item.date < cutoff }
        let expired = items.filter(isExpired)
        guard !expired.isEmpty else { return }
        for item in expired {
            deleteFile(for: item)
            ThumbnailCache.shared.remove(item.id)
        }
        items.removeAll(where: isExpired)
        scheduleSave()
    }

    private func deleteFile(for item: ClipItem) {
        if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.save() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
