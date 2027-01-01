// MARK: - Key mappings

/// The keys that change the mode, by every key code, modifier set and text that bears on them.
func testModeKeys() {
    for keyCode in 0..<128 {
        for mods in (0..<32).map(Mods.init) {
            for characters in ["", "\u{1B}", "j", "[", "\u{1C}", "\u{2}"] {
                for (escapeEngages, navigationKey) in [(false, false), (false, true), (true, false), (true, true)] {
                    let token = KeyNotation.token(
                        keyCode: keyCode, chord: mods, characters: characters, escapeEngages: escapeEngages, navigationKey: navigationKey
                    )
                    let what = "key \(keyCode) mods \(mods.rawValue) \(characters.debugDescription) gave \(token ?? "nil")"
                    if navigationKey, keyCode == 42, mods == .control {
                        precondition(token == nil, "⌃\\ is navigation's whatever it types: \(what)")
                    } else if !mods.contains(.command), mods.contains(.control), keyCode == 33 || characters == "\u{1B}" {
                        precondition(token == "<C-[>", what)
                    } else if keyCode == 53 {
                        precondition(token == (escapeEngages && mods.isDisjoint(with: [.command, .option]) ? "<Esc>" : nil), what)
                    } else {
                        precondition(token != "<C-[>" && token != "<Esc>", what)
                    }
                }
            }
        }
    }
}

func testKeyMap() {
    func step(_ pending: String?, _ next: String, after ms: UInt64 = 50, isRepeat: Bool = false, in rows: [Mapping] = [.jk]) -> KeyMap.Step {
        KeyMap.step(pending: pending.map { .init(token: $0, time: 1_000_000_000) }, next: .init(token: next, time: 1_000_000_000 + ms * 1_000_000),
                    isRepeat: isRepeat, in: rows)
    }
    precondition(step(nil, "j") == .begins(until: 1_250_000_000) && step(nil, "k") == .none && step(nil, "J") == .none)
    precondition(step("j", "k") == .completes(to: "<C-[>") && step("j", "k", after: 200) == .completes(to: "<C-[>"))
    precondition(step("j", "k", after: 201) == .none, "too late")
    precondition(step("j", "j") == .begins(until: 1_250_000_000), "the second begins one of its own")
    precondition(step("j", "a") == .none && step("k", "j") == .begins(until: 1_250_000_000))
    precondition(step(nil, "j", isRepeat: true) == .none && step("j", "k", isRepeat: true) == .none, "a repeat is no typed key")
    precondition(step(nil, "j", in: []) == .none && step("j", "k", in: []) == .none, "off until the user opts in")
    precondition(KeyMap.step(pending: .init(token: "j", time: 2), next: .init(token: "k", time: 1), isRepeat: false, in: [.jk]) == .none)
}

/// A field typed in as `Controller` has it, over a stand-in for the hub that holds its key until the next one or the clock.
private struct Typist {
    var sim: Sim
    var held: KeyMap.Key?
    var due: UInt64?
    var mappings: [Mapping] = [.jk]
    /// The field has the keyboard and no input method is selected.
    var works = true
    var now: UInt64 = 1_000_000_000

    init(_ text: String = "", _ keys: String = "i") {
        sim = Sim(text: text, caret: 0, profile: axProfile)
        sim.type(keys)
    }

    /// `key` comes `ms` after the last one; `<Nop>` is one the gate leaves to the app.
    mutating func press(_ key: String, after ms: UInt64 = 50, isRepeat: Bool = false) {
        wait(ms)
        let next = KeyMap.Key(token: key, time: now)
        let maps = key != "<Nop>" && works && sim.state.field.mode.isInserting
        switch maps ? KeyMap.step(pending: held, next: next, isRepeat: isRepeat, in: mappings) : .none {
        case .completes(let to):
            (held, due) = (nil, nil)
            sim.feed(to)
        case .begins(let until):
            giveBack()
            (held, due) = (next, until)
        case .none:
            giveBack()
            if key != "<Nop>" { sim.feed(key) }
        }
    }

