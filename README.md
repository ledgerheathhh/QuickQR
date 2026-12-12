# QuickQR

A native macOS menu bar app for generating and reading QR codes with SwiftUI, AppKit, Core Image, and Vision.

## Usage

1. After building from source as described below, double-click `dist/QuickQR.app`, or drag it into "Applications" and open it. If an older 「轻码」 build is installed, quit the old app first, then use the new version.
2. Click the QR code icon in the menu bar at the top of the screen, and enter text or a link, or click "Paste".
3. The QR code updates automatically a moment after you stop typing; click "Copy Image" or "Save PNG". The previous preview stays visible during an update, while export is disabled until the new code is ready. Click the code to open a resizable preview, and press Esc or ⌘W to close it.
4. Click the history button in the header to reopen any of the latest 20 generated items, search their text or links, or delete records you no longer need. Search ignores letter case; clear the search to show all items again. History timestamps show a fixed date and time to the minute. A deleted item can be restored using "Undo" for five seconds; clearing all history requires confirmation. Copying or saving successfully records the exported content immediately.
5. Click outside the popover to dismiss it; the content is kept until you quit the app. Right-click the menu bar icon to quit.

To read a QR code, open **Scan** and click **Choose Image**. The imported image and decoded text appear together. Click **Copy Text** to copy the full result. QuickQR scales images to a maximum of 2,048 pixels on the longest side for recognition. If the code is small within a large image or the image contains multiple codes, crop it to the one you want to read.

QuickQR starts in English. Use **More Options → Language** to switch between English and Simplified Chinese. QuickQR remembers your choice.

The app shows no Dock icon. Generation and recognition run offline, and the 20-item generation history stays in the current macOS user's local preferences. The app reads the clipboard only when you click Paste or use the system paste shortcut. Input preserves original line breaks and leading/trailing spaces, and blank content produces no QR code.

The Paste button replaces the whole input and is labeled "Paste & Replace" when text is present. ⌘V inserts at the cursor or replaces the selection. Clearing the input and replacing it with the button can both be undone with ⌘Z. The byte counter warns near the limit and reports the excess when the input is too long.

Keyboard shortcuts are available while the popover is open:

| Action | Shortcut |
| --- | --- |
| Paste text | ⌘V |
| Select all text | ⌘A |
| Undo input editing, clearing, or replacement | ⌘Z |
| Copy QR code image | ⇧⌘C |
| Save PNG | ⌘S |
| Close enlarged preview | Esc / ⌘W |
| Quit | ⌘Q |

If you want the app to launch at login, you can add it to macOS "Login Items" yourself. This version does not modify system login items.

## Output and limits

- UTF-8 text, up to 2,000 bytes; Chinese characters and emoji usually occupy multiple bytes.
- The PNG uses black modules, a white background, a four-module quiet zone, and M-level error correction; it is scaled by integer factors, so the output side length varies with the content and is usually close to 1,024 pixels.
- The longer the content, the denser the QR code; when scanning longer content, it is advisable to save the image and zoom in.
- The bundled app is a Universal build: the same app contains both Apple Silicon (arm64) and Intel (x86_64) architectures, and the deployment target for both is macOS 13.0 or later; the actual runtime verification is as recorded at the end of this document.
- The app uses a local ad-hoc signature, with no Developer ID signing or Apple notarization. It is suitable for local use; public distribution requires formal signing, notarization, and additional testing on target systems.

## Running in Xcode

The repository already contains `QuickQR.xcodeproj` and a shared scheme. Double-click `QuickQR.xcodeproj`, select the `QuickQR` scheme and `My Mac`, and press `⌘R` to run.

After launching, no ordinary window appears; the QR code icon appears in the macOS menu bar. Click the icon to open the popover; press `⌘.` to stop running. Press `⌘U` to run the default unit tests.

The project uses macOS 13.0 as its minimum deployment version and requires no third-party dependencies or Apple Developer Team. Xcode will run it with a local ad-hoc signature; if Xcode asks you to choose a Team, you can turn off automatic signing under Target → Signing & Capabilities, or keep the local ad-hoc signing settings.

## Building from the command line

After installing Apple Command Line Tools or Xcode, run the following in the source directory:

```sh
bash build.sh
```

The build script compiles arm64 and x86_64 separately, then uses `lipo` to merge them into `dist/QuickQR.app`, copies the fixed app icon, and signs it. Keep the matching `QuickQR-arm64.dSYM` and `QuickQR-x86_64.dSYM` from each release for crash symbolication. Distribute only the app. You can pass in an output directory:

```sh
bash build.sh /path/to/output
```

