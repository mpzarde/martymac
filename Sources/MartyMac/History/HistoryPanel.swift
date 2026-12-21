import AppKit
import SwiftUI

@MainActor
final class HistoryViewModel: ObservableObject {
    let store: HistoryStore
    @Published var selectedID: UUID?
    @Published var query = "" {
        didSet { if query != oldValue { selectFirst() } }
    }
    /// Bumped on every show so the view can put focus back in the search field.
    @Published private(set) var focusRequest = 0
    /// Deletes that ⌘Z can undo, most recent last.
    private var removals: [HistoryStore.Removal] = []

    init(store: HistoryStore) {
        self.store = store
    }

    /// The items matching the search, newest first.
    var visibleItems: [ClipItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return store.items }
        return store.items.filter { $0.matches(trimmed) }
    }

    var selected: ClipItem? {
        let items = visibleItems
        return items.first { $0.id == selectedID } ?? items.first
    }

    func prepareForShow() {
        query = ""
        selectFirst()
    }

    func focusSearch() {
        focusRequest += 1
    }

    func selectFirst() {
        selectedID = visibleItems.first?.id
    }

    func move(_ delta: Int) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selected?.id } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    /// Deletes the selected item and selects its neighbour.
    func deleteSelected() {
        guard let item = selected, let index = visibleItems.firstIndex(of: item) else { return }
        if let removal = store.remove(item) { removals.append(removal) }
        let items = visibleItems
        selectedID = items.isEmpty ? nil : items[min(index, items.count - 1)].id
    }

    var canUndoDelete: Bool { !removals.isEmpty }

    /// Puts back the most recently deleted item and selects it.
    func undoDelete() {
        guard let removal = removals.popLast() else { return }
        if store.restore(removal) {
            selectedID = removal.item.id
        } else {
            NSSound.beep()
        }
    }

    func togglePinSelected() {
        guard let item = selected else { return }
        store.togglePin(item)
    }
}

