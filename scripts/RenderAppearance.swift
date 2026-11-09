import AppKit
import SwiftUI

// Renders the real `ContentView` offscreen in both system appearances, so a visual
// change can be inspected — or diffed against another build — without launching the
// app, without a screen-recording permission, and without disturbing the menu bar.
//
// This file is not part of the app. `render-appearance.sh` cuts the `@main` entry
// point out of a copy of `Sources/App.swift`, drops this file beside it as
// `main.swift`, and compiles the two together. The views drawn here are therefore
// the ones that ship, not a reimplementation of them.

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write(Data("usage: render-appearance <output-directory>\n".utf8))
    exit(2)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

// An offscreen render still needs a running app: `NSHostingView` resolves semantic
// colours and control appearance against `NSApplication`. `.prohibited` keeps it out
// of the Dock and off the screen.
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)

// The history store persists to `UserDefaults`. Keep it out of the app's own domain,
// and out of the rendered scenes' way of each other.
let defaultsSuite = "quickqr.appearance-render"
let defaults = UserDefaults(suiteName: defaultsSuite)!
defaults.removePersistentDomain(forName: defaultsSuite)

let sample = "https://example.com/你好?from=轻码"

/// One popover state to capture.
struct Scene {
    let name: String
    /// The popover page this scene shows. All pages have to report the same height,
    /// or the popover resizes when the header button toggles between them.
    let page: String
    var waitsForGeneration = true
    let configure: @MainActor (QRModel) -> Void
}

/// Built on the main actor, because every scene configures a `QRModel`.
@MainActor
func scenes(qrImageURL: URL) -> [Scene] {
    [
        Scene(name: "generator-empty", page: "generator") { _ in },
        Scene(name: "generator-code", page: "generator") { $0.text = sample },
        Scene(name: "generator-error", page: "generator") {
            $0.text = String(repeating: "a", count: QRCode.maximumBytes + 1)
        },
        Scene(name: "generator-updating", page: "generator", waitsForGeneration: false) {
            $0.text = sample
            waitForGeneration($0)
            $0.text = sample + "&updated=1"
        },
        Scene(name: "generator-near-limit", page: "generator") { $0.text = String(repeating: "a", count: 1_850) },
        Scene(name: "copy-success", page: "generator") {
            $0.text = sample
            waitForGeneration($0)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            $0.copyImage(to: board)
        },
        Scene(name: "save-failure", page: "generator") {
            $0.showNotice("Couldn’t save: %@", kind: .failure, detail: "Permission denied")
        },
        Scene(name: "paste-warning", page: "generator") {
            $0.showNotice("No text on the clipboard", kind: .warning)
        },
        Scene(name: "decoder-empty", page: "decoder") { $0.page = .decoder },
        Scene(name: "decoder-result", page: "decoder") {
            $0.page = .decoder
            $0.decodeImage(at: qrImageURL)
        },
        Scene(name: "decoder-failure", page: "decoder") {
            $0.page = .decoder
            $0.decodeImage(at: qrImageURL.appendingPathExtension("missing"))
        },
        Scene(name: "history-empty", page: "history") { $0.page = .history },
        Scene(name: "history-filled", page: "history") {
            $0.history.record(sample)
            $0.history.record("QuickQR 本地生成，内容不会上传")
            $0.history.record("https://developer.apple.com/documentation/appkit")
            $0.page = .history
        },
        Scene(name: "history-deleted", page: "history") {
            $0.history.record(sample)
            $0.removeHistory($0.history.entries[0])
            $0.page = .history
        },
        Scene(name: "history-search", page: "history") {
            $0.history.record(sample)
            $0.history.record("QuickQR 本地生成，内容不会上传")
            $0.history.record("https://developer.apple.com/documentation/appkit")
            $0.historySearchText = "EXAMPLE"
            $0.page = .history
        },
        Scene(name: "history-no-results", page: "history") {
            $0.history.record(sample)
            $0.historySearchText = "不存在的内容"
            $0.page = .history
        }
    ]
}

