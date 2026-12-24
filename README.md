# MartyMac

A small native menu bar app for macOS that keeps a clipboard history, takes screenshots and annotates images. There's no Dock icon, no onboarding and no cloud.

**[Download MartyMac 1.2](https://github.com/mpzarde/martymac/releases/tag/v1.2)** · macOS 15 Sequoia or later · Apple silicon and Intel · signed with a Developer ID and notarized by Apple

![The clipboard history panel, showing a screenshot of a Safari window](docs/images/clipboard-history.png)

## Features

* **Clipboard history.** Keeps the text and images you copy, searchable and in one panel (⇧⌘V). Paste any item back into the app you were in, pin the ones you want to keep, and choose how many days to keep the rest. Password manager entries are skipped.
* **Screenshots** of a window, a region or the whole screen, all from one shortcut (⇧⌘2). The screen freezes while you pick, and a window can be taken whole even when other windows cover it. Screenshots go straight to the clipboard and into the history.
* **GIF recordings** of the same, up to 10 seconds (or 5, 15 or 30): press ⌘G while picking. They go to the clipboard and the history like screenshots, and paste as animated GIFs.
* **No clutter.** Screenshots and recordings aren't saved to your Desktop: they live in the history and age out with everything else after 7 days (or 1, 3, 14, 30 or 90, or never), unless you pin them. Save the ones you want to keep as files.
* **Annotation.** Arrows, text, highlights and blur, on a screenshot or any image in the history. The result goes to the clipboard, or saves as a PNG, and the original is kept.

## Install

1. Download `MartyMac-1.2.dmg` from the [1.2 release](https://github.com/mpzarde/martymac/releases/tag/v1.2).
2. Open it and drag **MartyMac** onto **Applications**.
3. Open MartyMac from Applications. Its icon appears in the menu bar; there's no window.

On first use macOS asks for two permissions:

* **Screen Recording**, on the first screenshot. MartyMac explains why, then shows macOS's prompt. Allow it, then take the screenshot again.
* **Accessibility**, optional, so ↩ in the history pastes the item. Without it, ↩ only copies.

Both are listed in Settings > Permissions with a **Turn On…** button. The first time, it shows macOS's own prompt; after that (macOS prompts only once per app) it opens the right page in System Settings. MartyMac notices the change by itself.

To start it with your Mac, turn on **Open at Login** in Settings.

## Using it

Everything is in the menu bar icon: **Clipboard History**, **Capture**, **Settings…**, **About** and **Quit**. Day to day, use the shortcuts:

| | Default shortcut |
|---|---|
| Clipboard history | ⇧⌘V |
| Capture | ⇧⌘2 |

Both can be changed in **Settings**.

### Capture

⇧⌘2 freezes the screen under the pointer, and the pointer turns into a crosshair. Then:

* **Hover** highlights the window under the pointer. **Click** (or Return) takes the whole window, even parts covered by other windows. With no window under the pointer, a click takes the whole screen.
* **Scroll** (or Tab, ↑ ↓) steps back through the windows under the pointer and brings each to the front, so a window hidden behind another can still be picked.
* **Drag** takes a region instead, including a window you've brought forward.
* **F** selects the whole screen; click, Return or F again takes it. The key can be changed in Settings.
* **⌘G** records a GIF of what's selected instead. To record a region, press ⌘G while dragging, before letting go. See [Recording a GIF](#recording-a-gif).
* **Esc** or a right-click cancels.

A thumbnail then appears in the bottom-right corner for about 6 seconds. The image is already on the clipboard. Click the thumbnail to annotate it, or ignore it.

#### Recording a GIF

While picking, press **⌘G** to record the highlighted window (or the whole screen, with no window under the pointer or after **F**). For a region, drag it and press ⌘G before letting go; the outline turns red, and recording starts when you release. A window is recorded on its own, even where other windows cover it; a region or the whole screen is recorded as it is on screen, pointer included.

A red outline marks what's being recorded. A 3-2-1 countdown comes first, so you can get ready (⌘G skips it; Settings can turn it off), then a bar shows the seconds left.

* **⌘G** again (in any app), **Stop**, or ⇧⌘2 stops and keeps the GIF. Recording stops by itself after 10 seconds; Settings can make that 5, 15 or 30.
* **Esc** or the ✕ throws the recording away, or cancels it during the countdown.

The GIF goes to the clipboard as a file, so it stays animated when pasted into Slack, Messages, Mail or a browser, and into the history. Click its thumbnail to see it there. GIFs are recorded at one pixel per point (at most 1,280 pixels wide or tall) and up to 15 frames per second, only when something changes. ⌘G can be changed in Settings.

### Clipboard history

⇧⌘V opens a centered panel: a large preview on top, thumbnails along the bottom.

* Each item shows where it came from and when. Screenshots have a camera icon and are named after what was captured: the window's app (e.g. Finder), Region or Screen.
* Type to search: the list narrows to items whose text (or source app) contains what you typed.
* `←` `→` (or `↑` `↓`) choose.
* `↩` or a double-click pastes into the app you were in. Without Accessibility permission it only copies.
* `⌘P`, or the **Pin** button, pins the item: pinned items are never aged out, trimmed or removed by Clear History.
* `⌘E`, or a double-click on the preview, opens the image in the editor. GIF recordings can't be edited yet.
* `⌘S`, or the **Save…** button, saves the image as a PNG, or a recording as a GIF.
* `⌘⌫` deletes the item; `⌘Z` brings it back.
* `⎋` (Esc), or clicking outside, closes the panel.

### Editor

![A screenshot annotated in MartyMac: an arrow and text point at the search bar, and the browser's profile and bookmarks are blurred](docs/images/annotated.png)

* Tools: **Arrow**, **Text**, **Highlight** and **Blur** (⌘1–⌘4). **Color** sets the mark color (yellow to start); the ▾ beside **Arrow** sets how thick new arrows are (Thin, Medium, Thick).
* Drag on the image to draw an arrow, highlight or blur. With Text, click where the text should go, type, then press Return.
* ⌘Z / ⇧⌘Z undo and redo.
* **Done** (Return, or ⌘↩) copies the annotated image to the clipboard and closes. While typing text, Return finishes the text instead. **Copy** (⇧⌘C) copies and keeps the editor open. **Save…** (⌘S) writes a PNG.
* **Cancel** (Esc) closes the editor without copying. While typing text, Esc discards that text instead. Closing with annotations you haven't copied or saved (Esc, ⌘W or the close button) asks first.
* Annotated images are added to the history as new items, so the original is kept.

### Settings

<img src="docs/images/settings.png" width="420" alt="MartyMac Settings, Capture tab: the Capture and full-screen shortcuts, and for GIF recordings the record shortcut, the countdown and how long a recording can be">

<img src="docs/images/settings-general.png" width="300" alt="Settings, General tab: Screen Recording and Accessibility permissions, and Open at Login"> <img src="docs/images/settings-clipboard.png" width="300" alt="Settings, Clipboard tab: the history shortcut, how long to keep items, and Clear History">

Three tabs:

* **General:** permissions (Screen Recording, Accessibility), all in one place, and Open at Login. Changes made in System Settings show up straight away.
* **Capture:** the Capture shortcut and the full-screen key used while capturing; for GIF recordings, the record shortcut (⌘G), the 3-2-1 countdown (on by default), and how long a recording can be: 5, 10 (default), 15 or 30 seconds.
* **Clipboard:** the history shortcut, and how long to keep items: 1, 3, 7 (default), 14, 30 or 90 days, or forever. Pinned items are always kept. **Clear History…** removes everything that isn't pinned.

## Uninstall

### If you installed from the DMG

1. Quit MartyMac from its menu bar icon (**Quit**).
2. Drag **MartyMac** from Applications to the Trash.
3. To remove your clipboard history and settings too, delete these in Finder (⇧⌘G, then paste the path):
   * `~/Library/Application Support/MartyMac/`, the history
   * `~/Library/Preferences/local.mzmac.app.plist`, the settings
4. Optionally, remove its permissions: in System Settings > Privacy & Security, open **Screen & System Audio Recording** and **Accessibility**, select MartyMac and click **−**.

If you turned on Open at Login and MartyMac still shows in System Settings > General > Login Items, turn it off there; macOS drops the entry once it notices the app is gone.

### If you built it from source

From your clone of this repo, one command does all of the above, permissions included:

```bash
make uninstall              # quits it, deletes the app, history, settings and permissions
make uninstall KEEP_DATA=1  # same, but keeps history and settings
```

This also works for a copy installed from the DMG, as long as it's in /Applications.

## Build from source

You need Xcode 16+ on macOS 15+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The Xcode project is generated from `project.yml` and isn't committed; every `make` task that builds regenerates it. `make` on its own lists the tasks.

```bash
git clone https://github.com/mpzarde/martymac.git
cd martymac
make install     # builds MartyMac.app, copies to /Applications, launches
```

With an ad-hoc signature, macOS can treat every rebuild as a new app and ask for permissions again. Signing with an Apple Development certificate avoids that. `make` picks the certificate when it generates the project (`scripts/sign-identity.sh`), from, in order:

1. `CODESIGN_IDENTITY` in the environment
2. `CODESIGN_IDENTITY` in `.env` (gitignored; see `.env.example`)
3. a prompt listing your certificates, when run in a terminal. It can save your choice to `.env`

Otherwise it signs ad-hoc. Put your team ID in `.env` too, as `DEVELOPMENT_TEAM` (see `.env.example`), so the project opens in Xcode with your team set.

## Release

`make dmg` (`scripts/release.sh`) builds a universal app signed with a Developer ID, notarizes and staples it, packages it in a notarized DMG, and checks both with Gatekeeper. `make release` also creates the GitHub release `v<version>` from a clean, pushed `main`, using `RELEASE_NOTES.md` for the notes. `make publish` creates that release from the DMG already in `build/`, without building or notarizing again. It needs a Developer ID Application certificate and a `notarytool` keychain profile, both named in `.env` (see `.env.example` and the comment at the top of the script).

The login keychain is locked over SSH, so a headless build Mac needs its own: run `scripts/setup-build-keychain.sh DeveloperID.p12` there once. It puts the certificate and notary credentials in a separate keychain that `make dmg` unlocks while it builds. The password is kept in a file only you can read, so anyone with access to your account on that Mac can sign as you.

## How it works

* **Clipboard:** polls `NSPasteboard` every 0.4 s, since macOS has no change notification. It skips items that password managers mark as concealed or transient, and it skips Finder file copies. Duplicates move to the top instead of being stored twice. Up to 1,000 items are kept, in `~/Library/Application Support/MartyMac/` (`index.json` plus a PNG per image, or a GIF per recording).
* **Screenshots:** ScreenCaptureKit takes a snapshot of the display under the pointer, without the pointer. A full-screen overlay shows that frozen image, highlights the window under the cursor (from `CGWindowListCopyWindowInfo`) and switches to a region on drag. Each window is also captured on its own in the background, so scrolling can draw a window above the ones covering it; clicking saves that unobscured image. A region is cropped from what was shown, raised window included, at full Retina resolution. The PNG keeps its DPI, so it pastes at the right size.
* **GIF recordings:** an `SCStream` delivers frames when the screen changes, at most 15 a second. ImageIO's own GIF writer holds every frame until the end (gigabytes for 30 seconds), so MartyMac has ImageIO encode one frame at a time and splices the frames into the file as they come (`GIFWriter`). Each frame after the first holds only the rectangle that changed, which keeps memory flat and files small.
* **Hotkeys:** uses Carbon `RegisterEventHotKey`, which works everywhere without extra permissions. If another app already owns a shortcut, Settings shows a ⚠︎ next to it.
* **Editor:** marks are stored in image pixels and redrawn live with SwiftUI `Canvas`. Export flattens them with Core Graphics. Blur pixelates the area, and the pixelation is baked into the exported image.

```
Sources/MartyMac/
  App/         MartyMacApp (menu bar + Settings scenes), AppController (wiring)
  Clipboard/   ClipItem, HistoryStore (disk), ClipboardMonitor (polling)
  Capture/     ScreenCapture, CaptureOverlay (frozen-screen picker), CaptureThumbnail (corner preview)
  History/     HistoryPanel (centered panel, keyboard handling)
  Editor/      Annotation, Renderer, EditorModel, EditorView, EditorWindowController
  HotKeys/     HotKeys (model + Carbon), HotKeyRecorder (Settings control)
  Settings/    SettingsView
  Support/     ImageUtil, Paster (⌘V via CGEvent), Panels
Tests/MartyMacTests/  unit tests (make test)
project.yml           XcodeGen spec: targets, settings, version (MARKETING_VERSION)
Makefile              every task: build, test, install, icons, release, uninstall
```

## Icon

`packaging/AppIcon.icns` (app icon) and `packaging/MenuBarIcon*.png` (menu bar template) are generated by `make icons` (`scripts/make-icons.py`, needs Pillow). To change the artwork, edit the script, run it and commit the outputs. `packaging/AppIcon-1024.png` is the full-size preview.

`docs/social-preview.png`, the image GitHub shows when the repo is linked, is drawn by `make social` (`scripts/make-social-preview.py`, needs Pillow) from the app icon and the history screenshot. GitHub has no API for it: upload it in the repo's Settings > General > Social preview.

## Development

```bash
make run     # debug build; quits any running MartyMac and launches the build
make xcode   # generate the project and open it in Xcode
make test
```

The version is `MARKETING_VERSION` in `project.yml`. Add or move source files freely: the project is regenerated from the folders on every `make` task (after a change, run `make project` if Xcode is open).

The tests (`Tests/MartyMacTests`, Swift Testing) cover the logic that doesn't need a screen: which windows can be picked and the scroll order through them, point-to-pixel cropping and drawing a raised window, how captures are named, shortcut matching and saved settings, and the history store (duplicates, pruning, pinning, undoing a delete, older history files). They run inside the app, which starts bare under tests (no menu bar item, hotkeys or history). The capture overlay itself, ScreenCaptureKit and permissions need a real screen, so check those by hand.

## License

MIT. See [LICENSE](LICENSE).
