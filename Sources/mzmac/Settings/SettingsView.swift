import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var hotKeys: HotKeySettings
    @ObservedObject var store: HistoryStore

    @AppStorage(AppController.retentionKey) private var retentionDays = AppController.defaultRetentionDays
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var canPaste = Paster.canPaste
    @State private var confirmClear = false

    private let retentionChoices = [1, 3, 7, 14, 30, 90, 0]

    var body: some View {
        Form {
            Section("Clipboard history") {
                Picker("Keep items for", selection: $retentionDays) {
                    ForEach(retentionChoices, id: \.self) { days in
                        Text(label(for: days)).tag(days)
                    }
                }
                LabeledContent("\(store.items.count) items stored") {
                    Button("Clear History…") { confirmClear = true }
                        .disabled(store.items.isEmpty)
                }
            }

            Section("Shortcuts") {
                ForEach(HotKeyAction.allCases) { action in
                    LabeledContent(action.title) {
                        HotKeyRecorder(action: action, settings: hotKeys)
                    }
                }
            }

            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                LabeledContent("Paste into the front app") {
                    if canPaste {
                        Label("Enabled", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Accessibility…") { Paster.requestAccess() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            NSApp.activate()
            canPaste = Paster.canPaste
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            canPaste = Paster.canPaste
        }
        .onChange(of: retentionDays) { _, days in
            store.prune(days: days)
        }
        .onChange(of: launchAtLogin) { _, enabled in
            setLaunchAtLogin(enabled)
        }
        .confirmationDialog("Delete all clipboard history? Pinned items are kept.", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { store.clear() }
        }
    }

    private func label(for days: Int) -> String {
        switch days {
        case 0: return "Forever"
        case 1: return "1 day"
        default: return "\(days) days"
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("MartyMac: launch at login change failed: \(error)")
        }
        let actual = SMAppService.mainApp.status == .enabled
        if actual != launchAtLogin { launchAtLogin = actual }
    }
}
