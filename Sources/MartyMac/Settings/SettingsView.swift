import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var hotKeys: HotKeySettings
    @ObservedObject var store: HistoryStore

    @AppStorage(AppController.retentionKey) private var retentionDays = AppController.defaultRetentionDays
    @AppStorage(RecordingController.maxSecondsKey) private var maxRecordingSeconds = RecordingController.defaultMaxSeconds
    @AppStorage(RecordingController.countdownKey) private var countdown = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @ObservedObject private var permissions = Permissions.shared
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
                LabeledContent {
                    // Esc, Tab and the arrow keys already do something while capturing.
                    HotKeyRecorder(binding: hotKeys.fullScreenKey,
                                   onSet: { if !hotKeys.setFullScreenKey($0) { NSSound.beep() } },
                                   requiresModifier: false,
                                   reserved: [48, 53, 123, 124, 125, 126])
                } label: {
                    Text("Full screen while capturing")
                    Text("Press it while picking to select the whole screen, again to take it")
                }
                LabeledContent {
                    // A global shortcut while recording, so it needs a modifier.
                    HotKeyRecorder(binding: hotKeys.recordKey,
                                   onSet: { if !hotKeys.setRecordKey($0) { NSSound.beep() } },
                                   reserved: [48, 53, 123, 124, 125, 126])
                } label: {
                    Text("Record GIF while capturing")
                    Text("Press it to start then to end recording an animated GIF instead of regular screen capture.")
                }
            }

            Section("GIF recordings") {
                Toggle(isOn: $countdown) {
                    Text("Count down before recording")
                    Text("3, 2, 1 before it starts; the record key starts at once")
                }
                Picker("Stop recording after", selection: $maxRecordingSeconds) {
                    ForEach(RecordingController.maxSecondsChoices, id: \.self) { seconds in
                        Text("\(seconds) seconds").tag(seconds)
                    }
                }
            }

            Section {
                ForEach(Permission.allCases) { permission in
                    LabeledContent {
                        if permissions.isGranted(permission) {
                            Label("On", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Turn On…") { permissions.request(permission) }
                        }
                    } label: {
                        Text(permission.title)
                        Text(permission.purpose)
                        if !permissions.isGranted(permission) && permissions.hasAsked(permission) {
                            HStack(spacing: 4) {
                                Text("Already on in System Settings?")
                                Button("Reset") { permissions.reset(permission) }
                                    .buttonStyle(.link)
                                    .help("Removes MartyMac's \(permission.title) entry so you can turn it on again")
                            }
                        }
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Changes made in System Settings show up here automatically.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Open at Login", isOn: $launchAtLogin)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            NSApp.activate()
            permissions.refresh()
            launchAtLogin = SMAppService.mainApp.status == .enabled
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
            Log.info("launch at login change failed: \(error)")
        }
        let actual = SMAppService.mainApp.status == .enabled
        if actual != launchAtLogin { launchAtLogin = actual }
    }
}
