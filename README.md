# MartyMac

The app is called MartyMac; the repo and Swift package are `mzmac`.

A small native menu bar app that does three things:

1. **Clipboard history.** It keeps text and images you copy. The only setting is how many days to keep them.
2. **Screenshots** of a window, a region or the whole screen, all from one shortcut. They go straight to the clipboard, and into the history.
3. **Annotate images** with arrows, text, highlight and blur. This works on any image in the history, including screenshots.

There's no Dock icon, no onboarding and no cloud. It runs on macOS 15 Sequoia or later.

## Using it

| | Default shortcut | |
|---|---|---|
| Clipboard history | ⇧⌘V | Centered panel: large preview on top, thumbnails along the bottom |
| Capture | ⇧⌘2 | Freezes the screen under the pointer. Hover highlights a window: click to take the whole window (or the whole screen, if no window is under the pointer). Scroll (or Tab, ↑ ↓) to step back through the windows under the pointer: each is brought to the front, even if covered. Press F to select the whole screen, then click, press Return or press F again to take it (the key can be changed in Settings). Return also takes a highlighted window. Drag to take a region instead. Esc or a right-click cancels |

Both can be changed in **Settings** (menu bar icon > Settings…).

**In the history panel:**
* Each item shows where it came from and when. Screenshots have a camera icon and are named after what was captured: the window's app (e.g. Finder), Region or Screen
* Type to search: the list narrows to items whose text (or source app) contains what you typed
* `←` `→` (or `↑` `↓`) choose
* `↩` or a double-click pastes into the app you were in. Without Accessibility permission it only copies
* `⌘P`, or the **Pin** button, pins the item: pinned items are never aged out, trimmed or removed by Clear History
* `⌘E`, or a double-click on the preview, opens the image in the editor
* `⌘⌫` deletes the item; `⌘Z` brings it back
* `⎋` (Esc), or clicking outside, closes the panel

**After a screenshot,** a thumbnail appears in the bottom-right corner for about 6 seconds. The image is already on the clipboard. Click the thumbnail to annotate, or ignore it.

**In the editor:**
* Tools: **Arrow**, **Text**, **Highlight** and **Blur** (⌘1–⌘4). **Color** sets the mark color (yellow to start); the ▾ beside **Arrow** sets how thick new arrows are (Thin, Medium, Thick).
* Drag on the image to draw an arrow, highlight or blur. With Text, click where the text should go, type, then press Return.
* ⌘Z / ⇧⌘Z undo and redo.
* **Done** (Return, or ⌘↩) copies the annotated image to the clipboard and closes. While typing text, Return finishes the text instead. **Copy** (⇧⌘C) copies and keeps the editor open. **Save…** (⌘S) writes a PNG.
* **Cancel** (Esc) closes the editor without copying. While typing text, Esc discards that text instead. Closing with annotations you haven't copied or saved (Esc, ⌘W or the close button) asks first.
* Annotated images are added to the history as new items, so the original is kept.

**Settings:**
* Keep items for 1, 3, 7 (default), 14, 30 or 90 days, or forever. Pinned items are always kept.
* The three shortcuts.
* Open at Login.
* See and turn on permissions (Screen Recording, Accessibility) in one place. Changes made in System Settings show up straight away.

## Build and install

You need Xcode 16+ (or its Command Line Tools) on macOS 15+.

```bash
git clone git@github.com:mpzarde/mzmac.git ~/projects/mzmac
cd ~/projects/mzmac
./scripts/build-app.sh --install     # builds MartyMac.app, copies to /Applications, launches
```

On first use macOS will ask for:

* **Screen Recording**, on the first screenshot. MartyMac explains why, then shows macOS's prompt. Allow it, then take the screenshot again.
* **Accessibility**, optional, to paste on ↩.

Both are listed under Settings > Permissions with a **Turn On…** button. The first time, it shows macOS's own prompt; after that (macOS prompts only once per app) it opens the right page in System Settings. MartyMac notices the change by itself.

