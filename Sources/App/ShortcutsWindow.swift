import AppKit
import Core
import SwiftUI
import Vim

/// Navigation's two shortcuts, each set by pressing it while the tap's grab keeps the key from any app whose own shortcut it is.
@MainActor
final class ShortcutsWindow: NSObject, ObservableObject, NSWindowDelegate {
    enum Shortcut { case labels, state }

    static let shared = ShortcutsWindow()

    @Published private(set) var recording: Shortcut?
    @Published private(set) var problem: (row: Shortcut, reason: String)?
    @Published private(set) var labels = Prefs.navigationChord
    @Published private(set) var state = Prefs.navigationStateChord
    private var onChange: () -> Void = {}
    private var token: InputHub.Token?
    private var window: NSWindow?

    func show(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: ShortcutsView(model: self))
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.title = "Navigation Shortcuts"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }

    func record(_ shortcut: Shortcut) {
        stop()
        let token = InputHub.shared.register(.editor) { [weak self] event in
            MainActor.assumeIsolated { self?.pressed(event) }
            return true
        }
        self.token = token
        guard InputHub.shared.grab(token, onLoss: { [weak self] _ in self?.stop() }) else {
            stop()
            problem = (shortcut, "uvim cannot hear keys now. Check Accessibility, and that no password field is in use.")
            return
        }
        recording = shortcut
    }

    func stop() {
        token.map(InputHub.shared.unregister)
        token = nil
        recording = nil
        problem = nil
    }

    private func pressed(_ event: KeyEvent) {
        let chord = event.chord
        guard !event.isRepeat, let recording else { return }
        guard chord != KeyChord(keyCode: 53, mods: []) else { return stop() }
        let isVims = KeyNotation.token(for: event, profile: CapabilityProfile(available: [.nativeMotions])) != nil
        problem = chord.refusal(name: chord.name, character: chord.character, isVims: isVims).map { (recording, $0) }
        guard problem == nil else { return }
        recording == .labels ? save(labels: chord, state: state) : save(labels: labels, state: chord)
    }

    func save(labels: KeyChord, state: KeyChord?) {
        Prefs.navigationChord = labels
        Prefs.navigationStateChord = state
        self.labels = Prefs.navigationChord
        self.state = Prefs.navigationStateChord
        stop()
        onChange()
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) { stop() }

    func windowDidResignKey(_ notification: Notification) { stop() }
}

private struct ShortcutsView: View {
    @ObservedObject var model: ShortcutsWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("These work while you are in a text field. Outside one, **f** alone shows labels.").foregroundStyle(.secondary)
            row(.labels, "Show labels", model.labels.name, "Labels everything uvim finds to click.")
            row(.state, "Start NAV", model.state?.name ?? "\(model.labels.name) again", model.state == nil
                ? "Press the labels shortcut twice, or click to give NAV its own." : "Starts NAV in one press.")
            Divider()
            HStack {
                Button("Restore defaults") { model.save(labels: Prefs.standardNavigationChord, state: nil) }
                Spacer()
                Button("Done") { model.close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ shortcut: ShortcutsWindow.Shortcut, _ title: String, _ keys: String, _ note: String) -> some View {
        let isRecording = model.recording == shortcut, problem = model.problem?.row == shortcut ? model.problem?.reason : nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer()
                Button { isRecording ? model.stop() : model.record(shortcut) } label: {
                    Group { if isRecording { Text("Press a shortcut…") } else { KeyCap(keys) } }.frame(minWidth: 150)
                }
                .overlay { if isRecording { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2) } }
                .accessibilityLabel("\(title): \(isRecording ? "press a shortcut" : keys)")
            }
            Text(problem ?? (isRecording ? "Esc keeps the one you have." : note))
                .font(.callout)
                .foregroundStyle(problem == nil ? Color.secondary : .orange)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
