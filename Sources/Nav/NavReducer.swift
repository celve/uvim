#if canImport(Core)
import Core
#endif
#if canImport(Clickables)
import Clickables
#endif

struct NavReducer {
    enum Click: Equatable { case left, command, right, double }
    enum Scroll: Equatable { case down, up, left, right, halfDown, halfUp, top, bottom }
    enum State: Equatable {
        case idle, pendingG, waiting(Click?), showing(Click, [Hint], String), panes([String], String)
    }
    enum Effect: Equatable {
        case takeKeys, releaseKeys, scan(Int), show([Hint]), narrow(String), hide, navigating(Bool), insert, beep
        case click(Clickable, Click), scroll(Scroll), showPanes([String]), choose(Int)
    }

    private(set) var state = State.idle
    /// Entered from anywhere, a text field too, and kept between commands until `leave`.
    private(set) var isNavigating = false
    private var invocation = 0

    /// Whether every key is navigation's: all through that state, else from a trigger key until its labels go away.
    var isActive: Bool { isNavigating || state != .idle && state != .pendingG }

    /// Whether the key is ⌃\ by its place on the keyboard, as ⌃[ is by its own: ⌃← gives the same character.
    static func enters(_ event: KeyEvent) -> Bool { event.keyCode == 42 && event.mods == .control }

    /// Puts labels away; the navigation state goes on.
    mutating func cancel() -> [Effect] {
        defer { state = .idle }
        switch state {
        case .idle, .pendingG: return []
        case .waiting: return isNavigating ? [.hide] : [.releaseKeys]
        case .showing, .panes: return isNavigating ? [.hide] : [.hide, .releaseKeys]
        }
    }

    /// Gives every key back.
    mutating func leave() -> [Effect] {
        guard isNavigating else { return cancel() }
        defer { isNavigating = false }
        return cancel() + [.navigating(false), .releaseKeys]
    }

    var pickingPane: Bool {
        if case .waiting(nil) = state { return true }
        return false
    }

    mutating func scanned(_ token: Int, targets: [Clickable], panes: Int = 0, partial: Bool = false) -> [Effect] {
        guard token == invocation else { return [] }
        switch state {
        case .idle, .pendingG, .panes: return []
        case .waiting(nil):
            if panes == 0 { return cancel() + [.beep] }
            if panes == 1, !partial { return cancel() + [.choose(0)] }
            let names = Hint.labels(count: panes)
            state = .panes(names, "")
            return [.showPanes(names)]
        case let .waiting(click?):
            guard !targets.isEmpty else { return cancel() }
            let hints = Hint.assign(targets)
            state = .showing(click, hints, "")
            return [.show(hints)]
        case let .showing(click, old, prefix):
            guard !targets.isEmpty else { return cancel() }
            let hints = Hint.assign(targets, keeping: old)
            if !prefix.isEmpty {
                let before = Dictionary(uniqueKeysWithValues: old.map { ($0.text, $0) })
                let after = hints.filter { $0.text.hasPrefix(prefix) }
                guard !after.isEmpty else { return cancel() }
                for hint in after {
                    if hint.text == prefix { return cancel() }
                    if let prior = before[hint.text] {
                        if !prior.matches(hint) { return cancel() }
                    } else if hints.count < old.count && old.contains(where: { $0.text.hasPrefix(hint.text) }) {
                        return cancel()
                    }
                }
            }
            state = .showing(click, hints, prefix)
            return prefix.isEmpty ? [.show(hints)] : [.show(hints), .narrow(prefix)]
        }
    }

    // nil passes the key down the chain. An empty list consumes it without effects.
    // `enters` says that it is the shortcut, which starts the navigation state from anywhere.
    mutating func key(_ characters: String, mods: Mods = [], editable: Bool = false,
                      isRepeat: Bool = false, enters: Bool = false) -> [Effect]? {
        let text = mods == .shift ? characters.uppercased() : characters.lowercased()
        let pending = state == .pendingG
        if pending { state = .idle }
        guard mods.isEmpty || enters || mods == .shift else {
            // ⌃ with an arrow switches Spaces, and changes no text.
            let isSpaces = mods.isSuperset(of: [.control, .fn]) && ("\u{1c}"..."\u{1f}").contains(characters)
            return !isNavigating || mods.contains(.command) || isSpaces ? nil : cancel() + [.beep]
        }

        switch state {
        case .waiting, .showing, .panes:
            if mods.isEmpty && text == "\u{1b}" { return cancel() }
            if isRepeat { return [] }
            if enters { return enter() }
            if isNavigating && mods.isEmpty && text == "i" { return leave() + [.insert] }
            if case .waiting = state { return [] }
            if mods == .shift { return cancel() }
            // ⌫ is U+0008 as the event tap reads it, and U+007F as AppKit does.
            let back = text == "\u{8}" || text == "\u{7f}"
            guard text.count == 1 else { return cancel() }
            let next: String
            if case let .panes(names, prefix) = state {
                next = back ? String(prefix.dropLast()) : prefix + text
                guard let index = names.firstIndex(where: { $0.hasPrefix(next) }) else { return cancel() }
                if names[index] == next { return cancel() + [.choose(index)] }
                state = .panes(names, next)
            } else if case let .showing(click, hints, prefix) = state {
                next = back ? String(prefix.dropLast()) : prefix + text
                guard let first = hints.first(where: { $0.text.hasPrefix(next) }) else { return cancel() }
                if first.text == next { return (first.target.kind == .field ? leave() : cancel()) + [.click(first.target, click)] }
                state = .showing(click, hints, next)
            } else { return [] }
            return [.narrow(next)]

        case .idle, .pendingG:
            if enters { return isNavigating || isRepeat ? [] : enter() }
            let unknown: [Effect]? = !isNavigating ? nil : isRepeat ? [] : [.beep]
            guard isNavigating || !editable, mods.isEmpty || ["F", "D", "G"].contains(text) else { return unknown }
            switch text {
            case "s": return start(nil, isRepeat)
            case "f": return start(.left, isRepeat)
            case "F": return start(.command, isRepeat)
            case "r": return start(.right, isRepeat)
            case "D": return start(.double, isRepeat)
            case "j": return [.scroll(.down)]
            case "k": return [.scroll(.up)]
            case "h": return [.scroll(.left)]
            case "l": return [.scroll(.right)]
            case "d": return [.scroll(.halfDown)]
            case "u": return [.scroll(.halfUp)]
            case "G": return [.scroll(.bottom)]
            case "g":
                if pending && !isRepeat { return [.scroll(.top)] }
                if pending || !isRepeat { state = .pendingG }
                return []
            case "\u{1b}" where isNavigating: return isRepeat ? [] : leave()
            case "i" where isNavigating: return isRepeat ? [] : leave() + [.insert]
            case "\u{1b}" where pending: return []
            default: return unknown
            }
        }
    }

    private mutating func start(_ click: Click?, _ isRepeat: Bool) -> [Effect] {
        guard !isRepeat else { return [] }
        invocation += 1
        state = .waiting(click)
        return isNavigating ? [.scan(invocation)] : [.takeKeys, .scan(invocation)]
    }

    private mutating func enter() -> [Effect] {
        let held = isActive
        isNavigating = true
        return (held ? cancel() : [.takeKeys]) + [.navigating(true)]
    }
}
