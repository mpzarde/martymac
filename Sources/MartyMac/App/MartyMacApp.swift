import SwiftUI

@main
enum Main {
    static func main() {
        // When hosting the unit tests, run a bare app: no menu bar item, hotkeys,
        // clipboard polling or history on disk.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            NSApplication.shared.setActivationPolicy(.prohibited)
            NSApplication.shared.run()
            return
        }
        MartyMacApp.main()
    }
}

struct MartyMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(hotKeys: AppController.shared.hotKeys, recording: AppController.shared.recording)
        } label: {
            MenuBarIcon(recording: AppController.shared.recording)
        }
        Settings {
            SettingsView(hotKeys: AppController.shared.hotKeys, store: AppController.shared.store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppController.shared.start()
    }
}

struct MenuContent: View {
    @ObservedObject var hotKeys: HotKeySettings
    @ObservedObject var recording: RecordingController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Clipboard History") { AppController.shared.toggleHistory() }
            .globalShortcut(hotKeys.bindings[.history])
        if recording.phase == .countingDown {
            Button("Cancel Recording") { recording.discard() }
        } else if recording.isRecording {
            Button("Stop Recording") { recording.stop() }
                .globalShortcut(hotKeys.recordKey)
        } else {
            Button("Capture") {
                // Let the menu close first, or the frozen screen shows it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { AppController.shared.capture() }
            }
                .globalShortcut(hotKeys.bindings[.capture])
        }
        Divider()
        Button("About MartyMac") { AppInfo.showAbout() }
        Button("Settings…") { showSettings() }
            .keyboardShortcut(",")
        Divider()
        Button("Quit MartyMac") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

extension MenuContent {
    /// MartyMac has no Dock icon, so it's usually not the active app: without this a
    /// Settings window that was opened before reappears behind other apps' windows.
    private func showSettings() {
        NSApp.activate()
        openSettings()
        DispatchQueue.main.async {
            NSApp.windows
                .first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }?
                .showInFront()
        }
    }
}

private extension View {
    /// Shows a global shortcut right-aligned in the menu, the native way.
    @ViewBuilder
    func globalShortcut(_ hotKey: HotKey?) -> some View {
        if let hotKey, let shortcut = hotKey.keyboardShortcut {
            keyboardShortcut(shortcut)
        } else {
            self
        }
    }
}

/// The template glyph from the app bundle (MenuBarIcon.png / @2x), tinted by macOS
/// for light, dark and highlighted menu bars. Falls back to an SF Symbol when run
/// outside the bundle. A record symbol while a GIF is being recorded.
struct MenuBarIcon: View {
    @ObservedObject var recording: RecordingController

    private static let image: NSImage? = {
        guard let image = NSImage(named: "MenuBarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }()

    var body: some View {
        if recording.isRecording {
            Image(systemName: "record.circle")
        } else if let image = Self.image {
            Image(nsImage: image)
        } else {
            Image(systemName: "doc.on.clipboard")
        }
    }
}
