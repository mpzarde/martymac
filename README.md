# mzmac

A small native menu bar app that does three things:

1. **Clipboard history.** It keeps text and images you copy. The only setting is how many days to keep them.
2. **Screenshots** of a region or a window. They go straight to the clipboard, and into the history.
3. **Annotate images** with arrows, text, highlight and blur. This works on any image in the history, including screenshots.

There's no Dock icon, no onboarding and no cloud. It runs on macOS 15 Sequoia or later.

## Using it

| | Default shortcut | |
|---|---|---|
| Clipboard history | ⇧⌘V | Centered panel: large preview on top, thumbnails along the bottom |
| Capture region | ⇧⌘2 | Drag a rectangle. Esc cancels |
| Capture window | ⇧⌘1 | Click a window (it's captured with its shadow) |

All three can be changed in **Settings** (menu bar icon > Settings…).

**In the history panel:**
* `←` `→` (or `↑` `↓`) choose
* `↩` or a double-click pastes into the app you were in. Without Accessibility permission it only copies
* `E`, or a double-click on the preview, opens the image in the editor
* `⌫` deletes the item
* `esc`, or clicking outside, closes the panel

**After a screenshot,** a thumbnail appears in the bottom-right corner for about 6 seconds. The image is already on the clipboard. Click the thumbnail to annotate, or ignore it.

**In the editor:**
* Tools: **Arrow**, **Text**, **Highlight** and **Blur** (⌘1–⌘4), plus a few colors.
* Drag on the image to draw an arrow, highlight or blur. With Text, click where the text should go, type, then press Return.
* ⌘Z / ⇧⌘Z undo and redo.
* **Done** (⌘↩) copies the annotated image to the clipboard and closes. **Copy** (⇧⌘C) copies and keeps the editor open. **Save…** (⌘S) writes a PNG.
* Annotated images are added to the history as new items, so the original is kept.

**Settings:**
* Keep items for 1, 3, 7 (default), 14, 30 or 90 days, or forever.
* The three shortcuts.
* Launch at login.
* Grant Accessibility, which is needed to paste directly into the app you were in.

## Build and install

You need Xcode 16+ (or its Command Line Tools) on macOS 15+.

```bash
git clone git@github.com:mpzarde/mzmac.git ~/projects/mzmac
cd ~/projects/mzmac
./scripts/build-app.sh --install     # builds, copies to /Applications, launches
```

On first use macOS will ask for:

* **Screen Recording**, on the first screenshot. Allow it in System Settings > Privacy & Security > Screen & System Audio Recording, then take the screenshot again. macOS may want mzmac relaunched.
* **Accessibility**, optional, to paste on ↩. Use Settings > "Grant Accessibility…".

With the default ad-hoc signature, macOS can treat every rebuild as a new app and ask again. If you have an Apple Development certificate, avoid that with:

```bash
CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./scripts/build-app.sh --install
```

## How it works

* **Clipboard:** polls `NSPasteboard` every 0.4 s, since macOS has no change notification. It skips items that password managers mark as concealed or transient, and it skips Finder file copies. Duplicates move to the top instead of being stored twice. Up to 1,000 items are kept, in `~/Library/Application Support/mzmac/` (`index.json` plus a PNG per image).
* **Screenshots:** runs macOS's built-in `/usr/sbin/screencapture -i` in region-only or window-only mode. You get the system's familiar selection UI, multi-display support and Retina handling for free. The PNG keeps its DPI, so it pastes at the right size.
* **Hotkeys:** uses Carbon `RegisterEventHotKey`, which works everywhere without extra permissions. If another app already owns a shortcut, Settings shows a ⚠︎ next to it.
* **Editor:** marks are stored in image pixels and redrawn live with SwiftUI `Canvas`. Export flattens them with Core Graphics. Blur pixelates the area, and the pixelation is baked into the exported image.

```
Sources/mzmac/
  App/         MzMacApp (menu bar + Settings scenes), AppController (wiring)
  Clipboard/   ClipItem, HistoryStore (disk), ClipboardMonitor (polling)
  Capture/     ScreenCapture (screencapture), CaptureThumbnail (corner preview)
  History/     HistoryPanel (centered panel, keyboard handling)
  Editor/      Annotation, Renderer, EditorModel, EditorView, EditorWindowController
  HotKeys/     HotKeys (model + Carbon), HotKeyRecorder (Settings control)
  Settings/    SettingsView
  Support/     ImageUtil, Paster (⌘V via CGEvent), Panels
```

## Development

```bash
swift build && .build/debug/mzmac
```

Running the bare binary works for quick tests, but macOS permissions then attach to Terminal. Use `build-app.sh` for real use.
