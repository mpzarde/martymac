import AppKit

/// Owns the long-lived pieces and wires hotkeys, capture, history and editor together.
@MainActor
final class AppController {
    static let shared = AppController()

    static let retentionKey = "retentionDays"
    static let defaultRetentionDays = 7

    let store = HistoryStore()
    let hotKeys = HotKeySettings()
    private(set) lazy var monitor = ClipboardMonitor(store: store)
    private let screenCapture = ScreenCapture()
    private let thumbnail = CaptureThumbnailController()
    private var historyPanel: HistoryPanelController?
    private var pruneTimer: Timer?

    var retentionDays: Int {
        UserDefaults.standard.object(forKey: Self.retentionKey) as? Int ?? Self.defaultRetentionDays
    }

    func start() {
        UserDefaults.standard.register(defaults: [Self.retentionKey: Self.defaultRetentionDays])
        Permissions.shared.refresh()
        store.load()
        store.prune(days: retentionDays)
        monitor.start()

        hotKeys.onChange = { [weak self] in self?.registerHotKeys() }
        registerHotKeys()

        pruneTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated {
                let controller = AppController.shared
                controller.store.prune(days: controller.retentionDays)
            }
        }
    }

    // MARK: Hotkeys

    func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        var conflicts = Set<HotKeyAction>()
        for action in HotKeyAction.allCases {
            guard let hotKey = hotKeys.bindings[action] else { continue }
            let ok = center.register(id: action.carbonID, hotKey: hotKey) {
                Task { @MainActor in AppController.shared.perform(action) }
            }
            if !ok { conflicts.insert(action) }
        }
        hotKeys.conflicts = conflicts
    }

    func suspendHotKeys() {
        HotKeyCenter.shared.unregisterAll()
    }

    func perform(_ action: HotKeyAction) {
        switch action {
        case .history: toggleHistory()
        case .region: capture(.region)
        case .window: capture(.window)
        }
    }

    // MARK: History

    func toggleHistory() {
        let panel = historyPanel ?? makeHistoryPanel()
        historyPanel = panel
        if panel.isVisible { panel.hide() } else { panel.show() }
    }

    private func makeHistoryPanel() -> HistoryPanelController {
        let controller = HistoryPanelController(store: store)
        controller.onPaste = { [weak self] item in self?.paste(item) }
        controller.onEdit = { [weak self] item in self?.openEditor(for: item) }
        return controller
    }

    /// Puts the item on the clipboard and, if Accessibility is granted, pastes it
    /// into the app that was frontmost.
    func paste(_ item: ClipItem) {
        store.copyToPasteboard(item)
        monitor.ignoreCurrentChange()
        if Paster.canPaste {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Paster.pasteFrontmost() }
        }
    }

    // MARK: Capture

    func capture(_ mode: CaptureMode) {
        Task { @MainActor in
            guard let result = await screenCapture.run(mode) else { return }
            ImageUtil.writeToPasteboard(pngData: result.pngData)
            monitor.ignoreCurrentChange()
            guard let item = store.addImage(data: result.pngData, source: "Screenshot") else {
                Log.info("capture: image could not be added to the history")
                return
            }
            Log.info("capture: added to history (\(result.cgImage.width)×\(result.cgImage.height))")
            thumbnail.show(image: result.cgImage) { [weak self] in
                self?.openEditor(for: item)
            }
        }
    }

    // MARK: Editor

    func openEditor(for item: ClipItem) {
        guard item.kind == .image, let url = store.imageURL(for: item), let loaded = ImageUtil.load(url) else {
            NSSound.beep()
            return
        }
        EditorWindowController.open(image: loaded.image, pointSize: loaded.pointSize,
                                    kind: item.source == "Screenshot" ? "Screenshot" : "Image",
                                    date: item.date) { [weak self] rendered, pointSize in
            self?.storeEdited(rendered, pointSize: pointSize)
        }
    }

    /// An edited image goes on the clipboard and to the top of the history.
    private func storeEdited(_ image: CGImage, pointSize: CGSize) {
        guard let png = ImageUtil.pngData(image, pointSize: pointSize) else { return }
        ImageUtil.writeToPasteboard(pngData: png)
        monitor.ignoreCurrentChange()
        store.addImage(data: png, source: "Edited")
    }
}
