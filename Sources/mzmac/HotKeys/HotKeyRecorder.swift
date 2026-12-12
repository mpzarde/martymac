import AppKit
import SwiftUI

/// Click, then press the new shortcut. Esc cancels. Needs ⌘, ⌥ or ⌃.
struct HotKeyRecorder: View {
    let action: HotKeyAction
    @ObservedObject var settings: HotKeySettings
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggle) {
                Text(recording ? "Type shortcut…" : (settings.bindings[action]?.display ?? "None"))
                    .frame(minWidth: 110)
            }
            if settings.bindings[action] != nil && !recording {
                Button {
                    settings.set(nil, for: action)
                } label: {
                    Label("Remove Shortcut", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove shortcut")
            }
            if settings.conflicts.contains(action) {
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
        guard !flags.isEmpty else {
            NSSound.beep()
            return true
        }
        settings.set(HotKey.make(from: event), for: action)
        stop()
        return true
    }
}
