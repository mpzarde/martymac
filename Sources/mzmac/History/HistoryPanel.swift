import AppKit
import SwiftUI

@MainActor
final class HistoryViewModel: ObservableObject {
    let store: HistoryStore
    @Published var selectedID: UUID?

    init(store: HistoryStore) {
        self.store = store
    }

    var selected: ClipItem? {
        store.items.first { $0.id == selectedID } ?? store.items.first
    }

    func selectFirst() {
        selectedID = store.items.first?.id
    }

    func move(_ delta: Int) {
        let items = store.items
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selected?.id } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    /// Deletes the selected item and selects its neighbour.
    func deleteSelected() {
        guard let item = selected, let index = store.items.firstIndex(of: item) else { return }
        store.remove(item)
        let items = store.items
        selectedID = items.isEmpty ? nil : items[min(index, items.count - 1)].id
    }
}

/// The centered clipboard history panel: large preview on top, thumbnails below.
@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    var onPaste: ((ClipItem) -> Void)?
    var onEdit: ((ClipItem) -> Void)?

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
            onEdit: { [weak self] item in self?.edit(item) }
        )
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    var isVisible: Bool { panel.isVisible }

    func show() {
        model.selectFirst()
        if let screen = NSScreen.current {
            let frame = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + frame.height * 0.05))
        }
        panel.makeKeyAndOrderFront(nil)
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
        guard item.kind == .image else { return }
        hide()
        onEdit?(item)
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

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control])
        switch Int(event.keyCode) {
        case 123, 126: model.move(-1)            // ← ↑
        case 124, 125: model.move(1)             // → ↓
        case 115: model.selectFirst()            // home
        case 36, 76:                             // return, enter
            if let item = model.selected { paste(item) }
        case 53: hide()                          // esc
        case 51, 117: model.deleteSelected()     // delete, forward delete
        case 14 where flags.isEmpty || flags == .command: // E / ⌘E
            if let item = model.selected { edit(item) }
        default:
            return false
        }
        return true
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryViewModel
    @ObservedObject var store: HistoryStore
    let onPaste: (ClipItem) -> Void
    let onEdit: (ClipItem) -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let item = model.selected {
                header(item)
                preview(item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                strip
                    .frame(height: 104)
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

    private func header(_ item: ClipItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: item.kind == .image ? "photo" : "text.alignleft")
            Text(item.source ?? (item.kind == .image ? "Image" : "Text"))
                .fontWeight(.semibold)
            Text(item.date, style: .relative) + Text(" ago")
            if let dimensions = item.dimensions { Text(dimensions) }
            if let text = item.text { Text("\(text.count) characters") }
            Spacer()
            if item.kind == .image {
                Button("Edit") { onEdit(item) }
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
            if let url = store.imageURL(for: item),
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
                    ForEach(store.items) { item in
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
            hint("E", "edit image")
            hint("⌫", "delete")
            hint("esc", "close")
            Spacer()
            Text("\(store.items.count) items")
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
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isSelected ? 3 : 1)
        )
        .contentShape(Rectangle())
    }
}
