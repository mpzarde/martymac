import SwiftUI

@main
struct MzMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("mzmac", systemImage: "doc.on.clipboard") {
            MenuContent(hotKeys: AppController.shared.hotKeys)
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

    var body: some View {
        Button(label("Clipboard History", .history)) { AppController.shared.toggleHistory() }
        Button(label("Capture Region", .region)) { AppController.shared.capture(.region) }
        Button(label("Capture Window", .window)) { AppController.shared.capture(.window) }
        Divider()
        SettingsLink { Text("Settings…") }
            .keyboardShortcut(",")
        Button("Quit mzmac") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func label(_ title: String, _ action: HotKeyAction) -> String {
        guard let hotKey = hotKeys.bindings[action] else { return title }
        return "\(title)    \(hotKey.display)"
    }
}