With an ad-hoc signature, macOS can treat every rebuild as a new app and ask again. Signing with an Apple Development certificate avoids that. The build script picks the certificate from, in order:

1. `CODESIGN_IDENTITY` in the environment
2. `CODESIGN_IDENTITY` in `.env` (gitignored; see `.env.example`)
3. a prompt listing your certificates, when run in a terminal. It can save your choice to `.env`

Otherwise it signs ad-hoc.

## Release

`scripts/release.sh` builds a universal app signed with a Developer ID, notarizes and staples it, packages it in a notarized DMG, and checks both with Gatekeeper. With `--publish` it also creates the GitHub release `v<version>` from a clean, pushed `main`, using `RELEASE_NOTES.md` for the notes. `--publish-only` creates that release from the DMG already in `build/`, without building or notarizing again. It needs a Developer ID Application certificate and a `notarytool` keychain profile, both named in `.env` (see `.env.example` and the comment at the top of the script).

## Uninstall

```bash
./scripts/uninstall.sh              # quits it, deletes the app, history, settings and permissions
./scripts/uninstall.sh --keep-data  # same, but keeps history and settings
```

If you turned on Open at Login, also check System Settings > General > Login Items.

## How it works

* **Clipboard:** polls `NSPasteboard` every 0.4 s, since macOS has no change notification. It skips items that password managers mark as concealed or transient, and it skips Finder file copies. Duplicates move to the top instead of being stored twice. Up to 1,000 items are kept, in `~/Library/Application Support/MartyMac/` (`index.json` plus a PNG per image).
* **Screenshots:** ScreenCaptureKit takes a snapshot of the display under the pointer, without the pointer. A full-screen overlay shows that frozen image, highlights the window under the cursor (from `CGWindowListCopyWindowInfo`) and switches to a region on drag. Each window is also captured on its own in the background, so scrolling can draw a window above the ones covering it; clicking saves that unobscured image. A region is cropped from what was shown, raised window included, at full Retina resolution. The PNG keeps its DPI, so it pastes at the right size.
* **Hotkeys:** uses Carbon `RegisterEventHotKey`, which works everywhere without extra permissions. If another app already owns a shortcut, Settings shows a ⚠︎ next to it.
* **Editor:** marks are stored in image pixels and redrawn live with SwiftUI `Canvas`. Export flattens them with Core Graphics. Blur pixelates the area, and the pixelation is baked into the exported image.

```
Sources/mzmac/
  App/         MzMacApp (menu bar + Settings scenes), AppController (wiring)
  Clipboard/   ClipItem, HistoryStore (disk), ClipboardMonitor (polling)
  Capture/     ScreenCapture, CaptureOverlay (frozen-screen picker), CaptureThumbnail (corner preview)
  History/     HistoryPanel (centered panel, keyboard handling)
  Editor/      Annotation, Renderer, EditorModel, EditorView, EditorWindowController
  HotKeys/     HotKeys (model + Carbon), HotKeyRecorder (Settings control)
  Settings/    SettingsView
  Support/     ImageUtil, Paster (⌘V via CGEvent), Panels
Tests/mzmacTests/   unit tests (swift test)
```

## Icon

`packaging/AppIcon.icns` (app icon) and `packaging/MenuBarIcon*.png` (menu bar template) are generated by `scripts/make-icons.py` (needs Pillow). To change the artwork, edit the script, run it and commit the outputs. `packaging/AppIcon-1024.png` is the full-size preview.

## Development

```bash
swift build && .build/debug/mzmac
```

Running the bare binary works for quick tests, but macOS permissions then attach to Terminal. Use `build-app.sh` for real use.

```bash
swift test
```

The tests (`Tests/mzmacTests`, Swift Testing) cover the logic that doesn't need a screen: which windows can be picked and the scroll order through them, point-to-pixel cropping and drawing a raised window, how captures are named, shortcut matching and saved settings, and the history store (duplicates, pruning, pinning, undoing a delete, older history files). The capture overlay itself, ScreenCaptureKit and permissions need a real screen, so check those by hand.
