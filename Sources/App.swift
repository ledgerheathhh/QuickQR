import AppKit
import SwiftUI

private let accent = Color(red: 0.12, green: 0.49, blue: 0.38)
/// The popover's content width. Internal rather than private so `render-appearance.sh`
/// measures the views at exactly the width the app lays them out at.
let contentWidth: CGFloat = 368
/// Match the generator's measured height so page switching never resizes the popover.
/// `render-appearance.sh` checks all pages in both appearances.
private let pageHeight: CGFloat = 492

/// The brand green for text and glyphs. `accent` is tuned for a light surface —
/// 5.0:1 against white, but only 3.3:1 against the dark window — so the dark
/// appearance gets a lifted variant at 6.8:1. Filled controls keep the deep value
/// on purpose: a prominent button pairs it with white text, which the light green
/// cannot carry.
private func brandColor(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(red: 0.30, green: 0.72, blue: 0.57) : accent
}

/// Large decorative brand glyphs. The 45% that softens the mark on a light card
/// all but erases it on a dark one.
private func brandGlyphColor(_ scheme: ColorScheme) -> Color {
    brandColor(scheme).opacity(scheme == .dark ? 0.85 : 0.45)
}

// Use the property wrapper in script builds, where the SDK's State macro is unavailable.
private typealias LocalState<Value> = SwiftUI.State<Value>

private struct InteractionButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @LocalState private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(Color.primary.opacity(isEnabled && isHovered ? 0.07 : 0),
                        in: RoundedRectangle(cornerRadius: 6))
            .opacity(isEnabled ? (configuration.isPressed ? 0.65 : 1) : 0.4)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

struct ContentView: View {
    @ObservedObject var model: QRModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var inputIsFocused = false

