import SwiftUI

@main
struct MzMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(hotKeys: AppController.shared.hotKeys)
        } label: {
            MenuBarIcon()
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
        Button("Quit MartyMac") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func label(_ title: String, _ action: HotKeyAction) -> String {
        guard let hotKey = hotKeys.bindings[action] else { return title }
        return "\(title)    \(hotKey.display)"
    }
}

/// The template glyph from the app bundle (MenuBarIcon.png / @2x), tinted by macOS
/// for light, dark and highlighted menu bars. Falls back to an SF Symbol when run
/// outside the bundle (e.g. `swift run`).
struct MenuBarIcon: View {
    private static let image: NSImage? = {
        guard let image = NSImage(named: "MenuBarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
        } else {
            Image(systemName: "doc.on.clipboard")
        }
    }
}
