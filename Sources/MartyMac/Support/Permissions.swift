import AppKit
import ApplicationServices
import Combine

/// The two privacy permissions MartyMac uses.
enum Permission: String, CaseIterable, Identifiable {
    case screenRecording, accessibility

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenRecording: return "Screen Recording"
        case .accessibility: return "Accessibility"
        }
    }

    /// Why MartyMac needs it, in the user's terms.
    var purpose: String {
        switch self {
        case .screenRecording: return "Needed to capture screenshots of other apps' windows."
        case .accessibility: return "Lets MartyMac paste into the front app. Without it, items are only copied."
        }
    }

    fileprivate var settingsURL: URL? {
        switch self {
        case .screenRecording:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        }
    }

    fileprivate var askedKey: String { "permission.asked.\(rawValue)" }

    /// The service name `tccutil` uses.
    fileprivate var tccService: String {
        switch self {
        case .screenRecording: return "ScreenCapture"
        case .accessibility: return "Accessibility"
        }
    }
}

/// The one place that checks, requests and watches MartyMac's permissions.
/// Everything else reads `isGranted` and calls `ensure` or `request`.
@MainActor
final class Permissions: ObservableObject {
    static let shared = Permissions()

    @Published private(set) var granted: Set<Permission> = []

    private var pollTimer: Timer?
    private var pollDeadline = Date.distantPast
    private var observers: [Any] = []

    private init() {
        refresh()
        // Coming back from System Settings.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { Permissions.shared.refresh() } })
        // Posted when the Accessibility list changes.
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { _ in
            // The new value isn't readable straight away.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                MainActor.assumeIsolated { Permissions.shared.refresh() }
            }
        })
    }

    func isGranted(_ permission: Permission) -> Bool { granted.contains(permission) }

    /// Re-reads both permissions from the system.
    func refresh() {
        var now = Set<Permission>()
        if Self.checkScreenRecording() { now.insert(.screenRecording) }
        if AXIsProcessTrusted() { now.insert(.accessibility) }
        if now != granted {
            Log.info("permissions now: \(now.map(\.rawValue).sorted())")
            granted = now
        }
    }

    /// True once MartyMac has asked for this permission, i.e. the system prompt
    /// won't appear again and the user is sent to System Settings instead.
    func hasAsked(_ permission: Permission) -> Bool {
        UserDefaults.standard.bool(forKey: permission.askedKey)
    }

    /// For a stale entry: System Settings shows MartyMac as on, but macOS still
    /// reports it as off (common after reinstalling). Removes MartyMac's own entry
    /// so the permission can be asked for again from scratch.
    func reset(_ permission: Permission) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", permission.tccService, Bundle.main.bundleIdentifier ?? "local.mzmac.app"]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            Log.info("tccutil reset failed: \(error)")
        }
        UserDefaults.standard.removeObject(forKey: permission.askedKey)
        refresh()
        request(permission)
    }

    /// At the point of need: true if granted. Otherwise explains what's needed and
    /// offers to turn it on, then returns false (the action is retried by the user).
    func ensure(_ permission: Permission) -> Bool {
        refresh()
        if isGranted(permission) { return true }
        Log.info("\(permission.rawValue) missing; asking")
        explain(permission, message: "MartyMac needs \(permission.title) permission",
                detail: permission.purpose + " You can turn it on now in System Settings, or later in MartyMac Settings.")
        return false
    }

    /// When an action failed in a way that usually means the permission isn't
    /// really in effect (e.g. a stale entry after reinstalling).
    func explainFailure(_ permission: Permission) {
        refresh()
        explain(permission, message: "MartyMac couldn't use \(permission.title)",
                detail: permission.purpose + " If MartyMac is already on in System Settings, turn it off and "
                    + "on again, or use Reset in MartyMac Settings > Permissions.")
    }

    private func explain(_ permission: Permission, message: String, detail: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "Turn On…")
        alert.addButton(withTitle: "Not Now")
        // MartyMac has no Dock icon and macOS may decline to activate it (e.g. when
        // triggered by a hotkey from another app), so keep the alert above other
        // apps' windows rather than letting it open hidden behind them.
        alert.window.level = .floating
        if alert.runModal() == .alertFirstButtonReturn {
            if isGranted(permission), let url = permission.settingsURL {
                NSWorkspace.shared.open(url) // listed as on but not working: show it
            } else {
                request(permission)
            }
        }
    }

    /// Asks for a permission: the system prompt the first time, after that
    /// System Settings directly (macOS shows its prompt only once per app). Then
    /// watches for the change so the UI updates as soon as it's turned on.
    func request(_ permission: Permission) {
        refresh()
        guard !isGranted(permission) else { return }
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: permission.askedKey) {
            if let url = permission.settingsURL { NSWorkspace.shared.open(url) }
        } else {
            defaults.set(true, forKey: permission.askedKey)
            switch permission {
            case .screenRecording:
                _ = CGRequestScreenCaptureAccess()
            case .accessibility:
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
        }
        watch()
    }

    /// Polls for a couple of minutes after a request, since macOS doesn't announce
    /// Screen Recording changes.
    private func watch() {
        pollDeadline = Date().addingTimeInterval(120)
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let permissions = Permissions.shared
                permissions.refresh()
                if permissions.granted == Set(Permission.allCases) || Date() > permissions.pollDeadline {
                    permissions.pollTimer?.invalidate()
                    permissions.pollTimer = nil
                }
            }
        }
    }

    /// CGPreflightScreenCaptureAccess can keep returning false for the rest of the
    /// session after the permission is turned on, so also check what it unlocks:
    /// the titles of other apps' ordinary windows are only visible with Screen
    /// Recording. System processes (Dock, Window Server, permission prompts…) show
    /// their window names regardless, so only regular apps' normal windows count.
    private static func checkScreenRecording() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let regularApps = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID }
            .map(\.processIdentifier))
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        let visible = windows.first { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, regularApps.contains(pid),
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let name = window[kCGWindowName as String] as? String else { return false }
            return !name.isEmpty
        }
        if let visible {
            Log.info("screen recording: preflight says no, but window titles are visible (\(visible[kCGWindowOwnerName as String] ?? "?"))")
        }
        return visible != nil
    }
}
