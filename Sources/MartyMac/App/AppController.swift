import AppKit
import UniformTypeIdentifiers

/// Owns the long-lived pieces and wires hotkeys, capture, history and editor together.
@MainActor
final class AppController {
    static let shared = AppController()

    static let retentionKey = "retentionDays"
    static let defaultRetentionDays = 7

    let store = HistoryStore()
    let hotKeys = HotKeySettings()
    let recording = RecordingController()
    private(set) lazy var monitor = ClipboardMonitor(store: store)
    private let screenCapture = ScreenCapture()
    private let thumbnail = CaptureThumbnailController()
    private var historyPanel: HistoryPanelController?
    private var pruneTimer: Timer?

    var retentionDays: Int {
        UserDefaults.standard.object(forKey: Self.retentionKey) as? Int ?? Self.defaultRetentionDays
    }

    func start() {
        UserDefaults.standard.register(defaults: [Self.retentionKey: Self.defaultRetentionDays,
                                                  RecordingController.maxSecondsKey: RecordingController.defaultMaxSeconds])
        Permissions.shared.refresh()
        store.load()
        store.prune(days: retentionDays)
        monitor.start()

        hotKeys.onChange = { [weak self] in self?.registerHotKeys() }
        recording.onFinish = { [weak self] recording, label in self?.storeRecording(recording, label: label) }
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
        recording.reregisterKeys()
    }

    func suspendHotKeys() {
        HotKeyCenter.shared.unregisterAll()
    }

    func perform(_ action: HotKeyAction) {
        switch action {
        case .history: toggleHistory()
        case .capture: capture()
        }
    }

    // MARK: History

    func toggleHistory() {
        let panel = historyPanel ?? makeHistoryPanel()
        historyPanel = panel
        if panel.isVisible { panel.hide() } else { panel.show() }
    }

    /// Opens the history (with the newest item, e.g. a recording just made, selected).
    func showHistory() {
        let panel = historyPanel ?? makeHistoryPanel()
        historyPanel = panel
        if !panel.isVisible { panel.show() }
    }

    private func makeHistoryPanel() -> HistoryPanelController {
        let controller = HistoryPanelController(store: store)
        controller.onPaste = { [weak self] item in self?.paste(item) }
        controller.onEdit = { [weak self] item in self?.openEditor(for: item) }
        controller.onSave = { [weak self] item in self?.save(item) }
        return controller
    }

    /// Saves an image item as a PNG, or a recording as a GIF, where the user picks.
    func save(_ item: ClipItem) {
        guard item.kind == .image, let url = store.imageURL(for: item) else {
            NSSound.beep()
            return
        }
        let type: UTType = item.isAnimated ? .gif : .png
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = ImageUtil.fileName(kind: item.kindName, date: item.date)
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        NSApp.activate()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            NSAlert(error: error).runModal()
        }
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

    func capture() {
        // The capture shortcut while recording: stop, rather than freeze the screen.
        if recording.isRecording {
            recording.stop()
            return
        }
        // Keep the last capture's thumbnail out of this one.
        thumbnail.close()
        Task { @MainActor in
            switch await screenCapture.run() {
            case nil: return
            case .image(let result): storeCapture(result)
            case .recording(let target): await recording.start(target, stopKey: hotKeys.recordKey)
            }
        }
    }

    private func storeCapture(_ result: CaptureResult) {
        ImageUtil.writeToPasteboard(pngData: result.pngData)
        monitor.ignoreCurrentChange()
        guard let item = store.addImage(data: result.pngData, source: result.label, captured: true) else {
            Log.info("capture: image could not be added to the history")
            return
        }
        Log.info("capture: added to history (\(result.cgImage.width)×\(result.cgImage.height))")
        thumbnail.show(image: result.cgImage) { [weak self] in
            self?.openEditor(for: item)
        }
    }

    /// A finished recording goes on the clipboard and into the history, like a screenshot.
    private func storeRecording(_ recording: ScreenRecorder.Recording, label: String) {
        guard let item = store.addRecording(at: recording.url, width: recording.width, height: recording.height,
                                            source: label),
              let url = store.imageURL(for: item) else {
            Log.info("recording: could not be added to the history")
            NSSound.beep()
            return
        }
        store.copyToPasteboard(item)
        monitor.ignoreCurrentChange()
        thumbnail.show(animated: url, size: CGSize(width: recording.width, height: recording.height)) { [weak self] in
            self?.showHistory()
        }
    }

    // MARK: Editor

    func openEditor(for item: ClipItem) {
        // Animated GIFs can't be edited (yet).
        guard item.kind == .image, !item.isAnimated, let url = store.imageURL(for: item),
              let loaded = ImageUtil.load(url) else {
            NSSound.beep()
            return
        }
        EditorWindowController.open(image: loaded.image, pointSize: loaded.pointSize,
                                    kind: item.kindName,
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