    mutating func type(_ keys: String, every ms: UInt64 = 50) { for key in keys { press(String(key), after: ms) } }

    mutating func wait(_ ms: UInt64) {
        now += ms * 1_000_000
        if let due, due < now { giveBack() }
    }

    mutating func giveBack() {
        if let held { sim.feed(held.token) }
        (held, due) = (nil, nil)
    }

    var isNormal: Bool { sim.state.field.mode == .normal }
}

func testTypedMapping() {
    var enters = Typist()
    enters.type("abj")
    precondition(enters.sim.text == "ab" && enters.held?.token == "j", "the app has not seen the letter")
    enters.type("k")
    precondition(enters.sim.text == "ab" && enters.isNormal && enters.held == nil && enters.sim.bells == 0)
    enters.type("jk")
    precondition(enters.sim.text == "ab" && enters.isNormal && enters.held == nil, "both are motions in Normal mode")

    var replaces = Typist("abcd", "R")
    replaces.type("xyjk")
    // The Sim types before the text in Replace mode, where an app's keys go over it.
    precondition(replaces.sim.text == "xyabcd" && replaces.isNormal, "Replace mode too")

    for (keys, text) in [("ja", "ja"), ("jjj ", "jjj "), ("kj ", "kj "), ("jK", "jK"), ("Jk", "Jk"), ("major", "major"), ("j\u{1D458}", "j\u{1D458}")] {
        var typed = Typist()
        typed.type(keys)
        precondition(typed.sim.text == text && !typed.isNormal, "\(keys) gave \(typed.sim.text)")
    }
    var second = Typist()
    second.type("jjk")
    precondition(second.sim.text == "j" && second.isNormal, "the second j begins one of its own")

    var slow = Typist()
    slow.type("j")
    slow.wait(199)
    precondition(slow.sim.text.isEmpty)
    slow.wait(2)
    precondition(slow.sim.text == "j" && slow.held == nil, "given back at the limit")
    slow.type("k")
    precondition(slow.sim.text == "jk" && !slow.isNormal)
    // The main thread was busy, so the key after the limit is read before the timer fires.
    var late = Typist()
    late.type("j")
    late.due = nil
    late.press("k", after: 201)
    precondition(late.sim.text == "jk" && !late.isNormal, "by the events' clock, not the timer's")
    var atLimit = Typist()
    atLimit.type("j")
    atLimit.press("k", after: 200)
    precondition(atLimit.isNormal)

    var repeats = Typist()
    repeats.type("j")
    repeats.press("j", after: 150, isRepeat: true)
    precondition(repeats.sim.text == "jj" && repeats.held == nil, "a key held down types on")
    repeats.press("k", after: 30)
    precondition(repeats.sim.text == "jjk")

    var chord = Typist()
    chord.type("j")
    chord.press("<Nop>")
    precondition(chord.sim.text == "j" && chord.held == nil, "before a key the app keeps, such as a shortcut")
    for escape in ["<Esc>", "<C-[>"] {
        var escaped = Typist()
        escaped.type("aj")
        escaped.press(escape)
        precondition(escaped.sim.text == "aj" && escaped.isNormal && escaped.sim.caret == 1, escape)
    }

    var elsewhere = Typist()
    elsewhere.works = false
    elsewhere.type("jk")
    precondition(elsewhere.sim.text == "jk" && !elsewhere.isNormal, "off with an input method, or with the keyboard elsewhere")
    var changed = Typist()
    changed.type("j")
    changed.works = false
    changed.press("k", after: 80)
    precondition(changed.sim.text == "jk" && !changed.isNormal && changed.held == nil, "the second key has to qualify too")
    var off = Typist()
    off.mappings = []
    off.type("jk")
    precondition(off.sim.text == "jk" && !off.isNormal)

    var dot = Typist("one\ntwo", "A")
    dot.type("jaj jk")
    dot.type("j.")
    precondition(dot.sim.text == "onejaj \ntwojaj " && dot.sim.bells == 0, "`.` types the letters given back, and neither of jk: \(dot.sim.text)")
}
