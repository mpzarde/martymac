import AppKit
import Carbon.HIToolbox
import SwiftUI

/// One GIF recording at a time: starts it, shows the indicator, and stops it on
/// the record shortcut, the Stop button or the time limit (Esc throws it away).
@MainActor
final class RecordingController: ObservableObject {
    @Published private(set) var isRecording = false

    static let maxSecondsKey = "recording.maxSeconds"
    static let defaultMaxSeconds = 10
    static let maxSecondsChoices = [5, 10, 15, 30]

    /// Called with the finished GIF and what was recorded ("Finder", "Region"…).
    var onFinish: ((ScreenRecorder.Recording, String) -> Void)?

    private var recorder: ScreenRecorder?
    private var label = ""
    private var indicator: RecordingIndicator?
    private var limitTimer: Timer?
    private var stopping = false

    /// Hotkey ids while recording, apart from HotKeyAction's.
    private static let stopKeyID: UInt32 = 20
    private static let discardKeyID: UInt32 = 21

    var maxSeconds: Int {
        let value = UserDefaults.standard.integer(forKey: Self.maxSecondsKey)
        return value > 0 ? value : Self.defaultMaxSeconds
    }

    func start(_ target: RecordingTarget, stopKey: HotKey?) async {
        guard !isRecording else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MartyMac-\(UUID().uuidString).gif")
        let recorder = ScreenRecorder(url: url)
        recorder.onStop = { [weak self] _ in self?.stop() }
        do {
            try await recorder.start(target)
        } catch {
            Log.info("recording could not start: \(error)")
            await recorder.discard()
            Permissions.shared.explainFailure(.screenRecording)
            return
        }
        self.recorder = recorder
        label = target.label
        isRecording = true
        stopping = false

        let seconds = maxSeconds
        indicator = RecordingIndicator(frame: target.screenFrame, seconds: seconds, stopKey: stopKey,
                                       onStop: { [weak self] in self?.stop() },
                                       onDiscard: { [weak self] in self?.discard() })
        limitTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { _ in
            MainActor.assumeIsolated { AppController.shared.recording.stop() }
        }
        registerKeys(stopKey: stopKey)
        Log.info("recording: started \(target.label), up to \(seconds) s")
    }

    /// Finishes the GIF and hands it on.
    func stop() {
        guard isRecording, !stopping, let recorder else { return }
        stopping = true
        Task { @MainActor in
            let recording = await recorder.finish()
            end()
            if let recording { onFinish?(recording, label) } else { NSSound.beep() }
        }
    }

    /// Stops without keeping anything.
    func discard() {
        guard isRecording, !stopping, let recorder else { return }
        stopping = true
        Task { @MainActor in
            await recorder.discard()
            end()
            Log.info("recording: discarded")
        }
    }

    private func end() {
        limitTimer?.invalidate()
        limitTimer = nil
        indicator?.close()
        indicator = nil
        recorder = nil
        isRecording = false
        stopping = false
        unregisterKeys()
    }

    // MARK: Keys

    private var stopKey: HotKey?

    /// The record shortcut stops and Esc discards, whichever app is in front.
    /// They're only taken while recording.
    private func registerKeys(stopKey: HotKey?) {
        self.stopKey = stopKey
        reregisterKeys()
    }

    /// Called again after AppController re-registers its shortcuts (which clears all).
    func reregisterKeys() {
        guard isRecording else { return }
        let center = HotKeyCenter.shared
        if let stopKey {
            center.register(id: Self.stopKeyID, hotKey: stopKey) {
                Task { @MainActor in AppController.shared.recording.stop() }
            }
        }
        center.register(id: Self.discardKeyID, hotKey: .with(kVK_Escape, [], "⎋")) {
            Task { @MainActor in AppController.shared.recording.discard() }
        }
    }

    private func unregisterKeys() {
        HotKeyCenter.shared.unregister(id: Self.stopKeyID)
        HotKeyCenter.shared.unregister(id: Self.discardKeyID)
        stopKey = nil
    }
}

/// A red outline around what's being recorded and a small bar with the time,
/// Stop and Discard. MartyMac's own windows are left out of recordings.
@MainActor
private final class RecordingIndicator {
    private let outline: NSPanel
    private let bar: FloatingPanel

    init(frame: CGRect, seconds: Int, stopKey: HotKey?, onStop: @escaping () -> Void,
         onDiscard: @escaping () -> Void) {
        let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
        let bounds = screen?.frame ?? frame

        let ring = frame.insetBy(dx: -3, dy: -3).intersection(bounds)
        outline = FloatingPanel.make(size: ring.size)
        outline.setFrame(ring, display: false)
        outline.ignoresMouseEvents = true
        outline.hasShadow = false
        outline.level = .statusBar
        outline.contentView = NSHostingView(rootView: Rectangle()
            .strokeBorder(Color.red, lineWidth: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        outline.orderFrontRegardless()

        let content = RecordingBar(start: Date(), seconds: seconds, stopKey: stopKey,
                                   onStop: onStop, onDiscard: onDiscard)
        let hosting = FirstMouseHostingView(rootView: content)
        let size = hosting.fittingSize
        bar = FloatingPanel.make(size: size)
        bar.becomesKeyOnlyIfNeeded = true
        bar.level = .statusBar
        bar.contentView = hosting
        bar.setFrameOrigin(Self.barOrigin(size: size, around: frame,
                                          in: screen?.visibleFrame ?? bounds))
        bar.orderFrontRegardless()
    }

    /// Centered under the recording, else above it, else just inside its bottom edge.
    private static func barOrigin(size: CGSize, around frame: CGRect, in visible: CGRect) -> CGPoint {
        let gap: CGFloat = 10
        var y = frame.minY - gap - size.height
        if y < visible.minY {
            y = frame.maxY + gap
            if y + size.height > visible.maxY { y = max(frame.minY, visible.minY) + gap }
        }
        let x = min(max(frame.midX - size.width / 2, visible.minX + gap), visible.maxX - size.width - gap)
        return CGPoint(x: x, y: y)
    }

    func close() {
        outline.orderOut(nil)
        bar.orderOut(nil)
    }
}

private struct RecordingBar: View {
    let start: Date
    let seconds: Int
    let stopKey: HotKey?
    let onStop: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle")
                .foregroundStyle(.red)
                .symbolEffect(.pulse)
            TimelineView(.periodic(from: start, by: 0.25)) { context in
                let left = max(0, Double(seconds) - context.date.timeIntervalSince(start))
                Text("Recording GIF · \(Int(left.rounded(.up))) s left")
                    .monospacedDigit()
            }
            Button("Stop", action: onStop)
                .help("Stop and keep the GIF" + (stopKey.map { " (\($0.display))" } ?? ""))
            Button(action: onDiscard) {
                Label("Discard", systemImage: "xmark.circle.fill")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Discard the recording (⎋)")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.15)))
        .padding(4)
    }
}
