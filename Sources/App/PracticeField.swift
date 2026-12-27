import AppKit
import SwiftUI
import Vim

/// Get Started's practice text: the one field of uvim's own that uvim works in.
struct PracticeField: NSViewRepresentable {
    static let sample = """
        Press w to jump from word to word.
        Delete this line with dd, then press u to undo.
        This line has an extra extra word: dw deletes one.
        """

    let acted: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = PracticeTextView.scrollableTextView()
        scroll.autohidesScrollers = true
        guard let text = scroll.documentView as? PracticeTextView else { return scroll }
        text.acted = acted
        text.string = Self.sample
        text.setSelectedRange(NSRange(location: 0, length: 0))
        text.font = .systemFont(ofSize: 14)
        text.textContainerInset = NSSize(width: 4, height: 6)
        text.isRichText = false
        text.allowsUndo = true
        text.isContinuousSpellCheckingEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.inlinePredictionType = .no
        text.setAccessibilityIdentifier(OwnWindow.practiceField)
        text.setAccessibilityLabel("Practice text")
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}
}

final class PracticeTextView: NSTextView {
    var acted: () -> Void = {}
    private var windowTokens: [NSObjectProtocol] = []

    /// So one click both brings the window forward and starts practice.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The Esc uvim hands on in Normal mode would open the completion list.
    override func complete(_ sender: Any?) {}

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        acted()
    }

    override func becomeFirstResponder() -> Bool {
        defer { acted() }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { acted() }
        return super.resignFirstResponder()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowTokens.forEach(NotificationCenter.default.removeObserver)
        windowTokens = []
        acted()
        guard let window else { return }
        windowTokens = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { [weak self] in self?.acted() }
            }
        }
    }
}
