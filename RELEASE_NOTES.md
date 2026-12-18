## What's new in 1.1

**One Capture action (⇧⌘2)** replaces Capture Region and Capture Window. It freezes the screen under the pointer, then:

* **Hover** highlights the window under the pointer; **click** (or Return) takes the whole window, even parts covered by other windows.
* **Scroll** (or Tab, ↑ ↓) steps back through the windows under the pointer and brings each one to the front, so a window hidden behind another can still be captured.
* **Drag** takes a region instead, including a window you've brought forward.
* **F** selects the whole screen; click, Return or F again takes it. The key can be changed in Settings.
* Esc or a right-click cancels. The pointer is a crosshair while picking.

**Clipboard history:** screenshots are named after what was captured (the window's app, Region or Screen), have a camera icon, and every item shows its date and time.

**Also:** a universal build for Apple silicon and Intel Macs, signed with a Developer ID and notarized by Apple.

## Install

Open `MartyMac-1.1.dmg` and drag **MartyMac** onto **Applications**. It's signed with a Developer ID and notarized by Apple. Requires macOS 15 Sequoia or later, on Apple silicon or Intel.

SHA-256: `2c41065f32a0ce204642cf2ff67e7e03a4f8f1edb4a549f880f4761036c4aac7`

## Uninstall

Quit MartyMac from its menu bar icon, then drag it from Applications to the Trash. To remove your history and settings too, delete `~/Library/Application Support/MartyMac/` and `~/Library/Preferences/local.mzmac.app.plist`. See the [README](https://github.com/mpzarde/martymac#uninstall) for removing its permissions, or for `make uninstall` if you built it from source.