let appearances: [(label: String, name: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

/// Draws one scene and returns the size the popover would take for it.
@MainActor
func render(_ scene: Scene, language: AppLanguage, appearanceName: NSAppearance.Name, to url: URL) -> NSSize? {
    defaults.removePersistentDomain(forName: defaultsSuite)
    let model = QRModel(history: QRHistoryStore(defaults: defaults), languageDefaults: defaults)
    model.language = language
    scene.configure(model)
    if scene.waitsForGeneration { waitForGeneration(model) }
    if scene.name == "generator-code" || scene.name == "generator-near-limit" {
        guard model.canExport else { return nil }
    }
    if scene.page == "decoder" {
        let deadline = Date(timeIntervalSinceNow: 3)
        while model.isDecoding && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        if scene.name == "decoder-result" {
            guard case .success = model.decoding else { return nil }
        }
        if scene.name == "decoder-failure" {
            guard case .failure = model.decoding else { return nil }
        }
    }

    // Measure and draw through a hosting controller, because that is what the app
    // puts inside its popover — the size measured here is the size the popover takes.
    // `NSHostingView.fittingSize` agrees with it on these views; the controller is
    // used so that measuring and drawing come from the same object.
    let controller = NSHostingController(rootView: ContentView(model: model))
    let fitting = controller.sizeThatFits(
        in: NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
    )

    let view = controller.view
    let appearance = NSAppearance(named: appearanceName)!
    view.appearance = appearance

    // The view still has to belong to a window before it will lay out or draw.
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: fitting),
        styleMask: [.borderless], backing: .buffered, defer: false
    )
    window.appearance = appearance
    window.contentViewController = controller
    view.frame = NSRect(origin: .zero, size: fitting)
    window.layoutIfNeeded()
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()

    guard let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: representation)
    guard let data = representation.representation(using: .png, properties: [:]) else { return nil }
    do { try data.write(to: url) } catch { return nil }
    return fitting
}

@MainActor
func waitForGeneration(_ model: QRModel) {
    let deadline = Date(timeIntervalSinceNow: 3)
    while model.isGenerating && Date() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}

@MainActor
func run() -> Int32 {
    let qrImageURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: qrImageURL) }
    do {
        try QRCode.generate(sample + "\n\nLine two · 第二行 👋").png.write(to: qrImageURL)
    } catch {
        print("Could not create the QR image fixture: \(error)")
        return 1
    }
    var sizes: [String: NSSize] = [:]
    var failures: [String] = []
    var rows: [(scene: String, label: String, size: NSSize)] = []

    for scene in scenes(qrImageURL: qrImageURL) {
        for (language, label, appearanceName) in AppLanguage.allCases.flatMap({ language in
            appearances.map { (language, $0.label, $0.name) }
        }) {
            let variant = "\(language.rawValue)-\(label)"
            let file = "\(scene.name)-\(variant).png"
            let url = outputDirectory.appendingPathComponent(file)
            guard let size = render(scene, language: language, appearanceName: appearanceName, to: url) else {
                failures.append("could not render \(file)")
                continue
            }
            rows.append((scene.name, variant, size))
            if let seen = sizes[scene.page], seen != size {
                failures.append(
                    "the \(scene.page) page measures \(Int(size.width))x\(Int(size.height)) pt here "
                    + "but \(Int(seen.width))x\(Int(seen.height)) pt elsewhere"
                )
            }
            sizes[scene.page] = size
        }
    }

    if let generator = sizes["generator"] {
        for (page, size) in sizes where size != generator {
            failures.append("the \(page) page measures \(size) but the generator page measures \(generator)")
        }
    }

    print("QuickQR appearance render")
    print("  output: \(outputDirectory.path)")
    for row in rows {
        let size = "\(Int(row.size.width))x\(Int(row.size.height))"
        print(String(format: "    %-18@ %-6@ %@ pt", row.scene as NSString, row.label as NSString, size as NSString))
    }
    print("  wrote \(rows.count) images")
    guard failures.isEmpty else {
        for failure in failures { print("  FAIL: \(failure)") }
        return 1
    }
    print("  all pages measure the same in both languages and appearances")
    return 0
}

// Top-level code in `main.swift` is not main-actor isolated, and everything above has
// to be. We are already on the main thread, so asserting that is safe.
exit(MainActor.assumeIsolated { run() })
