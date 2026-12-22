import AppKit
import Carbon.HIToolbox
import SwiftUI

/// One GIF recording at a time. After an optional 3-2-1 countdown it records
/// until the record shortcut, Stop, the capture shortcut or the time limit; Esc
/// (or ✕) throws it away. During the countdown the record shortcut starts at once.
@MainActor
final class RecordingController: ObservableObject {
    enum Phase {
        case idle, countingDown, recording, stopping
    }

    @Published private(set) var phase = Phase.idle
    /// True from the countdown until the GIF is finished.
    var isRecording: Bool { phase != .idle }

    static let maxSecondsKey = "recording.maxSeconds"
    static let defaultMaxSeconds = 10
    static let maxSecondsChoices = [5, 10, 15, 30]
    static let countdownKey = "recording.countdown"
    static let countdownSeconds = 3

    /// Called with the finished GIF and what was recorded ("Finder", "Region"…).
    var onFinish: ((ScreenRecorder.Recording, String) -> Void)?

    private var target: RecordingTarget?
    private var recorder: ScreenRecorder?
    private var outline: RecordingOutline?
    private var countdown: CountdownPanel?
    private var bar: RecordingBarPanel?
    private var limitTimer: Timer?
    private var skipCountdown = false
    private var stopKey: HotKey?
    /// Bumped by every start, so a countdown left from a cancelled recording
    /// can't carry on into a new one.
    private var session = 0

    /// Hotkey ids while recording, apart from HotKeyAction's.
    private static let stopKeyID: UInt32 = 20
    private static let discardKeyID: UInt32 = 21

    var maxSeconds: Int {
        let value = UserDefaults.standard.integer(forKey: Self.maxSecondsKey)
        return value > 0 ? value : Self.defaultMaxSeconds
    }

    var countsDown: Bool {
        UserDefaults.standard.object(forKey: Self.countdownKey) as? Bool ?? true
    }

    func start(_ target: RecordingTarget, stopKey: HotKey?) async {
        guard phase == .idle else { return }
        session += 1
        let session = self.session
        self.target = target
        self.stopKey = stopKey
        skipCountdown = false
        phase = .countingDown
        registerKeys()
        outline = RecordingOutline(frame: target.screenFrame)

        if countsDown {
            let panel = CountdownPanel(frame: target.screenFrame)
            countdown = panel
            for number in stride(from: Self.countdownSeconds, to: 0, by: -1) {
                panel.show(number)
                let deadline = Date().addingTimeInterval(1)
                while Date() < deadline, isCurrent(session), !skipCountdown {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                if !isCurrent(session) || skipCountdown { break }
            }
            panel.close()
            if isCurrent(session) { countdown = nil }
        }
        // Cancelled during the countdown.
        guard isCurrent(session) else { return }
        await beginRecording(target, session: session)
    }

    /// Still counting down for this recording (not cancelled).
    private func isCurrent(_ session: Int) -> Bool {
        session == self.session && phase == .countingDown
    }

    private func beginRecording(_ target: RecordingTarget, session: Int) async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MartyMac-\(UUID().uuidString).gif")
        let recorder = ScreenRecorder(url: url)
        recorder.onStop = { [weak self] _ in self?.stop() }
        do {
            try await recorder.start(target)
        } catch {
            Log.info("recording could not start: \(error)")
            await recorder.discard()
            end()
            Permissions.shared.explainFailure(.screenRecording)
            return
        }
        // Esc while the stream was starting.
        guard isCurrent(session) else {
            await recorder.discard()
            return
        }
        self.recorder = recorder
        phase = .recording

        let seconds = maxSeconds
        bar = RecordingBarPanel(around: target.screenFrame, seconds: seconds, stopKey: stopKey,
                                onStop: { [weak self] in self?.stop() },
                                onDiscard: { [weak self] in self?.discard() })
        limitTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { _ in
            MainActor.assumeIsolated { AppController.shared.recording.stop() }
        }
        Log.info("recording: started \(target.label), up to \(seconds) s")
    }

    /// The record shortcut, Stop or the capture shortcut: during the countdown,
    /// start now; while recording, finish the GIF and hand it on.
    func stop() {
        switch phase {
        case .countingDown:
            skipCountdown = true
        case .recording:
            guard let recorder, let label = target?.label else { return }
            phase = .stopping
            Task { @MainActor in
                let recording = await recorder.finish()
                end()
                if let recording { onFinish?(recording, label) } else { NSSound.beep() }
            }
        case .idle, .stopping:
            break
        }
    }

