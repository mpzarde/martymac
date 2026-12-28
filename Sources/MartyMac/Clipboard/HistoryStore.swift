import AppKit

/// Clipboard history on disk: ~/Library/Application Support/MartyMac/
///   index.json   item metadata, newest first
///   images/      one PNG (or, for a recording, GIF) per image item
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []

    static let maxItems = 1000

    /// "1 item", "1,000 items", or with the number of search `matches`, "1 of 3 items".
    func countLabel(matches: Int? = nil) -> String {
        let total = items.count == 1 ? "1 item" : "\(items.count.formatted()) items"
        return matches.map { "\($0.formatted()) of \(total)" } ?? total
    }

    private let directory: URL
    private let imagesDirectory: URL
    private let indexURL: URL
    /// Images of deleted items wait here so a delete can be undone; emptied at launch.
    private let deletedDirectory: URL
    private var saveWork: DispatchWorkItem?

    /// `directory` is for tests; the app uses Application Support/MartyMac.
    init(directory custom: URL? = nil) {
        if let custom {
            directory = custom
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            directory = support.appendingPathComponent("MartyMac", isDirectory: true)
            // One-time move from the folder used before the app was renamed.
            let legacy = support.appendingPathComponent("mzmac", isDirectory: true)
            if !FileManager.default.fileExists(atPath: directory.path),
               FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.moveItem(at: legacy, to: directory)
            }
        }
        imagesDirectory = directory.appendingPathComponent("images", isDirectory: true)
        indexURL = directory.appendingPathComponent("index.json")
        deletedDirectory = directory.appendingPathComponent("recently-deleted", isDirectory: true)
        try? FileManager.default.removeItem(at: deletedDirectory)
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: deletedDirectory, withIntermediateDirectories: true)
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
    func addImage(data: Data, source: String?, captured: Bool = false) -> ClipItem? {
        let hash = ImageUtil.sha256(data)
        if bump(hash: hash) { return items.first }
        guard let rep = NSBitmapImageRep(data: data), let cgImage = rep.cgImage,
              let png = ImageUtil.pngData(cgImage, pointSize: rep.size) else { return nil }
        let id = UUID()
        let fileName = "\(id.uuidString).png"
        do {
            try png.write(to: imagesDirectory.appendingPathComponent(fileName), options: .atomic)
        } catch {
            Log.info("could not save image: \(error)")
            return nil
        }
        let item = ClipItem(id: id, date: Date(), kind: .image, text: nil, imageFile: fileName,
                            pixelWidth: cgImage.width, pixelHeight: cgImage.height, hash: hash, source: source,
                            captured: captured ? true : nil)
        insert(item)
        return item
    }

    /// Moves a finished GIF recording into the history. Returns the new item.
    @discardableResult
    func addRecording(at url: URL, width: Int, height: Int, source: String?) -> ClipItem? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let hash = ImageUtil.sha256(data)
        let id = UUID()
        let fileName = "\(id.uuidString).gif"
        do {
            try FileManager.default.moveItem(at: url, to: imagesDirectory.appendingPathComponent(fileName))
        } catch {
            Log.info("could not save recording: \(error)")
            return nil
        }
        let item = ClipItem(id: id, date: Date(), kind: .image, text: nil, imageFile: fileName,
                            pixelWidth: width, pixelHeight: height, hash: hash, source: source, captured: true)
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
            guard let url = imageURL(for: item) else { return }
            if item.isAnimated {
                ImageUtil.writeGIFToPasteboard(url, name: ImageUtil.fileName(kind: item.kindName, date: item.date))
            } else {
                guard let data = try? Data(contentsOf: url) else { return }
                ImageUtil.writeToPasteboard(pngData: data)
            }
        }
        _ = bump(hash: item.hash)
    }

    func togglePin(_ item: ClipItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].pinned = items[index].isPinned ? nil : true
        scheduleSave()
    }

    // MARK: Removing

    /// What `restore` needs to put a deleted item back where it was.
    struct Removal {
        let item: ClipItem
        let index: Int
    }

    /// Deletes an item, keeping its image aside so `restore` can undo it.
    @discardableResult
    func remove(_ item: ClipItem) -> Removal? {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return nil }
        if let url = imageURL(for: item), let file = item.imageFile {
            try? FileManager.default.moveItem(at: url, to: deletedDirectory.appendingPathComponent(file))
        }
        items.remove(at: index)
        ThumbnailCache.shared.remove(item.id)
        scheduleSave()
        return Removal(item: item, index: index)
    }

    /// Undoes `remove`. Returns false if the item can't come back (e.g. it was
    /// copied again in the meantime, so it's already in the history).
    @discardableResult
    func restore(_ removal: Removal) -> Bool {
        let item = removal.item
        guard !items.contains(where: { $0.hash == item.hash }) else { return false }
        if let url = imageURL(for: item), let file = item.imageFile {
            do {
                try FileManager.default.moveItem(at: deletedDirectory.appendingPathComponent(file), to: url)
            } catch {
                return false
            }
        }
        items.insert(item, at: min(removal.index, items.count))
        scheduleSave()
        return true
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

    /// Writes the index now instead of after the usual short delay.
    func saveNow() {
        saveWork?.cancel()
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