    private var brand: Color { brandColor(colorScheme) }
    private var language: AppLanguage { model.language }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Image(systemName: "qrcode")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(brand)
                    .frame(width: 44, height: 44)
                    .background(brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text("QuickQR")
                        .font(.system(size: 19, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(language.text("QR Tools")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Picker(language.text("Page"), selection: $model.page) {
                    Text(language.text("Make")).tag(QRModel.Page.generator)
                    Text(language.text("Scan")).tag(QRModel.Page.decoder)
                    Text(language.text("History")).tag(QRModel.Page.history)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 146)
                Menu {
                    Text("QuickQR 1.2")
                    Menu(language.text("Language")) {
                        ForEach(AppLanguage.allCases, id: \.self) { option in
                            Button {
                                model.language = option
                            } label: {
                                if language == option {
                                    Label(option.name, systemImage: "checkmark")
                                } else {
                                    Text(option.name)
                                }
                            }
                        }
                    }
                    Divider()
                    Button(language.text("Quit QuickQR"), action: { NSApp.terminate(nil) }).keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(language.text("More options"))
                .accessibilityLabel(language.text("More options"))
            }

            ZStack {
                switch model.page {
                case .history:
                    HistoryView(history: model.history, model: model) { entry in
                        model.restore(entry)
                        model.page = .generator
                    }
                    .transition(reduceMotion ? .opacity : .offset(x: 28).combined(with: .opacity))
                case .decoder:
                    DecoderView(model: model)
                        .transition(.opacity)
                case .generator:
                    generator
                        .transition(reduceMotion ? .opacity : .offset(x: -28).combined(with: .opacity))
                }
            }
            .frame(height: pageHeight)
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: model.page)
        }
        .padding(22)
        .frame(width: contentWidth)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(language.text("Clear all history?"), isPresented: $model.confirmsHistoryClear) {
            Button(language.text("Cancel"), role: .cancel) {}
            Button(language.text("Clear"), role: .destructive, action: model.clearHistory)
        } message: {
            Text(language.text("This permanently deletes all history on this Mac."))
        }
    }

    private var generator: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(language.text("Text or link")).font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button(action: model.paste) {
                        Label(model.text.isEmpty ? language.text("Paste") : language.text("Paste & Replace"), systemImage: "doc.on.clipboard")
                            .frame(height: 24)
                    }
                    .buttonStyle(InteractionButtonStyle())
                    .foregroundStyle(brand)
                    .font(.system(size: 11, weight: .medium))
                    .help(model.text.isEmpty ? language.text("Paste text from the clipboard") : language.text("Replace all text. Press ⌘Z to undo."))
                    Button(action: model.clear) {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(InteractionButtonStyle())
                    .disabled(model.text.isEmpty)
                    .help(language.text("Clear the text. Press ⌘Z to undo."))
                    .accessibilityLabel(language.text("Clear Text"))
                }
                TextInput(text: $model.text, focusRequest: model.inputFocusRequest, isFocused: $inputIsFocused,
                          language: language)
                .frame(height: 96)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(inputIsFocused ? brand.opacity(0.7) : Color.primary.opacity(0.09),
                                  lineWidth: inputIsFocused ? 1.5 : 1))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: inputIsFocused)
                HStack {
                    Label(inputStatus, systemImage: model.error != nil ? "exclamationmark.circle" :
                        model.canExport ? "checkmark.circle.fill" : "pencil")
                        .foregroundStyle(model.text.utf8.count > QRCode.maximumBytes ? Color.red :
                            model.canExport ? brand : Color.secondary)
                    Spacer()
                    Text(language.text("%lld / 2,000 bytes", model.text.utf8.count))
                        .foregroundStyle(model.text.utf8.count > QRCode.maximumBytes ? Color.red :
                            model.text.utf8.count >= 1_800 ? Color.orange : Color.secondary)
                        .monospacedDigit()
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .help(language.text("Up to 2,000 UTF-8 bytes. Some characters use multiple bytes."))
            }

            QRCodeCard(model: model)

            HStack(spacing: 10) {
                Button(action: model.copyImage) {
                    ZStack {
                        Label(model.imageCopied ? language.text("Copied") : language.text("Copy Image"), systemImage: model.imageCopied ? "checkmark" : "doc.on.doc")
                            .id(model.imageCopied)
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .offset(y: 8).combined(with: .opacity),
                                removal: .offset(y: -8).combined(with: .opacity)))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .clipped()
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.imageCopied)
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .keyboardShortcut("c", modifiers: [.command, .shift])
                Button(action: model.saveImage) {
                    Label(language.text("Save PNG"), systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("s", modifiers: .command)
            }
            .controlSize(.large)
            .disabled(!model.canExport)

            NoticeView(model: model, defaultMessage: "Generated offline")
        }
        .onAppear { model.inputFocusRequest += 1 }
    }

    private var inputStatus: String {
        let count = model.text.utf8.count
        if count > QRCode.maximumBytes { return language.text("Over limit by %lld B", count - QRCode.maximumBytes) }
        if model.isGenerating { return language.text("Updating QR code…") }
        if count >= 1_800 { return language.text("Near limit. Enlarge to scan.") }
        if model.canExport { return language.text("QR code ready") }
        return language.text("Generates as you type")
    }
}

private struct DecoderView: View {
    @ObservedObject var model: QRModel
    @Environment(\.colorScheme) private var colorScheme

    private var brand: Color { brandColor(colorScheme) }

    private var decoded: QRCode.Decoded? {
        if case let .success(result) = model.decoding { return result }
        return nil
    }