    /// Esc or ✕: stops without keeping anything.
    func discard() {
        switch phase {
        case .countingDown:
            // The countdown (or the stream starting) notices and gives up.
            end()
            Log.info("recording: cancelled during the countdown")
        case .recording:
            guard let recorder else { return }
            phase = .stopping
            Task { @MainActor in
                await recorder.discard()
                end()
                Log.info("recording: discarded")
            }
        case .idle, .stopping:
            break
        }
    }

    private func end() {
        limitTimer?.invalidate()
        limitTimer = nil
        countdown?.close()
        countdown = nil
        outline?.close()
        outline = nil
        bar?.close()
        bar = nil
        recorder = nil
        target = nil
        phase = .idle
        unregisterKeys()
    }

    // MARK: Keys

    /// The record shortcut and Esc work whichever app is in front, but are only
    /// taken from the time recording starts (countdown included) until it ends.
    private func registerKeys() {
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

// MARK: - On screen
// MartyMac windows opened after picking what to record are left out of it, so none of these show in the GIF.

private func screenContaining(_ frame: CGRect) -> NSScreen? {
    NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main
}

/// A red outline around what's being (or about to be) recorded.
@MainActor
private final class RecordingOutline {
    private let panel: FloatingPanel

    init(frame: CGRect) {
        let bounds = screenContaining(frame)?.frame ?? frame
        let ring = frame.insetBy(dx: -3, dy: -3).intersection(bounds)
        panel = FloatingPanel.make(size: ring.size)
        panel.setFrame(ring, display: false)
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.level = .statusBar
        panel.contentView = NSHostingView(rootView: Rectangle()
            .strokeBorder(Color.red, lineWidth: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }
}

/// The big 3, 2, 1 in the middle of what's about to be recorded.
@MainActor
private final class CountdownPanel {
    private let panel: FloatingPanel
    private let model = CountdownModel()

    init(frame: CGRect) {
        let size = CGSize(width: 140, height: 140)
        let visible = screenContaining(frame)?.visibleFrame ?? frame
        let center = CGPoint(x: min(max(frame.midX, visible.minX + size.width / 2), visible.maxX - size.width / 2),
                             y: min(max(frame.midY, visible.minY + size.height / 2), visible.maxY - size.height / 2))
        panel = FloatingPanel.make(size: size)
        panel.setFrameOrigin(CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.level = .statusBar
        panel.contentView = NSHostingView(rootView: CountdownView(model: model))
    }

    func show(_ number: Int) {
        model.number = number
        panel.orderFrontRegardless()
    }

    func close() { panel.orderOut(nil) }
}

@MainActor
private final class CountdownModel: ObservableObject {
    @Published var number = 3
}

private struct CountdownView: View {
    @ObservedObject var model: CountdownModel

    var body: some View {
        Text("\(model.number)")
            .font(.system(size: 72, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText(countsDown: true))
            .animation(.snappy, value: model.number)
            .frame(width: 120, height: 120)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.15)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A small bar by the recording with the time left, Stop and Discard.
@MainActor
private final class RecordingBarPanel {
    private let panel: FloatingPanel

    init(around frame: CGRect, seconds: Int, stopKey: HotKey?, onStop: @escaping () -> Void,
         onDiscard: @escaping () -> Void) {
        let screen = screenContaining(frame)
        let content = RecordingBar(start: Date(), seconds: seconds, stopKey: stopKey,
                                   onStop: onStop, onDiscard: onDiscard)
        let hosting = FirstMouseHostingView(rootView: content)
        let size = hosting.fittingSize
        panel = FloatingPanel.make(size: size)
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar
        panel.contentView = hosting
        panel.setFrameOrigin(Self.origin(size: size, around: frame, in: screen?.visibleFrame ?? frame))
        panel.orderFrontRegardless()
    }

    /// Centered under the recording, else above it, else just inside its bottom edge.
    private static func origin(size: CGSize, around frame: CGRect, in visible: CGRect) -> CGPoint {
        let gap: CGFloat = 10
        var y = frame.minY - gap - size.height
        if y < visible.minY {
            y = frame.maxY + gap
            if y + size.height > visible.maxY { y = max(frame.minY, visible.minY) + gap }
        }
        let x = min(max(frame.midX - size.width / 2, visible.minX + gap), visible.maxX - size.width - gap)
        return CGPoint(x: x, y: y)
    }

    func close() { panel.orderOut(nil) }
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
