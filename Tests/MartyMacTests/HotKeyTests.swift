import AppKit
import Carbon.HIToolbox
import Testing
@testable import MartyMac

private func keyDown(_ keyCode: Int, _ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters,
                     isARepeat: false, keyCode: UInt16(keyCode))!
}

@Suite("Hot keys")
struct HotKeyTests {
    @Test func plainKeyMatchesOnlyWithoutModifiers() {
        let f = HotKeySettings.defaultFullScreenKey
        #expect(f.matches(keyDown(kVK_ANSI_F, "f")))
        #expect(!f.matches(keyDown(kVK_ANSI_F, "f", .command)))
        #expect(!f.matches(keyDown(kVK_ANSI_F, "F", .shift)))
        #expect(!f.matches(keyDown(kVK_ANSI_G, "g")))
    }

    @Test func shortcutMatchesItsExactModifiers() {
        let key = HotKey.with(kVK_ANSI_2, [.command, .shift], "2")
        #expect(key.matches(keyDown(kVK_ANSI_2, "2", [.command, .shift])))
        #expect(!key.matches(keyDown(kVK_ANSI_2, "2", .command)))
        #expect(!key.matches(keyDown(kVK_ANSI_2, "2", [.command, .shift, .option])))
    }

    @Test func capsLockDoesNotGetInTheWay() {
        #expect(HotKeySettings.defaultFullScreenKey.matches(keyDown(kVK_ANSI_F, "F", .capsLock)))
    }

    @Test func displayUsesMacModifierOrder() {
        let key = HotKey.with(kVK_ANSI_K, [.command, .shift, .option, .control], "K")
        #expect(key.display == "⌃⌥⇧⌘K")
    }
}

@Suite("Shortcut settings")
@MainActor
final class HotKeySettingsTests {
    private let suite = "MartyMacTests.\(UUID().uuidString)"

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: suite)!
    }

    deinit {
        // Remove the test's settings file from ~/Library/Preferences.
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        let file = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Preferences/\(suite).plist")
        try? FileManager.default.removeItem(at: file)
    }

    @Test func startsWithTheDefaults() {
        let settings = HotKeySettings(defaults: defaults())
        #expect(settings.bindings[.capture] == HotKey.with(kVK_ANSI_2, [.command, .shift], "2"))
        #expect(settings.bindings[.history] == HotKey.with(kVK_ANSI_V, [.command, .shift], "V"))
        #expect(settings.fullScreenKey == HotKeySettings.defaultFullScreenKey)
    }

    @Test func changesSurviveARestart() {
        let store = defaults()
        let settings = HotKeySettings(defaults: store)
        let newKey = HotKey.with(kVK_ANSI_C, [.control, .shift], "C")
        settings.set(newKey, for: .capture)
        settings.setFullScreenKey(HotKey.with(kVK_Space, [], "Space"))

        let reloaded = HotKeySettings(defaults: store)
        #expect(reloaded.bindings[.capture] == newKey)
        #expect(reloaded.fullScreenKey == HotKey.with(kVK_Space, [], "Space"))
    }

    @Test func clearedShortcutsStayCleared() {
        let store = defaults()
        let settings = HotKeySettings(defaults: store)
        settings.set(nil, for: .history)
        settings.setFullScreenKey(nil)

        let reloaded = HotKeySettings(defaults: store)
        #expect(reloaded.bindings[.history] == nil)
        #expect(reloaded.fullScreenKey == nil)
    }

    @Test func recordKeyDefaultsToCommandGAndIsKept() {
        let store = defaults()
        let settings = HotKeySettings(defaults: store)
        #expect(settings.recordKey == HotKey.with(kVK_ANSI_G, [.command], "G"))
        let newKey = HotKey.with(kVK_ANSI_R, [.command, .option], "R")
        #expect(settings.setRecordKey(newKey))
        #expect(HotKeySettings(defaults: store).recordKey == newKey)
        settings.setRecordKey(nil)
        #expect(HotKeySettings(defaults: store).recordKey == nil)
    }

    @Test func recordKeyCantTakeAnotherShortcut() {
        let settings = HotKeySettings(defaults: defaults())
        #expect(!settings.setRecordKey(settings.bindings[.capture]))
        #expect(settings.recordKey == HotKeySettings.defaultRecordKey)
        settings.setFullScreenKey(HotKey.with(kVK_ANSI_F, [.command], "F"))
        #expect(!settings.setRecordKey(HotKey.with(kVK_ANSI_F, [.command], "F")))
        #expect(!settings.setFullScreenKey(HotKeySettings.defaultRecordKey))
    }

    @Test func aGlobalShortcutTakesTheRecordKey() {
        let settings = HotKeySettings(defaults: defaults())
        settings.set(HotKeySettings.defaultRecordKey, for: .history)
        #expect(settings.bindings[.history] == HotKeySettings.defaultRecordKey)
        #expect(settings.recordKey == nil)
    }

    @Test func aShortcutBelongsToOneAction() {
        let settings = HotKeySettings(defaults: defaults())
        let captureKey = settings.bindings[.capture]
        settings.set(captureKey, for: .history)
        #expect(settings.bindings[.history] == captureKey)
        #expect(settings.bindings[.capture] == nil)
    }
}
