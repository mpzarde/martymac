import AppKit
import SwiftUI

/// Click, then press the new shortcut. Esc cancels. Global shortcuts need ⌘, ⌥
/// or ⌃; keys used only while capturing can be plain keys.
struct HotKeyRecorder: View {
    let binding: HotKey?
    let onSet: (HotKey?) -> Void
    var requiresModifier = true
    var conflict = false
    /// Keys that can't be chosen (the capture overlay's own keys).
    var reserved: Set<UInt16> = []
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggle) {
                Text(recording ? "Type shortcut…" : (binding?.display ?? "None"))
                    .frame(minWidth: 110)
            }
            if binding != nil && !recording {
                Button {
                    onSet(nil)
                } label: {
                    Label("Remove Shortcut", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove shortcut")
            }
            if conflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("Another app is already using this shortcut")
                    .accessibilityLabel("Another app is already using this shortcut")
            }
        }
        .onDisappear { stop() }
    }

    private func toggle() {
        if recording { stop() } else { start() }
    }

    private func start() {
        recording = true
        // Otherwise pressing an existing shortcut would trigger it instead of recording it.
        AppController.shared.suspendHotKeys()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                handle(event)
            }
            return handled ? nil : event
        }
    }

    private func stop() {
        guard recording || monitor != nil else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        AppController.shared.registerHotKeys()
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard recording else { return false }
        if event.keyCode == 53 { // esc
            stop()
            return true
        }
        let flags = event.modifierFlags.intersection([.command, .option, .control])
        guard !requiresModifier || !flags.isEmpty, !reserved.contains(event.keyCode) else {
            NSSound.beep()
            return true
        }
        onSet(HotKey.make(from: event))
        stop()
        return true
    }
}

extension HotKeyRecorder {
    /// A recorder for one of the global shortcuts.
    init(action: HotKeyAction, settings: HotKeySettings) {
        self.init(binding: settings.bindings[action],
                  onSet: { settings.set($0, for: action) },
                  conflict: settings.conflicts.contains(action))
    }
}
