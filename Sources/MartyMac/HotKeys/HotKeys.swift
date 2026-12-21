import AppKit
import Carbon.HIToolbox
import SwiftUI

enum HotKeyAction: String, CaseIterable, Identifiable {
    case history, capture

    var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return "Clipboard history"
        case .capture: return "Capture"
        }
    }

    var carbonID: UInt32 {
        switch self {
        case .history: return 1
        case .capture: return 4
        }
    }
}

struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt   // NSEvent.ModifierFlags raw value
    var key: String       // display name of the key, e.g. "V"

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var display: String {
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + key
    }

    var carbonModifiers: UInt32 {
        var result = 0
        if flags.contains(.command) { result |= cmdKey }
        if flags.contains(.shift) { result |= shiftKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.control) { result |= controlKey }
        return UInt32(result)
    }

    static func make(from event: NSEvent) -> HotKey {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        return HotKey(keyCode: UInt32(event.keyCode), modifiers: flags.rawValue, key: keyName(for: event))
    }

    private static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    private static func keyName(for event: NSEvent) -> String {
        if let name = specialKeys[Int(event.keyCode)] { return name }
        let characters = event.characters(byApplyingModifiers: []) ?? ""
        return characters.isEmpty ? "#\(event.keyCode)" : characters.uppercased()
    }

    /// The same shortcut as SwiftUI sees it, for showing in menus. Nil for keys
    /// SwiftUI can't express.
    var keyboardShortcut: KeyboardShortcut? {
        var modifiers: SwiftUI.EventModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        let special: [Int: KeyEquivalent] = [
            kVK_Space: .space, kVK_Return: .return, kVK_Tab: .tab, kVK_Delete: .delete,
            kVK_ForwardDelete: .deleteForward, kVK_LeftArrow: .leftArrow, kVK_RightArrow: .rightArrow,
            kVK_UpArrow: .upArrow, kVK_DownArrow: .downArrow, kVK_Home: .home, kVK_End: .end,
            kVK_PageUp: .pageUp, kVK_PageDown: .pageDown,
        ]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
                            kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        let code = Int(keyCode)
        if let key = special[code] { return KeyboardShortcut(key, modifiers: modifiers) }
        if let n = functionKeys.firstIndex(of: code), let scalar = UnicodeScalar(NSF1FunctionKey + n) {
            return KeyboardShortcut(KeyEquivalent(Character(scalar)), modifiers: modifiers)
        }
        guard key.count == 1, let character = key.lowercased().first else { return nil }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: modifiers)
    }

    /// True when the event is this key with exactly these modifiers.
    func matches(_ event: NSEvent) -> Bool {
        let pressed = event.modifierFlags.intersection([.command, .option, .control, .shift])
        return UInt32(event.keyCode) == keyCode && pressed.rawValue == modifiers
    }

    static func with(_ keyCode: Int, _ flags: NSEvent.ModifierFlags, _ key: String) -> HotKey {
        HotKey(keyCode: UInt32(keyCode), modifiers: flags.rawValue, key: key)
    }
}

/// The shortcut bindings, persisted in UserDefaults.
@MainActor
final class HotKeySettings: ObservableObject {
    @Published private(set) var bindings: [HotKeyAction: HotKey] = [:]
    /// Actions whose shortcut couldn't be registered (usually taken by another app).
    @Published var conflicts: Set<HotKeyAction> = []
    var onChange: (() -> Void)?

    /// Pressed while capturing, takes the whole screen. Not a global shortcut, so
    /// it can be a plain key.
    @Published private(set) var fullScreenKey: HotKey?
    static let defaultFullScreenKey = HotKey.with(kVK_ANSI_F, [], "F")
    private static let fullScreenDefaultsKey = "captureKey.fullScreen"

    /// Pressed while capturing, records a GIF of the selection; pressed again
    /// while recording (in any app), stops. Needs a modifier, since it's a
    /// global shortcut while recording.
    @Published private(set) var recordKey: HotKey?
    static let defaultRecordKey = HotKey.with(kVK_ANSI_G, [.command], "G")
    private static let recordDefaultsKey = "captureKey.record"

