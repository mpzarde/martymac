## What's new in 1.2

**GIF recordings.** While capturing (⇧⌘2), press **⌘G** to record the selected window or screen as an animated GIF instead of taking a screenshot. For a region, press ⌘G while dragging, then let go.

* A 3-2-1 countdown comes first, so you can get ready; ⌘G skips it. A red outline and a bar with the seconds left show what's being recorded.
* ⌘G again (in any app), **Stop** or ⇧⌘2 stops it. It stops by itself after 10 seconds, or 5, 15 or 30 as set in Settings. Esc throws it away.
* A window is recorded on its own, even where other windows cover it; a region or the whole screen is recorded as it is on screen, pointer included.
* The GIF goes to the clipboard and the history like a screenshot, and stays animated when pasted into Slack, Teams, Messages or a browser.

**Clipboard history:** **Save…** (⌘S) saves the selected image as a PNG, or a recording as a GIF. Recordings play in the preview; they can't be edited yet.

**Settings** is split into three tabs: General, Capture and Clipboard.

## Uninstall

Quit MartyMac from its menu bar icon, then drag it from Applications to the Trash. To remove your history and settings too, delete `~/Library/Application Support/MartyMac/` and `~/Library/Preferences/local.mzmac.app.plist`. See the [README](https://github.com/mpzarde/martymac#uninstall) for removing its permissions, or for `make uninstall` if you built it from source.
