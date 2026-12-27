import AppKit
import Core
import SwiftUI

/// The uvim Help window, uvim's one window: Get Started, Keys and Icons, with the tutorial linked from each.
@MainActor
final class HelpWindow: ObservableObject {
    static let shared = HelpWindow()
    static let tutorialURL = URL(string: "https://github.com/celve/uvim/blob/main/docs/tutorial.md")!

    @Published var tab = HelpTab.getStarted
    @Published private(set) var step = SetupStep.accessibility(.notGranted)
    @Published private(set) var normalKey = "Esc"
    @Published private(set) var vimOn = true
    private var window: NSWindow?

    private init() {}

    func update(step: SetupStep, normalKey: String, vimOn: Bool) {
        if step != self.step { self.step = step }
        if normalKey != self.normalKey { self.normalKey = normalKey }
        if vimOn != self.vimOn { self.vimOn = vimOn }
    }

    /// Opens on Keys once setup is done, otherwise on Get Started, unless the caller names a tab.
    func show(_ tab: HelpTab? = nil) {
        self.tab = tab ?? HelpGuide.openingTab(step)
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        // uvim is an agent app, so its window comes forward only once uvim itself is active.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: HelpRoot(help: self))
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.title = "uvim Help"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        return window
    }

    var actions: HelpActions {
        HelpActions(
            allowAccessibility: {
                // The prompt is what lists uvim under Accessibility, so a first launch's pane has its switch.
                _ = AX.ensureTrusted()
                Self.openPrivacyPane("Privacy_Accessibility")
            },
            openInputMonitoring: { Self.openPrivacyPane("Privacy_ListenEvent") },
            openTutorial: { NSWorkspace.shared.open(Self.tutorialURL) },
            quit: { NSApplication.shared.terminate(nil) },
            close: { [weak self] in self?.window?.close() }
        )
    }

    static func openPrivacyPane(_ anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        NSWorkspace.shared.open(url)
    }
}

struct HelpActions {
    var allowAccessibility: () -> Void
    var openInputMonitoring: () -> Void
    var openTutorial: () -> Void
    var quit: () -> Void
    var close: () -> Void
}

private struct HelpRoot: View {
    @ObservedObject var help: HelpWindow

    var body: some View {
        HelpView(step: help.step, normalKey: help.normalKey, vimOn: help.vimOn, tab: $help.tab, actions: help.actions)
    }
}

struct HelpView: View {
    let step: SetupStep
    let normalKey: String
    var vimOn = true
    @Binding var tab: HelpTab
    let actions: HelpActions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Section", selection: $tab) {
                Text(step == .done ? "Get Started ✓" : "Get Started").tag(HelpTab.getStarted)
                Text("Keys").tag(HelpTab.keys)
                Text("Icons").tag(HelpTab.icons)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            switch tab {
            case .getStarted:
                if step == .done {
                    SetUpView(normalKey: normalKey, openTutorial: actions.openTutorial, showKeys: { tab = .keys })
                } else {
                    ChecklistView(step: step, normalKey: normalKey, vimOn: vimOn, actions: actions)
                }
            case .keys: KeysView(normalKey: normalKey)
            case .icons: IconsView()
            }

