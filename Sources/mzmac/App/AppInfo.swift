import AppKit

/// App identity shown in the About panel. `version` is the single source of truth:
/// scripts/build-app.sh copies it into the bundle's Info.plist. The author appears
/// as the copyright line, from NSHumanReadableCopyright in packaging/Info.plist.
enum AppInfo {
    static let name = "MartyMac"
    static let version = "1.0"

    @MainActor
    static func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: name,
            .applicationVersion: version,
            .version: "",
        ])
    }
}