The script uses the Apple SDK and the Swift compiler; when `/Applications/Xcode.app` is installed, it prefers the Swift toolchain bundled there, which contains complete dual-architecture compatibility libraries, and otherwise uses the Command Line Tools. The SDK path can be specified through `DEVELOPER_DIR`. No third-party packages need to be installed, and no network access is required.

After installing the full Xcode, running `bash test.sh` runs validation, editor, history, and generation/export-state tests through the shared scheme. Clipboard tests use an isolated pasteboard and require access to macOS user-session services. Core Image and Vision read-back are graphics integration tests and are skipped by default; run them explicitly in an ordinary macOS terminal that has access to the system graphics services:

```sh
QUICKQR_RUN_VISION_TESTS=1 bash test.sh
```

Builds and graphics integration tests are kept separate, so that graphics services in a restricted execution environment cannot block app packaging.

`bash render-appearance.sh` renders the popover in both languages and system appearances into `dist/appearance/`, without launching the app or needing screen-recording permission. It compiles a copy of the sources with the app's `@main` entry point removed, so the images come from the real views. It checks that all three pages report the same height:

```sh
bash render-appearance.sh [output-directory]
```

## Files

- `Sources/App.swift`: menu bar and the generation, recognition, and history pages.
- `Sources/QRModel.swift`: generation and recognition state, clipboard, file panels, feedback, and enlarged preview.
- `Sources/History.swift`: local, deduplicated 20-item history storage.
- `Sources/QRCode.swift`: QR code generation, PNG encoding, and image recognition.
- `QuickQR.xcodeproj`: macOS app project that can be run directly in Xcode.
- `Tests/QRCodeTests.swift`: uses XCTest to precisely verify input boundaries, and provides Apple Vision read-back tests that can be explicitly enabled.
- `Resources/AppIcon.icns`: the fixed app icon shared by the Xcode and script builds.
- `render-appearance.sh`: renders the popover offscreen in both system appearances, for inspecting a visual change.
- `scripts/MakeIcon.swift`: source-generation tool for the app icon.
- `scripts/RenderAppearance.swift`: the view renderer that `render-appearance.sh` compiles against the app's own sources.
- `Info.plist`: app bundle configuration.

## Verification records

Interaction update verification:

- Generation/export-state regression tests cover stale exports, superseded generation, immediate history recording, exported save snapshots, failures, and deletion undo. Explicit deletion or clearing prevents pending automatic recording from recreating history; editor tests cover undo/redo of external clearing and replacement alongside input-method composition.
- Eleven states in both appearances report 368×598 pt, including updating, byte limits, typed feedback, and deletion undo.
- An isolated app instance using the production views and delegate verified native input undo, enlarged-preview opening and Esc closing, history deletion/undo, and cancellation of the clear-history confirmation. The save panel exported a 1014×1014 PNG to a temporary directory, then reopened the popover with its success message.
- Universal packaging succeeds for arm64 and x86_64. Interactive verification was on Apple Silicon; Intel hardware and other macOS versions were not exercised.

Verification of the current unreleased fixes:

- Both the Xcode Release build and `build.sh` build successfully; the bundle identifier is uniformly `local.quickqr.app`, and the artifacts contain the same app icon.
- Both build paths produce an `x86_64 arm64` Universal main executable, and the minimum system version is macOS 13.0 for both.
- `bash test.sh` passes 9 unit tests covering input validation, text editing, and local history; the graphics integration test is skipped by default.
- Running the graphics integration tests explicitly (`QUICKQR_RUN_VISION_TESTS=1 bash test.sh`) passes: all seven samples round-trip through Core Image, PNG encoding, and a Vision barcode read-back, and every decoded payload matches its input. The generation failure recorded for 1.0 no longer reproduces in this environment. UI regression still needs a manual pass in an ordinary macOS graphics session.

Second review round (dark appearance, status item menu, save panel):

- `bash build.sh` compiles both architectures with no warnings, and `QUICKQR_RUN_VISION_TESTS=1 bash test.sh` passes all 10 tests, including the Vision round-trip.
- The QR card is no longer white when there is nothing to show. It stays white only while a code is on screen — a camera needs that contrast — and otherwise uses the same 4% surface tint as the history rows. Both appearances were rendered offscreen through the real view: the dark card resolves to `#262626` on a `#1E1E1E` window, and the light card moves from `#FFFFFF` to `#F6F6F6`.
- A pixel diff of that render against the previous build confirms the change is confined to the header row and the card. The light generator page with a code on screen is byte-identical, and the history rows are untouched.
- The brand green used for text and glyphs is lifted in the dark appearance: it measured 3.3:1 against the dark window before and 6.8:1 now. Filled controls deliberately keep the deep green, because a prominent button pairs it with white text and a light green cannot carry that.
- Right-clicking the status item now closes an open popover first, instead of leaving the context menu and the popover both hanging from the same item. `NSStatusItem` has no supported "show this menu now" call — `popUpMenu(_:)` is the Swift name of the `popUpStatusItemMenu:` selector deprecated in macOS 10.14 — so the assign/track/clear approach is kept, now documented in place.
- Saving no longer calls `runModal()`. The panel is presented with `begin`, and the popover is re-presented before the result is reported, so "saved" lands in a popover that is actually on screen. The two window levels were checked directly: a popover's window is `_NSPopoverWindow` at level 0, the same as `NSSavePanel`, so the panel is not hidden behind the popover.
- Which exact click dismisses the transient popover while the modeless panel is up has not been exercised interactively, so the save flow still needs one manual pass on real hardware.