/// The centered clipboard history panel: large preview on top, thumbnails below.
@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    var onPaste: ((ClipItem) -> Void)?
    var onEdit: ((ClipItem) -> Void)?
    var onSave: ((ClipItem) -> Void)?

    private let panel: FloatingPanel
    private let model: HistoryViewModel
    private var keyMonitor: Any?

    init(store: HistoryStore) {
        model = HistoryViewModel(store: store)
        panel = FloatingPanel.make(size: NSSize(width: 920, height: 600))
        super.init()
        panel.delegate = self
        panel.isMovableByWindowBackground = true
        let view = HistoryView(
            model: model,
            store: store,
            onPaste: { [weak self] item in self?.paste(item) },
            onEdit: { [weak self] item in self?.edit(item) },
            onSave: { [weak self] item in self?.save(item) }
        )
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        model.prepareForShow()
        if let screen = NSScreen.current {
            let frame = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + frame.height * 0.05))
        }
        panel.makeKeyAndOrderFront(nil)
        model.focusSearch()
        installKeyMonitor()
    }

    func hide() {
        removeKeyMonitor()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func paste(_ item: ClipItem) {
        hide()
        onPaste?(item)
    }

    private func edit(_ item: ClipItem) {
        // Animated GIFs can't be edited yet.
        guard item.kind == .image, !item.isAnimated else {
            NSSound.beep()
            return
        }
        hide()
        onEdit?(item)
    }

    private func save(_ item: ClipItem) {
        guard item.kind == .image else {
            NSSound.beep()
            return
        }
        // The Save panel takes focus, which would close this panel anyway.
        hide()
        onSave?(item)
    }

    // Key handling sits in a local monitor rather than SwiftUI focus, so arrow keys
    // work no matter which view inside the panel has focus.
    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isKeyWindow else { return false }
                return self.handle(event)
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Typing goes to the search field; navigation and actions are taken here first.
    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control])
        switch Int(event.keyCode) {
        case 123, 126: model.move(-1)            // ← ↑
        case 124, 125: model.move(1)             // → ↓
        case 115: model.selectFirst()            // home
        case 36, 76:                             // return, enter
            if let item = model.selected { paste(item) }
        case 53: hide()                          // esc
        case 51 where flags == .command,         // ⌘⌫
             117 where model.query.isEmpty:      // forward delete, when there's no search text to edit
            model.deleteSelected()
        case 6 where flags == .command && model.canUndoDelete && model.query.isEmpty: // ⌘Z
            model.undoDelete()
        case 14 where flags == .command:         // ⌘E
            if let item = model.selected { edit(item) }
        case 1 where flags == .command:          // ⌘S
            if let item = model.selected { save(item) }
        case 35 where flags == .command:         // ⌘P
            model.togglePinSelected()
        default:
            return false
        }
        return true
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryViewModel
    @ObservedObject var store: HistoryStore
    @ObservedObject private var permissions = Permissions.shared // Paste vs Copy
    let onPaste: (ClipItem) -> Void
    let onEdit: (ClipItem) -> Void
    let onSave: (ClipItem) -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            searchField
            if let item = model.selected {
                header(item)
                preview(item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                strip
                    .frame(height: 104)
            } else if !model.query.isEmpty {
                ContentUnavailableView.search(text: model.query)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Clipboard history is empty",
                    systemImage: "doc.on.clipboard",
                    description: Text("Copy some text or an image, or take a screenshot.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            footer
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.12)))
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search clipboard history", text: $model.query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Label("Clear Search", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .onAppear { searchFocused = true }
        .onChange(of: model.focusRequest) { _, _ in searchFocused = true }
    }

    /// "Today at 10:42 AM", "Yesterday at…", "Dec 12, 2026 at…".
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private func header(_ item: ClipItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.isCapture ? "camera.viewfinder" : item.kind == .image ? "photo" : "text.alignleft")
                .help(item.isAnimated ? "GIF recording" : item.isCapture ? "Screenshot" : item.kind == .image ? "Image" : "Text")
            Text(item.source ?? (item.kind == .image ? "Image" : "Text"))
                .fontWeight(.semibold)
            if item.isAnimated { GIFBadge() }
            Text(Self.dateFormatter.string(from: item.date))
            if let dimensions = item.dimensions { Text(dimensions) }
            if let text = item.text { Text("\(text.count) characters") }
            Spacer()
            Button {
                store.togglePin(item)
            } label: {
                Label(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin")
            }
            .help(item.isPinned ? "Unpin: let it age out normally (⌘P)" : "Pin: keep it until you delete it (⌘P)")
            if item.isAnimated {
                Text("Animated GIFs can't be edited yet")
                    .foregroundStyle(.tertiary)
            } else if item.kind == .image {
                Button("Edit") { onEdit(item) }
                    .help("Annotate it (⌘E)")
            }
            if item.kind == .image {
                Button("Save…") { onSave(item) }
                    .help(item.isAnimated ? "Save as GIF (⌘S)" : "Save as PNG (⌘S)")
            }
            Button(Paster.canPaste ? "Paste" : "Copy") { onPaste(item) }
                .keyboardShortcut(.defaultAction)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func preview(_ item: ClipItem) -> some View {
        switch item.kind {
        case .text:
            ScrollView {
                Text(item.text ?? "")
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
        case .image:
            if item.isAnimated, let url = store.imageURL(for: item) {
                // At most its own size (a GIF's pixels are points), otherwise fitted.
                AnimatedImage(url: url)
                    .aspectRatio(CGFloat(item.pixelWidth ?? 4) / CGFloat(max(item.pixelHeight ?? 3, 1)),
                                 contentMode: .fit)
                    .frame(maxWidth: CGFloat(item.pixelWidth ?? 10_000), maxHeight: CGFloat(item.pixelHeight ?? 10_000))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(radius: 4)
            } else if let url = store.imageURL(for: item),
               let image = ThumbnailCache.shared.image(for: item, url: url, maxPixelSize: ThumbnailCache.previewSize) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(radius: 4)
                    .onTapGesture(count: 2) { onEdit(item) }
            } else {
                Text("Image unavailable").foregroundStyle(.secondary)
            }
        }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(model.visibleItems) { item in
                        ThumbnailCard(item: item, store: store, isSelected: item.id == model.selected?.id)
                            .id(item.id)
                            .onTapGesture(count: 2) { onPaste(item) }
                            .onTapGesture { model.selectedID = item.id }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
            .onChange(of: model.selectedID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            hint("← →", "choose")
            hint("↩", Paster.canPaste ? "paste" : "copy")
            hint("⌘P", "pin")
            // Only the keys that do something for the selected item.
            if let item = model.selected, item.kind == .image {
                if !item.isAnimated { hint("⌘E", "edit image") }
                hint("⌘S", "save")
            }
            hint("⌘⌫", "delete")
            hint("⎋", "close")
            Spacer()
            if model.query.isEmpty {
                Text("\(store.items.count) items")
            } else {
                Text("\(model.visibleItems.count) of \(store.items.count) items")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .fontWeight(.semibold)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            Text(label)
        }
    }
}

private struct ThumbnailCard: View {
    let item: ClipItem
    let store: HistoryStore
    let isSelected: Bool

    var body: some View {
        Group {
            switch item.kind {
            case .text:
                Text(item.text ?? "")
                    .font(.system(size: 10))
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.8))
            case .image:
                if let url = store.imageURL(for: item),
                   let image = ThumbnailCache.shared.image(for: item, url: url, maxPixelSize: ThumbnailCache.stripSize) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 140, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottomLeading) {
            if item.isAnimated {
                GIFBadge().padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(Color.accentColor, in: Circle())
                    .padding(4)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isSelected ? 3 : 1)
        )
        .contentShape(Rectangle())
    }
}

/// Marks a GIF recording.
private struct GIFBadge: View {
    var body: some View {
        Text("GIF")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
    }
}
