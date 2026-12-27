import AppKit
import Core
import SwiftUI
import Vim

/// Asks for one of navigation's shortcuts by having it pressed. It hears keys from the tap, before any app's own shortcut takes them.
@MainActor
final class ShortcutRecorder: NSObject, ObservableObject, NSWindowDelegate {
    enum Shortcut {
        case labels, state

        /// What is set now, as the menu says it.
        @MainActor var name: String {
            switch self {
            case .labels: Prefs.navigationChord.name
            case .state: Prefs.navigationStateChord?.name ?? "\(Prefs.navigationChord.name) twice"
            }
        }

        var purpose: String {
            switch self {
            case .labels: "Press the shortcut that shows labels, in text fields too."
            case .state: "Press the shortcut that keeps every key for navigation until you press Esc."
            }
        }

        @MainActor var standard: String { self == .labels ? "Use \(Prefs.standardNavigationChord.name)" : "Use the Labels Shortcut Twice" }

        /// nil goes back to what a new install has.
        @MainActor func set(_ chord: KeyChord?) {
            switch self {
            case .labels: Prefs.navigationChord = chord ?? Prefs.standardNavigationChord
            case .state: Prefs.navigationStateChord = chord
            }
        }
    }

    static let shared = ShortcutRecorder()

    @Published private(set) var problem: String?
    private(set) var shortcut = Shortcut.labels
    private var onChange: () -> Void = {}
    private var panel: NSPanel?
    private var token: InputHub.Token?

    func record(_ shortcut: Shortcut, onChange: @escaping () -> Void) {
        close()
        self.shortcut = shortcut
        self.onChange = onChange
        // Not activating, so the front app stays in front and the grab lasts.
        let panel = NSPanel(contentViewController: NSHostingController(rootView: RecorderView(recorder: self)))
        panel.styleMask = [.titled, .closable, .nonactivatingPanel]
        panel.title = "Keyboard Navigation"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        self.panel = panel
        let token = InputHub.shared.register(.editor) { [weak self] event in
            MainActor.assumeIsolated { self?.pressed(event) }
            return true
        }
        self.token = token
        let hears = InputHub.shared.grab(token) { [weak self] _ in self?.close() }
        problem = hears ? nil : "uvim cannot hear keys now. Accessibility may be off, or a password field in use."
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    private func pressed(_ event: KeyEvent) {
        let chord = event.chord
        guard !event.isRepeat else { return }
        guard chord != KeyChord(keyCode: 53, mods: []) else { return close() }
        let isVims = KeyNotation.token(for: event, profile: CapabilityProfile(available: [.nativeMotions])) != nil
        problem = chord.refusal(name: chord.name, character: chord.character, isVims: isVims)
        if problem == nil { choose(chord) }
    }

    func choose(_ chord: KeyChord?) {
        shortcut.set(chord)
        close()
        onChange()
    }

    func close() { panel?.close() }

    /// The user went back to the app, whose keys these are.
    func windowDidResignKey(_ notification: Notification) { close() }

    func windowWillClose(_ notification: Notification) {
        token.map(InputHub.shared.unregister)
        token = nil
        panel = nil
    }
}

private struct RecorderView: View {
    @ObservedObject var recorder: ShortcutRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(recorder.shortcut.purpose).font(.headline)
            Text(recorder.problem ?? "Now: \(recorder.shortcut.name)")
                .foregroundStyle(recorder.problem == nil ? .secondary : Color.red)
            HStack {
                Button(recorder.shortcut.standard) { recorder.choose(nil) }
                Spacer()
                Button("Cancel") { recorder.close() }
            }
        }
        .padding(20)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }
}
