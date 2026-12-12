import AppKit
import SwiftUI

struct TextInput: NSViewRepresentable {
    @Binding var text: String
    var focusRequest: Int
    @Binding var isFocused: Bool
    var language: AppLanguage = .english

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, isFocused: $isFocused) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        let textView = QRTextView()
        textView.delegate = context.coordinator
        textView.onFocusChange = { [weak coordinator = context.coordinator] focused in
            // Focus can change during SwiftUI layout; publish after that update.
            DispatchQueue.main.async { coordinator?.isFocused.wrappedValue = focused }
        }
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? QRTextView else { return }
        context.coordinator.text = $text
        context.coordinator.isFocused = $isFocused
        textView.language = language
        // While an input method is composing, `textView.string` carries candidates the
        // binding has never seen, and rewriting it here would discard them — which
        // happens on every SwiftUI update, including the one that publishes a freshly
        // generated code. An external change to the binding still goes through, but
        // uncommitted composition is left alone.
        let isExternalChange = !text.hasSameUTF8(as: context.coordinator.lastReported)
        if !textView.string.hasSameUTF8(as: text), !textView.hasMarkedText() || isExternalChange {
            context.coordinator.appliesExternalChange = true
            textView.breakUndoCoalescing()
            textView.insertText(text, replacementRange: NSRange(location: 0, length: (textView.string as NSString).length))
            textView.breakUndoCoalescing()
            textView.undoManager?.setActionName(language.text(text.isEmpty ? "Clear Text" : "Replace Text"))
            context.coordinator.lastReported = text
            textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
            textView.needsDisplay = true
            context.coordinator.appliesExternalChange = false
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var focusRequest: Int?
        var appliesExternalChange = false
        /// The last value this coordinator wrote into the binding, so that a change
        /// arriving from outside can be told apart from uncommitted composition.
        var lastReported = ""

        init(text: Binding<String>, isFocused: Binding<Bool>) {
            self.text = text
            self.isFocused = isFocused
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            lastReported = textView.string
            if !appliesExternalChange, !text.wrappedValue.hasSameUTF8(as: lastReported) {
                text.wrappedValue = lastReported
            }
            textView.needsDisplay = true
        }
    }
}

final class QRTextView: NSTextView {
    var onFocusChange: ((Bool) -> Void)?
    var language: AppLanguage = .english {
        didSet {
            guard language != oldValue else { return }
            setAccessibilityLabel(language.text("QR code content"))
            needsDisplay = true
        }
    }
    private let placeholderStorage = NSTextStorage()
    private let placeholderLayout = NSLayoutManager()
    private let placeholderContainer = NSTextContainer()

    init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        isRichText = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        drawsBackground = false
        font = .systemFont(ofSize: 13)
        textColor = .labelColor
        textContainerInset = NSSize(width: 12, height: 10)
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = .width
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        setAccessibilityLabel(language.text("QR code content"))
        placeholderStorage.addLayoutManager(placeholderLayout)
        placeholderLayout.addTextContainer(placeholderContainer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onFocusChange?(false) }
        return accepted
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let font, let textContainer else { return }
        placeholderStorage.setAttributedString(NSAttributedString(
            string: language.text("Paste a link or type something to share…"),
            attributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor]
        ))
        // Use the editor's text geometry so the placeholder shares its first line.
        placeholderContainer.containerSize = textContainer.containerSize
        placeholderContainer.lineFragmentPadding = textContainer.lineFragmentPadding
        placeholderLayout.drawGlyphs(
            forGlyphRange: placeholderLayout.glyphRange(for: placeholderContainer),
            at: textContainerOrigin
        )
    }
}
