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

    /// The tab shown, kept between openings.
    @AppStorage("settings.tab") private var tab = Tab.general

    enum Tab: String {
        case general, capture, clipboard
    }

    var body: some View {
        TabView(selection: $tab) {
            page { generalTab }
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(Tab.general)
            page { captureTab }
                .tabItem { Label("Capture", systemImage: "camera.viewfinder") }
                .tag(Tab.capture)
            page { clipboardTab }
                .tabItem { Label("Clipboard", systemImage: "doc.on.clipboard") }
                .tag(Tab.clipboard)
        }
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

    /// One tab: a grouped form as tall as its content, so the window fits each tab.
    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        Form { content() }
            .formStyle(.grouped)
            .frame(width: 480)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: General

    @ViewBuilder
    private var generalTab: some View {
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

        Section("Startup") {
            Toggle("Open at Login", isOn: $launchAtLogin)
        }
    }

    // MARK: Capture

    @ViewBuilder
    private var captureTab: some View {
        Section("Screenshots") {
            LabeledContent("Capture shortcut") {
                HotKeyRecorder(action: .capture, settings: hotKeys)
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
        }

        Section("GIF recordings") {
            LabeledContent {
                // A global shortcut while recording, so it needs a modifier.
                HotKeyRecorder(binding: hotKeys.recordKey,
                               onSet: { if !hotKeys.setRecordKey($0) { NSSound.beep() } },
                               reserved: [48, 53, 123, 124, 125, 126])
            } label: {
                Text("Record shortcut")
                Text(recordHelp)
            }
            Toggle(isOn: $countdown) {
                Text("Count down before recording")
                Text("Shows 3, 2, 1 before recording starts, so you can get ready. \(recordKeyName) skips it.")
            }
            Picker(selection: $maxRecordingSeconds) {
                ForEach(RecordingController.maxSecondsChoices, id: \.self) { seconds in
                    Text("\(seconds) seconds").tag(seconds)
                }
            } label: {
                Text("Stop recording after")
                Text("Recording stops by itself then, unless you've stopped it first. Esc throws a recording away.")
            }
        }
    }

    // MARK: Clipboard

    @ViewBuilder
    private var clipboardTab: some View {
        Section("Clipboard history") {
            LabeledContent("Shortcut") {
                HotKeyRecorder(action: .history, settings: hotKeys)
            }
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
    }

    private var recordKeyName: String {
        hotKeys.recordKey?.display ?? "The record shortcut"
    }

    private var recordHelp: String {
        let capture = hotKeys.bindings[.capture].map { " (\($0.display))" } ?? ""
        return "While capturing\(capture), press it to record the selected window or screen as an animated GIF "
            + "instead of taking a screenshot. For a region, press it while dragging. "
            + "Press it again, in any app, to stop."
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