Offscreen render harness, and the popover-height problem it uncovered:

- `bash render-appearance.sh` renders the five popover states in both appearances and fails if the two pages stop measuring the same. Both pages now report 368×589 pt.
- The harness measures through `NSHostingController.sizeThatFits(in:)`, which is the call the app itself uses to size the popover. `NSHostingView.fittingSize` agrees with it on these views.
- The generator page's height comes from its own content and cannot be moved by the history constant; it measures 589 pt. The history page is pinned by `historyHeight`, and 44 (padding) + 44 (header) + 18 (spacing) + 483 = 589.
- Before this change the history branch measured 597 pt, so the packaged app's popover was 394×615 pt on the generator page and grew to 394×623 pt when the history button was clicked. The 615 pt figure was confirmed against the real app: driving the real `AppDelegate` — real status item, real anchor — puts a 394×615 pt popover on screen, and it does so on every run.
- `historyHeight` is retuned from 491 to 483 so the history branch is 589 pt too. The generator page's on-screen height is unchanged; only the history page stops jumping.
- One measurement taken during this work reported both pages at 597 pt, which led to the change being reverted and then re-applied. That reading could not be reproduced afterwards, and it disagrees with the two checks that hold up: the real `AppDelegate`'s popover window, and the harness. Both say 589 pt.

Version 1.2 update verification:

- The first-launch popover waits for the status bar window to be placed before opening. An anchor is rejected while the window still carries its default frame, hangs below the menu bar, or has not reached the top strip of its screen. The previous check accepted a window that had not been placed yet, and could pin the popover to the bottom-left corner of the screen on a machine slow enough to expose it.
- Launch and relaunch checks on Apple Silicon (macOS 27.0) showed the popover attached below the QuickQR status item; the anchor states that were wrongly accepted were reproduced and rejected by a standalone harness. Intel Macs, multiple displays, and an auto-hiding menu bar have not been re-verified on real hardware.
- Generated content is stored in a local, deduplicated 20-item history. The history UI, restore action, and persistence across an app relaunch were verified with the packaged app.
- The packaged app remains a signed Universal binary containing `x86_64 arm64`.

Version 1.1 (QuickQR) update verification:

- The app bundle, main executable, popover title, menus, and menu bar tooltip uniformly use the English name QuickQR, while the functional copy remains in Chinese.
- Both arm64 and x86_64 compile successfully; the build used the complete Swift toolchain from the local Xcode, avoiding the warning that the current Command Line Tools lack x86_64 compatibility libraries.
- `lipo` confirms that the main executable contains both `x86_64 arm64`; `vtool` confirms that the minimum system version for both architectures is macOS 13.0.
- The app bundle configuration, build script syntax, and signature pass strict validation.
- This change only modified the name and the build packaging and did not change the QR code generation logic; no UI testing was repeated, and no verification was run on a real Intel machine.

Version 1.0 was verified on Apple Silicon, macOS 27.0 (the UI records below come from 「轻码」 before the rename):

- Native Swift compilation succeeded; the app bundle `Info.plist` validation and the ad-hoc signature passed strict validation.
- The app was actually launched and the menu bar popover was inspected; the text input area, QR code preview, and action buttons displayed correctly, and the layout was fine under the current system dark appearance.
- Through system paste, `https://example.com/你好?from=轻码` was entered; the interface preserved the complete Chinese link and generated the QR code in real time.
- After clicking "Copy Image", the app showed that the copy succeeded.
- Saving a PNG through the system file dialog succeeded; the exported file was checked and is a 1014 × 1014 pixel PNG.
- The automated read-back tests did not pass verification in this restricted command-line environment: Core Image's `createCGImage` returned `nil` (both by default and with CPU rendering), whereas the same generation code runs normally in the actual app. Independent Vision read-back of the exported image also encountered `com.apple.Vision Code=9: Could not build inference plan`. It therefore cannot be claimed that the 11 read-back checks passed. Both failures later turned out to be environmental; see the round-trip result recorded above.
- The code has not yet been scanned with a real phone, and other macOS versions, Intel Macs, or cross-app image paste compatibility have not been verified.