            Divider()
            HStack {
                Button("Full tutorial in TextEdit, about 20 minutes ↗", action: actions.openTutorial)
                    .buttonStyle(.link)
                Spacer()
                if case .accessibility = step {
                    Button("Quit uvim", action: actions.quit)
                } else {
                    Button("Done", action: actions.close).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChecklistView: View {
    let step: SetupStep
    let normalKey: String
    let vimOn: Bool
    let actions: HelpActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set up uvim").font(.headline)
                    Text("Three steps, about a minute.").foregroundStyle(.secondary)
                }
            }
            StepRow(number: 1, state: .done, title: "Install uvim") {}
            if case .accessibility(let standing) = step {
                StepRow(number: 2, state: .current, title: "Allow Accessibility") {
                    AccessibilityStep(standing: standing, actions: actions)
                }
                StepRow(number: 3, state: .todo, title: "Try your first command") {
                    Text("Click in a text field and press \(normalKey).").foregroundStyle(.secondary)
                }
            } else {
                StepRow(number: 2, state: .done, title: "Accessibility allowed") {}
                StepRow(number: 3, state: .current, title: "Try your first command") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Click in a text field, such as a new TextEdit document, and press \(keyText(normalKey)). The menu-bar icon turns to **n** and keys become commands. \(keyText("i")) types again.")
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Image(systemName: MenuBarIcon.insert.symbolName)
                            KeyCap(normalKey)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Image(systemName: MenuBarIcon.normal.symbolName)
                        }
                        .font(.title3)
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                        if vimOn {
                            Waiting("Waiting for Normal mode…")
                        } else {
                            Label {
                                Text("Vim Mode is switched off, so keys only type. Switch on **Vim Mode** in uvim's menu first.")
                            } icon: {
                                Image(systemName: MenuBarIcon.off.symbolName).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct AccessibilityStep: View {
    let standing: AccessStanding
    let actions: HelpActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch standing {
            case .notGranted:
                Text("uvim reads and edits the field you type in, and nothing you type leaves your Mac. It's the only permission uvim asks for, and password fields are never touched.")
                    .foregroundStyle(.secondary)
                SettingsPicture()
                Button("Open Accessibility Settings", action: actions.allowAccessibility)
                    .buttonStyle(.borderedProminent)
                Waiting("Waiting… this ticks itself.")
            case .starting:
                Waiting("Allowed. Starting uvim…")
            case .inputMonitoringOff:
                Text("macOS also has Input Monitoring switched off for uvim. Switch uvim on there, then quit uvim and open it again.")
                    .foregroundStyle(.secondary)
                Button("Open Input Monitoring Settings", action: actions.openInputMonitoring)
            case .relaunchNeeded:
                Text("Allowed, but uvim could not restart itself. Quit uvim and open it again.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A picture of the switch to flip, drawn rather than a Toggle so it never reads as one that works here.
private struct SettingsPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("System Settings › Privacy & Security › Accessibility")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
                Text("uvim")
                Spacer()
                Text("switch on →").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                Capsule().fill(.quaternary).frame(width: 30, height: 18)
                    .overlay(alignment: .leading) {
                        Circle().fill(.white).shadow(radius: 0.5).frame(width: 14, height: 14).padding(.leading, 2)
                    }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("In System Settings, Privacy & Security, Accessibility: switch uvim on.")
    }
}

private struct SetUpView: View {
    let normalKey: String
    let openTutorial: () -> Void
    let showKeys: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(.green)
            Text("You're set").font(.headline)
            Text("That **n** in the menu bar is Normal mode. \(keyText("i")) types again, \(keyText(normalKey)) comes back.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Card(symbol: "play.fill", title: "Next: the tutorial",
                 detail: "Eleven short lessons in TextEdit, about 20 minutes.", go: "Open ↗", prominent: true,
                 action: openTutorial)
            Card(symbol: "command", title: "Or keep a cheat sheet",
                 detail: "The essentials on one screen.", go: "Keys ›", prominent: false, action: showKeys)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Card: View {
    let symbol: String
    let title: String
    let detail: String
    let go: String
    let prominent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(.white).frame(width: 28, height: 28)
                    .background(prominent ? Color.accentColor : Color.secondary, in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text(go).fontWeight(.semibold).foregroundStyle(prominent ? Color.accentColor : .primary)
            }
            .padding(10)
            .contentShape(Rectangle())
            .background(prominent ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

private enum StepState { case done, current, todo }

private struct StepRow<Detail: View>: View {
    let number: Int
    let state: StepState
    let title: String
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if state == .done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Image(systemName: "\(number).circle").foregroundStyle(state == .current ? Color.accentColor : .secondary)
                }
            }
            .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold)
                if state != .done { detail() }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(state == .current ? AnyShapeStyle(.background) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            if state == .current { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
        }
        .opacity(state == .todo ? 0.55 : 1)
    }
}

private struct Waiting: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

private struct KeysView: View {
    let normalKey: String

    private var groups: [(String, [(String, String)])] { [
        ("Modes", [(normalKey, "commands"), ("i a", "type before / after"), ("o O", "new line below / above"), ("v", "select")]),
        ("Move", [("h j k l", "← ↓ ↑ →"), ("w b e", "word on / back / end"), ("0 $", "line start / end"), ("gg G", "first / last line"), ("f x", "jump to next x")]),
        ("Edit", [("x", "delete a letter"), ("dd dw", "delete line / word"), ("ciw", "change word"), ("yy p", "copy line, paste"), ("u ⌃R", "undo, redo"), (".", "repeat last change")]),
        ("Search", [("/text ⏎", "find text"), ("n N", "next / previous")]),
    ] }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            column(groups[0...1])
            column(groups[2...3])
        }
    }

    private func column(_ groups: ArraySlice<(String, [(String, String)])>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups, id: \.0) { title, rows in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                        ForEach(rows, id: \.0) { keys, meaning in
                            GridRow {
                                HStack(spacing: 3) { ForEach(keys.split(separator: " ").map(String.init), id: \.self) { KeyCap($0) } }
                                Text(meaning).font(.callout)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct IconsView: View {
    private static let rows: [(MenuBarIcon, String)] = [
        (.insert, "Insert mode: keys type"),
        (.normal, "Normal mode: keys are commands"),
        (.visual, "Visual mode: commands act on the selection"),
        (.replace, "Replace mode: keys type over the text"),
        (.navigation, "Navigation has the keys: Esc types again"),
        (.idle, "uvim is not working where you're typing"),
        (.permissionMissing, "uvim can't receive keys yet: Get Started says why"),
        (.off, "Vim Mode is off in the menu"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("THE MENU-BAR ICON").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
                ForEach(Self.rows, id: \.0.symbolName) { icon, meaning in
                    GridRow {
                        Image(systemName: icon.symbolName).font(.title3)
                        Text(meaning)
                    }
                }
            }
            Text("Terminals and code editors start Off. **Vim in _App_** in the menu sets each app to Auto, Off or Force.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }

    var body: some View {
        Text(key)
            .font(.system(.callout, design: .monospaced).weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .frame(minWidth: 20)
            .background(.background, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.tertiary))
    }
}

/// A key name set in monospace inside running text.
private func keyText(_ name: String) -> Text {
    Text(name).font(.system(.body, design: .monospaced).weight(.semibold))
}