    var body: some View {
        let language = model.language
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(language.text("Source Image")).font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button(action: model.pasteImageToDecode) {
                        Label(language.text("Paste Image"), systemImage: "doc.on.clipboard")
                            .frame(height: 24)
                    }
                    .buttonStyle(InteractionButtonStyle())
                    .foregroundStyle(brand)
                    .font(.system(size: 11, weight: .medium))
                    .disabled(model.isDecoding)
                    .help(language.text("Paste an image from the clipboard (⌘V)"))
                    .keyboardShortcut("v", modifiers: .command)
                }
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04))
                    switch model.decoding {
                    case .idle:
                        VStack(spacing: 10) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 37, weight: .light))
                                .foregroundStyle(brandGlyphColor(colorScheme))
                                .accessibilityHidden(true)
                            Text(language.text("Choose or paste an image with a QR code"))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }
                    case .reading:
                        ProgressView(language.text("Scanning…"))
                    case .failure(let message):
                        Label(language.text(message), systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(18)
                    case .success(let result):
                        Image(result.preview, scale: 1, label: Text(language.text("Imported QR code image")))
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                    }
                }
                .frame(height: 184)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(language.text("Decoded Text")).font(.system(size: 12, weight: .medium))
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor))
                    if let decoded {
                        ScrollView {
                            Text(verbatim: decoded.text)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        }
                    } else {
                        Text(language.text("Decoded text will appear here"))
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.09)))
            }

            HStack(spacing: 10) {
                Button(action: model.chooseImageToDecode) {
                    Label(language.text(decoded == nil ? "Choose Image" : "Choose Another"), systemImage: "photo")
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .disabled(model.isDecoding)
                Button(action: model.copyDecodedText) {
                    Label(language.text("Copy Text"), systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                }
                .buttonStyle(.bordered)
                .disabled(decoded == nil)
            }
            .controlSize(.large)

            NoticeView(model: model, defaultMessage: "Scanned offline")
        }
        .font(.system(size: 13))
        .frame(height: pageHeight)
    }
}

private struct QRCodeCard: View {
    @ObservedObject var model: QRModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState private var isHovered = false

    private var brand: Color { brandColor(colorScheme) }

