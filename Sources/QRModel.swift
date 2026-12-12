import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class QRModel: ObservableObject {
    enum Page { case generator, decoder, history }

    enum Decoding {
        case idle, reading, success(QRCode.Decoded), failure(String)
    }

    struct Notice {
        enum Kind: Equatable { case success, warning, failure }
        let message: String
        let kind: Kind
        var detail: String?
        var offersUndo = false
    }

    @Published var text = "" {
        didSet { if !text.hasSameUTF8(as: oldValue) { generate() } }
    }
    @Published var inputFocusRequest = 0
    @Published private(set) var result: QRCode.Result?
    @Published private(set) var isGenerating = false
    @Published private(set) var error: String?
    @Published private(set) var notice: Notice?
    @Published private(set) var imageCopied = false
    @Published var page: Page = .generator
    @Published var language: AppLanguage {
        didSet {
            languageDefaults.set(language.rawValue, forKey: "quickQRLanguage")
            previewWindow?.window?.title = language.text("QR Code Preview")
            previewWindow?.window?.contentView?.setAccessibilityLabel(language.text("Enlarged QR code"))
            languageDidChange?()
        }
    }
    @Published private(set) var decoding: Decoding = .idle
    @Published var historySearchText = ""
    @Published var confirmsHistoryClear = false
    let history: QRHistoryStore
    /// Reopens the transient popover after a file panel closes.
    var restorePopover: (() -> Void)?
    var languageDidChange: (() -> Void)?
    private let languageDefaults: UserDefaults
    private var resultText: String?
    private var shouldRecordAutomatically = false
    private var generationTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var previewWindow: NSWindowController?
    private var isChoosingImage = false
    private let generateCode: @Sendable (String) throws -> QRCode.Result
    private let decodeFile: @Sendable (URL) throws -> QRCode.Decoded
    private let decodeData: @Sendable (Data) throws -> QRCode.Decoded

    init(
        history: QRHistoryStore? = nil,
        languageDefaults: UserDefaults = .standard,
        generateCode: @escaping @Sendable (String) throws -> QRCode.Result = { try QRCode.generate($0) },
        decodeFile: @escaping @Sendable (URL) throws -> QRCode.Decoded = { try QRCode.decodeImage(at: $0) },
        decodeData: @escaping @Sendable (Data) throws -> QRCode.Decoded = { try QRCode.decodeImage(data: $0) }
    ) {
        self.history = history ?? QRHistoryStore()
        self.languageDefaults = languageDefaults
        language = languageDefaults.string(forKey: "quickQRLanguage").flatMap(AppLanguage.init(rawValue:)) ?? .english
        self.generateCode = generateCode
        self.decodeFile = decodeFile
        self.decodeData = decodeData
    }

    var canExport: Bool { result != nil && resultText?.hasSameUTF8(as: text) == true && !isGenerating }
    var isDecoding: Bool {
        if case .reading = decoding { return true }
        return false
    }

    func generate() {
        generationTask?.cancel()
        clearNotice()
        error = nil
        shouldRecordAutomatically = false
        let input = text
        do {
            try QRCode.validate(input)
        } catch {
            result = nil
            resultText = nil
            isGenerating = false
            if error as? QRCode.Failure != .empty { self.error = error.localizedDescription }
            return
        }
        // Preserve the preview while typing, but export only a result for current text.
        shouldRecordAutomatically = true
        isGenerating = true
        let generateCode = self.generateCode
        generationTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 150_000_000)
                try Task.checkCancellation()
                let generated = try await Task.detached(priority: .userInitiated) {
                    try generateCode(input)
                }.value
                try Task.checkCancellation()
                guard let self, self.text.hasSameUTF8(as: input) else { return }
                self.resultText = input
                self.result = generated
                self.isGenerating = false
                // Avoid persisting every intermediate value during typing.
                try await Task.sleep(nanoseconds: 1_000_000_000)
                try Task.checkCancellation()
                guard self.text.hasSameUTF8(as: input), self.shouldRecordAutomatically else { return }
                self.shouldRecordAutomatically = false
                self.history.record(input)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.text.hasSameUTF8(as: input) else { return }
                self.result = nil
                self.resultText = nil
                self.isGenerating = false
                self.error = error.localizedDescription
            }
        }
    }

    func paste() {
        guard let value = NSPasteboard.general.string(forType: .string), !value.isEmpty else {
            showNotice("No text on the clipboard", kind: .warning)
            return
        }
        text = value
        inputFocusRequest += 1
    }

    func clear() {
        text = ""
        inputFocusRequest += 1
    }

    func restore(_ entry: QRHistoryEntry) {
        text = entry.text
        inputFocusRequest += 1
    }

    func copyImage() {
        copyImage(to: .general)
    }

    func copyImage(to board: NSPasteboard) {
        guard canExport, let result else { return }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setData(result.png, forType: .png)
        if let tiff = result.image.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        if board.writeObjects([item]) {
            shouldRecordAutomatically = false
            history.record(text)
            showNotice("QR image copied", kind: .success)
            imageCopied = true
        } else {
            showNotice("Copy failed. Try again.", kind: .failure)
        }
    }

    func saveImage() {
        guard canExport, let result else { return }
        let savedText = text
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = language.text("QR Code.png")
        panel.title = language.text("Save QR Code")
        panel.prompt = language.text("Save")
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self else { return }
            self.restorePopover?()
            guard response == .OK, let url = panel.url else { return }
            self.write(result.png, text: savedText, to: url)
        }
    }

    func chooseImageToDecode() {
        guard !isChoosingImage, !isDecoding else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.title = language.text("Choose a QR Code Image")
        panel.prompt = language.text("Scan")
        isChoosingImage = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self else { return }
            self.isChoosingImage = false
            self.restorePopover?()
            guard response == .OK, let url = panel.url else { return }
            self.decodeImage(at: url)
        }
    }

    func decodeImage(at url: URL) {
        let decodeFile = self.decodeFile
        performDecode { try decodeFile(url) }
    }

    func pasteImageToDecode() {
        pasteImageToDecode(from: .general)
    }

    func pasteImageToDecode(from board: NSPasteboard) {
        guard !isDecoding else { return }
        guard let image = QRCode.clipboardImage(from: board) else {
            showNotice("No image on the clipboard", kind: .warning)
            return
        }
        switch image {
        case .file(let url):
            decodeImage(at: url)
        case .data(let data):
            let decodeData = self.decodeData
            performDecode { try decodeData(data) }
        }
    }

    private func performDecode(_ decode: @escaping @Sendable () throws -> QRCode.Decoded) {
        guard !isDecoding else { return }
        clearNotice()
        decoding = .reading
        Task { [weak self] in
            do {
                let decoded = try await Task.detached(priority: .userInitiated) {
                    try decode()
                }.value
                self?.decoding = .success(decoded)
            } catch {
                self?.decoding = .failure(error.localizedDescription)
            }
        }
    }

    func copyDecodedText() {
        guard case let .success(decoded) = decoding else { return }
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(decoded.text, forType: .string) {
            showNotice("Text copied", kind: .success)
        } else {
            showNotice("Copy failed. Try again.", kind: .failure)
        }
    }

    func write(_ png: Data, text: String, to url: URL) {
        do {
            try png.write(to: url, options: .atomic)
            if self.text.hasSameUTF8(as: text) { shouldRecordAutomatically = false }
            history.record(text)
            showNotice("QR code saved", kind: .success)
        } catch {
            showNotice("Couldn’t save: %@", kind: .failure, detail: error.localizedDescription)
        }
    }

    func removeHistory(_ entry: QRHistoryEntry) {
        // Explicit removal wins over this input's pending automatic record.
        if entry.text.hasSameUTF8(as: text) { shouldRecordAutomatically = false }
        clearNotice()
        history.remove(entry)
        showNotice("Item deleted", kind: .success, offersUndo: true)
    }

    func undoHistoryRemoval() {
        history.undoRemoval()
        showNotice("Item restored", kind: .success)
    }

    func clearHistory() {
        shouldRecordAutomatically = false
        clearNotice()
        history.removeAll()
        showNotice("History cleared", kind: .success)
    }

    func showNotice(_ message: String, kind: Notice.Kind, detail: String? = nil, offersUndo: Bool = false) {
        clearNotice()
        notice = Notice(message: message, kind: kind, detail: detail, offersUndo: offersUndo)
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: offersUndo ? 5_000_000_000 : 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.clearNotice()
        }
    }

    private func clearNotice() {
        noticeTask?.cancel()
        if notice?.offersUndo == true { history.discardRemoval() }
        notice = nil
        imageCopied = false
    }

    func enlargeQRCode() {
        guard canExport, let result else { return }
        previewWindow?.close()
        let window = QRPreviewWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        window.title = language.text("QR Code Preview")
        window.minSize = NSSize(width: 320, height: 320)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView:
            Image(nsImage: result.image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
        )
        window.contentView?.setAccessibilityLabel(language.text("Enlarged QR code"))
        window.center()
        previewWindow = NSWindowController(window: window)
        NSApp.activate(ignoringOtherApps: true)
        previewWindow?.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }
}

private final class QRPreviewWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { close() }
}
