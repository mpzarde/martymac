import AppKit

/// App identity shown in the About panel. The version comes from the bundle, which
/// gets it from MARKETING_VERSION in project.yml. The author appears as the copyright
/// line, from NSHumanReadableCopyright in packaging/Info.plist.
enum AppInfo {
    static let name = "MartyMac"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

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