    var body: some View {
        let language = model.language
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(model.result != nil ? .white : Color.primary.opacity(0.04))
            if let result = model.result {
                Button(action: model.enlargeQRCode) {
                    Image(nsImage: result.image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                }
                .buttonStyle(.plain)
                .disabled(!model.canExport)
                .help(language.text("Enlarge the QR code. Press Esc to close."))
                .accessibilityLabel(language.text("Enlarge QR code"))
                .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: model.error == nil ? "qrcode.viewfinder" : "exclamationmark.circle")
                        .font(.system(size: 49, weight: .ultraLight))
                        .foregroundStyle(model.error == nil ? brandGlyphColor(colorScheme) : Color.orange)
                    Text(language.text(model.error ?? "Your QR code will appear here"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .transition(.opacity)
            }
        }
        .frame(width: 232, height: 232)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(
            isHovered && model.canExport ? brand.opacity(0.65) :
                model.result != nil ? Color.black.opacity(0.06) : Color.primary.opacity(0.09)))
        .overlay(alignment: .topTrailing) {
            if isHovered && model.canExport {
                Label(language.text("Enlarge"), systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(brand)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.trailing, 8)
                    .offset(y: -12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if model.isGenerating {
                Text(language.text("Updating…"))
                    .font(.system(size: 11))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.result != nil)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

private struct NoticeView: View {
    @ObservedObject var model: QRModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let defaultMessage: String

    private var color: Color {
        guard let notice = model.notice else { return .secondary }
        switch notice.kind {
        case .success: return brandColor(colorScheme)
        case .warning: return .orange
        case .failure: return .red
        }
    }

    private var icon: String {
        guard let notice = model.notice else { return "lock.shield" }
        switch notice.kind {
        case .success: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .failure: return "xmark.circle"
        }
    }

    var body: some View {
        let language = model.language
        ZStack {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(message).lineLimit(2)
                    .accessibilityElement(children: .combine)
                if model.notice?.offersUndo == true {
                    Button(language.text("Undo"), action: model.undoHistoryRemoval)
                        .buttonStyle(InteractionButtonStyle())
                        .underline()
                        .frame(height: 24)
                }
            }
            .id(model.notice?.message)
            .transition(reduceMotion ? .opacity : .offset(y: 6).combined(with: .opacity))
        }
        .font(.system(size: 11))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 26)
        .background(color.opacity(model.notice == nil ? 0 : 0.12), in: RoundedRectangle(cornerRadius: 8))
        .clipped()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.notice?.message)
    }

    private var message: String {
        guard let notice = model.notice else { return model.language.text(defaultMessage) }
        if let detail = notice.detail { return model.language.text(notice.message, detail) }
        return model.language.text(notice.message)
    }
}

private struct HistoryView: View {
    @ObservedObject var history: QRHistoryStore
    @ObservedObject var model: QRModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onSelect: (QRHistoryEntry) -> Void

    var body: some View {
        let language = model.language
        let entries = history.entries(matching: model.historySearchText)
        VStack(spacing: 12) {
            HStack {
                Text(language.text("History records"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(language.text("Clear"), role: .destructive) { model.confirmsHistoryClear = true }
                    .buttonStyle(InteractionButtonStyle())
                    .foregroundStyle(history.entries.isEmpty ? Color.secondary : Color.red)
                    .disabled(history.entries.isEmpty)
                    .frame(height: 24)
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(language.text("Search text or links"), text: $model.historySearchText)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(language.text("Search history"))
                if !model.historySearchText.isEmpty {
                    Button { model.historySearchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(InteractionButtonStyle())
                    .help(language.text("Clear search"))
                    .accessibilityLabel(language.text("Clear search"))
                }
            }
            .font(.system(size: 12))
            .frame(minHeight: 24)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.09)))

            ZStack {
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: history.entries.isEmpty ? "clock.arrow.circlepath" : "magnifyingglass")
                            .font(.system(size: 42, weight: .ultraLight))
                            .foregroundStyle(brandGlyphColor(colorScheme))
                        Text(history.entries.isEmpty ? language.text("No history yet") : language.text("No matches"))
                            .font(.system(size: 13, weight: .medium))
                        Text(history.entries.isEmpty ? language.text("Generated codes appear here") : language.text("Try another word or link"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(entries) { entry in
                                HistoryRow(entry: entry, language: language, onSelect: { onSelect(entry) },
                                           onDelete: { model.removeHistory(entry) })
                                    .transition(reduceMotion ? .opacity : .offset(x: -20).combined(with: .opacity))
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }

            NoticeView(model: model, defaultMessage: "Up to 20 items stored on this Mac")
        }
        .frame(height: pageHeight)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: history.entries.map(\.id))
    }
}

private struct HistoryRow: View {
    let entry: QRHistoryEntry
    let language: AppLanguage
    let onSelect: () -> Void
    let onDelete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @LocalState private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        if let host = entry.linkHost {
                            Text(host)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Text(entry.text)
                            .font(.system(size: 12))
                            .foregroundStyle(entry.linkHost == nil ? Color.primary : Color.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(entry.timeLabel)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(language.text("Use"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(brandColor(colorScheme))
                        .opacity(isHovered ? 1 : 0)
                        .offset(x: reduceMotion || isHovered ? 0 : -4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.text)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(InteractionButtonStyle())
            .help(language.text("Delete this item"))
            .accessibilityLabel(language.text("Delete this item"))
        }
        .padding(11)
        .background(isHovered ? brandColor(colorScheme).opacity(0.10) : Color.primary.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(brandColor(colorScheme).opacity(isHovered ? 0.35 : 0)))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private let model = QRModel()
    private var language: AppLanguage { model.language }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        updateNativeLanguage()
        model.languageDidChange = { [weak self] in self?.updateNativeLanguage() }
        popover.behavior = .transient
        model.restorePopover = { [weak self] in
            // Only while this app still owns the screen. `begin` presents the file
            // panel as a modeless window, so the user may have moved on to another
            // app by the time it closes — reopening the popover would steal focus.
            guard let self, NSApp.isActive else { return }
            self.showPopover()
        }
        let hostingController = NSHostingController(rootView: ContentView(model: model))
        let contentSize = hostingController.sizeThatFits(
            in: NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
        )
        hostingController.preferredContentSize = contentSize
        popover.contentViewController = hostingController
        popover.contentSize = contentSize
        showInitialPopoverWhenReady()
    }

    private func updateNativeLanguage() {
        installEditingMenu()
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "qrcode",
                                   accessibilityDescription: language.text("QuickQR: Make and scan QR codes"))
            button.image?.isTemplate = true
            button.toolTip = language.text("QuickQR · Make and scan QR codes")
        }
    }

    private func installEditingMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: language.text("Quit QuickQR"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenu.addItem(withTitle: language.text("Close Preview"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: language.text("Edit"))
        for (title, action, key) in [
            ("Undo", "undo:", "z"), ("Cut", "cut:", "x"),
            ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")
        ] {
            editMenu.addItem(withTitle: language.text(title), action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return true
    }

    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            // The menu opens from the same status item the popover hangs from, so
            // leaving the popover up would stack the two on top of each other.
            if popover.isShown { popover.performClose(nil) }
            presentContextMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    /// Opens the right-click menu under the status item.
    ///
    /// There is no supported "show this menu now" call on `NSStatusItem`.
    /// `popUpMenu(_:)` is only the Swift name of the `popUpStatusItemMenu:`
    /// selector that AppKit deprecated in macOS 10.14, with the advice to use the
    /// `menu` property instead. So: assign the menu, let the button track it, then
    /// clear it. Clearing is the part that matters — a status item that owns a
    /// menu stops calling its action altogether.
    private func presentContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: language.text("Open QuickQR"), action: #selector(openPopover), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: language.text("Quit QuickQR"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func openPopover() { showPopover() }

    /// Resolves the status item's on-screen anchor, or `nil` while the status bar
    /// window is still in its transient, unpositioned state.
    ///
    /// A freshly created status item reports a window that already exists but still
    /// carries the default frame `{{0, 0}, {38, 0}}` until the window server places
    /// it. Converting through that frame yields an anchor straddling the screen
    /// origin — the bottom-left corner — which is exactly where the popover would
    /// then be pinned. The window is also observed mid-flight, below the menu bar or
    /// hanging off the bottom edge, so every one of these states has to be rejected:
    /// a zero-height window, an anchor outside its own window, or a window that has
    /// not reached the top strip of its screen.
    private func resolvedAnchor() -> NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        button.layoutSubtreeIfNeeded()
        let frame = window.frame
        guard frame.width > 0, frame.height > 0, let screen = window.screen else { return nil }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard anchor.width > 0, anchor.height > 0, frame.intersects(anchor) else { return nil }
        // The status bar window occupies the topmost strip of its screen, or sits
        // just above the top edge while an auto-hiding menu bar stays hidden.
        guard frame.maxY >= screen.frame.maxY - 1 else { return nil }
        return anchor
    }

    private func showInitialPopoverWhenReady(
        previousAnchor: NSRect? = nil,
        attempt: Int = 0
    ) {
        guard !popover.isShown else { return }
        guard let anchor = resolvedAnchor() else {
            retryInitialPopover(previousAnchor: nil, attempt: attempt)
            return
        }
        if anchor == previousAnchor {
            showPopover()
        } else {
            retryInitialPopover(previousAnchor: anchor, attempt: attempt)
        }
    }

    private func retryInitialPopover(previousAnchor: NSRect?, attempt: Int) {
        // ~1 s of fast polls covers the normal case; the slower back-off covers
        // machines where the window server takes longer to place the status item.
        // Give up rather than open at an anchor that is still untrustworthy.
        guard attempt < 60 else { return }
        let delay: TimeInterval = attempt < 20 ? 0.05 : 0.25
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.showInitialPopoverWhenReady(previousAnchor: previousAnchor, attempt: attempt + 1)
        }
    }

    private func showPopover() {
        guard !popover.isShown else { return }
        guard let button = item.button else { return }
        // Never anchor to a status bar window that has not been placed yet: wait for
        // it instead of pinning the popover to a stale frame.
        guard resolvedAnchor() != nil else {
            showInitialPopoverWhenReady()
            return
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }
}

@main
enum QRBarApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
