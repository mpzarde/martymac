import AppKit
import Testing
@testable import MartyMac

private func item(_ text: String, source: String? = nil, daysAgo: Double = 0,
                  pinned: Bool? = nil, captured: Bool? = nil) -> ClipItem {
    ClipItem(id: UUID(), date: Date().addingTimeInterval(-daysAgo * 86400), kind: .text, text: text,
             imageFile: nil, pixelWidth: nil, pixelHeight: nil, hash: text, source: source,
             pinned: pinned, captured: captured)
}

@Suite("History items")
struct ClipItemTests {
    @Test func capturesAreRecognized() {
        #expect(item("a", source: "Finder", captured: true).isCapture)
        #expect(item("b", source: "Region", captured: true).isCapture)
        // Saved before captures were named by app, region or screen.
        #expect(item("c", source: "Screenshot").isCapture)
        #expect(!item("d", source: "Finder").isCapture)
        #expect(!item("e").isCapture)
    }

    @Test func searchFindsCapturesByAppAndByScreenshot() {
        let capture = item("x", source: "Microsoft Teams", captured: true)
        #expect(capture.matches("teams"))
        #expect(capture.matches("screenshot"))
        #expect(capture.matches("SCREEN"))
        #expect(!capture.matches("finder"))
        #expect(!item("y", source: "Finder").matches("screenshot"))
    }

    @Test func searchIgnoresCaseAndAccents() {
        #expect(item("Café au lait").matches("cafe"))
    }

    @Test func olderHistoryFilesStillLoad() throws {
        let json = """
        [{"id":"\(UUID().uuidString)","date":"2026-12-01T10:00:00Z","kind":"text","text":"hi",
          "hash":"h","source":"Screenshot"}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = try decoder.decode([ClipItem].self, from: Data(json.utf8))
        #expect(items.count == 1)
        #expect(!items[0].isPinned)
        #expect(items[0].isCapture)
    }
}

@Suite("History store")
@MainActor
final class HistoryStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("MartyMacTests-\(UUID().uuidString)", isDirectory: true)

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func png() -> Data {
        ImageUtil.pngData(TestImages.solid(.blue, width: 4, height: 4), pointSize: CGSize(width: 2, height: 2))!
    }

    /// A store loaded from an index file written by hand, for items with old dates.
    private func store(with items: [ClipItem]) throws -> HistoryStore {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(items).write(to: directory.appendingPathComponent("index.json"))
        let store = HistoryStore(directory: directory)
        store.load()
        return store
    }

    @Test func copyingTheSameTextAgainMovesItToTheTop() {
        let store = HistoryStore(directory: directory)
        store.addText("one", source: "Notes")
        store.addText("two", source: "Notes")
        store.addText("one", source: "Notes")
        #expect(store.items.map(\.text) == ["one", "two"])
    }

    @Test func captureIsStoredWithItsNameAndMarker() throws {
        let store = HistoryStore(directory: directory)
        let added = try #require(store.addImage(data: png(), source: "Finder", captured: true))
        #expect(added.source == "Finder")
        #expect(added.isCapture)
        #expect(added.dimensions == "4 × 4")

        store.saveNow()
        let reloaded = HistoryStore(directory: directory)
        reloaded.load()
        #expect(reloaded.items.first?.source == "Finder")
        #expect(reloaded.items.first?.isCapture == true)
    }

    @Test func copiedImagesAreNotCaptures() throws {
        let store = HistoryStore(directory: directory)
        let added = try #require(store.addImage(data: png(), source: "Finder"))
        #expect(!added.isCapture)
    }

    @Test func pruneDropsOldItemsButKeepsPinnedOnes() throws {
        let store = try store(with: [
            item("recent", daysAgo: 1),
            item("old", daysAgo: 10),
            item("old but pinned", daysAgo: 10, pinned: true),
        ])
        store.prune(days: 7)
        #expect(store.items.map(\.text) == ["recent", "old but pinned"])
    }

    @Test func keepForeverPrunesNothing() throws {
        let store = try store(with: [item("ancient", daysAgo: 400)])
        store.prune(days: 0)
        #expect(store.items.count == 1)
    }

    @Test func clearKeepsPinnedItems() throws {
        let store = try store(with: [item("a"), item("b", pinned: true), item("c")])
        store.clear()
        #expect(store.items.map(\.text) == ["b"])
    }

    @Test func pinToggles() {
        let store = HistoryStore(directory: directory)
        store.addText("x", source: nil)
        store.togglePin(store.items[0])
        #expect(store.items[0].isPinned)
        store.togglePin(store.items[0])
        #expect(!store.items[0].isPinned)
    }

    @Test func deleteCanBeUndone() throws {
        let store = HistoryStore(directory: directory)
        let image = try #require(store.addImage(data: png(), source: "Finder", captured: true))
        store.addText("after", source: nil)
        let removal = try #require(store.remove(image))
        #expect(store.items.count == 1)
        #expect(!FileManager.default.fileExists(atPath: store.imageURL(for: image)!.path))

        #expect(store.restore(removal))
        #expect(store.items.map(\.id).contains(image.id))
        #expect(FileManager.default.fileExists(atPath: store.imageURL(for: image)!.path))
    }
}