    static let defaults: [HotKeyAction: HotKey] = [
        .history: .with(kVK_ANSI_V, [.command, .shift], "V"),
        .capture: .with(kVK_ANSI_2, [.command, .shift], "2"),
    ]

    private static func defaultsKey(_ action: HotKeyAction) -> String { "hotkey.\(action.rawValue)" }
    private static let disabledMarker = "none"

    private let store: UserDefaults

    init(defaults: UserDefaults = .standard) {
        store = defaults
        for action in HotKeyAction.allCases {
            let key = Self.defaultsKey(action)
            if defaults.string(forKey: key) == Self.disabledMarker { continue }
            if let data = defaults.data(forKey: key), let hotKey = try? JSONDecoder().decode(HotKey.self, from: data) {
                bindings[action] = hotKey
            } else {
                bindings[action] = Self.defaults[action]
            }
        }

        fullScreenKey = Self.load(Self.fullScreenDefaultsKey, from: defaults, default: Self.defaultFullScreenKey)
        recordKey = Self.load(Self.recordDefaultsKey, from: defaults, default: Self.defaultRecordKey)
    }

    private static func load(_ key: String, from defaults: UserDefaults, default fallback: HotKey) -> HotKey? {
        if defaults.string(forKey: key) == disabledMarker { return nil }
        if let data = defaults.data(forKey: key), let hotKey = try? JSONDecoder().decode(HotKey.self, from: data) {
            return hotKey
        }
        return fallback
    }

    private func save(_ hotKey: HotKey?, as key: String) {
        if let hotKey, let data = try? JSONEncoder().encode(hotKey) {
            store.set(data, forKey: key)
        } else {
            store.set(Self.disabledMarker, forKey: key)
        }
    }

    /// False (and nothing changes) if another shortcut already uses this key.
    @discardableResult
    func setFullScreenKey(_ hotKey: HotKey?) -> Bool {
        if let hotKey, hotKey == recordKey || bindings.values.contains(hotKey) { return false }
        fullScreenKey = hotKey
        save(hotKey, as: Self.fullScreenDefaultsKey)
        return true
    }

    /// False (and nothing changes) if another shortcut already uses this key.
    @discardableResult
    func setRecordKey(_ hotKey: HotKey?) -> Bool {
        if let hotKey, hotKey == fullScreenKey || bindings.values.contains(hotKey) { return false }
        recordKey = hotKey
        save(hotKey, as: Self.recordDefaultsKey)
        return true
    }

    /// Sets (or with nil, clears) a binding. A shortcut can only belong to one action,
    /// so one taken from another action (or from capturing) is removed there.
    func set(_ hotKey: HotKey?, for action: HotKeyAction) {
        if let hotKey {
            for (other, existing) in bindings where other != action && existing == hotKey {
                bindings[other] = nil
                persist(other)
            }
            if recordKey == hotKey { setRecordKey(nil) }
            if fullScreenKey == hotKey { setFullScreenKey(nil) }
        }
        bindings[action] = hotKey
        persist(action)
        onChange?()
    }

    private func persist(_ action: HotKeyAction) {
        save(bindings[action], as: Self.defaultsKey(action))
    }
}

/// Global shortcuts via Carbon's RegisterEventHotKey: works system-wide without
/// Accessibility or Input Monitoring permission.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false
    private static let signature: OSType = 0x4D5A_4D43 // 'MZMC'

    @discardableResult
    func register(id: UInt32, hotKey: HotKey, handler: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(hotKey.keyCode, hotKey.carbonModifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        handlers[id] = handler
        return true
    }

    func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    func unregisterAll() {
        for id in Array(refs.keys) { unregister(id: id) }
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr {
                let id = hotKeyID.id
                DispatchQueue.main.async { HotKeyCenter.shared.fire(id) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
