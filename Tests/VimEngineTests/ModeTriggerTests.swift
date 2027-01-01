// MARK: - Mode triggers

func triggers(_ escapeEngages: Bool) -> Set<ModeTrigger.ID> { escapeEngages ? [.controlBracket, .escape] : [.controlBracket] }

/// The keys' rules as they stood before the table, each in a file of its own.
private func before(_ keyCode: Int, _ mods: Mods, _ characters: String) -> ModeTrigger.ID? {
    if keyCode == 42, mods == .control { return .navigation }
    if mods.contains(.command) { return nil }
    if mods.contains(.control), characters == "\u{1B}" || keyCode == 33 { return .controlBracket }
    return keyCode == 53 && !mods.contains(.option) ? .escape : nil
}

func testModeTriggers() {
    for keyCode in 0..<128 {
        for mods in (0..<32).map(Mods.init) {
            for characters in ["", "\u{1B}", "j", "[", "\u{1C}"] where keyCode != 42 || characters != "\u{1B}" {
                let pressed = ModeTrigger.pressed(keyCode: keyCode, mods: mods, characters: characters)
                precondition(pressed?.id == before(keyCode, mods, characters), "key \(keyCode) mods \(mods.rawValue) \(characters)")
            }
        }
    }
    let bracket = (keyCode: 53, mods: Mods.control, characters: "\u{1B}")
    precondition(ModeTrigger.pressed(keyCode: bracket.keyCode, mods: bracket.mods, characters: bracket.characters)?.id == .controlBracket,
                 "⌃Esc is ⌃[ first, as it types the same")
    precondition(ModeTrigger.pressed(keyCode: 53, mods: [], characters: "\u{1B}", among: [.controlBracket]) == nil, "Esc under the ⌃[ setting")
    precondition(KeyNotation.token(keyCode: 42, chord: .control, characters: "\u{1C}", triggers: Set(ModeTrigger.ID.allCases)) == nil,
                 "⌃\\ is navigation's, never Vim's")

    func rules(_ token: String) -> (ModeTrigger.Target, ModeTrigger.Scope, ModeTrigger.Composing, ModeTrigger.Idle) {
        let row = ModeTrigger.named(token)!
        return (row.enters, row.scope, row.composing, row.idle)
    }
    precondition(rules("<Esc>") == (.normalMode, .textField, .cancels, .app))
    precondition(rules("<C-[>") == (.normalMode, .textField, .commits, .uvim))
    precondition(rules("<C-\\>") == (.navigation, .anywhere, .leaves, .uvim))
    let jk = ModeTrigger.typed("j", "k", after: 200_000_000, among: [.jk])!
    precondition(jk.token == "<C-[>" && jk.enters == .normalMode && jk.scope == .textField && jk.composing == .off)
    precondition(ModeTrigger.typed("j", "k", after: 200_000_001, among: [.jk]) == nil && ModeTrigger.typed("k", "j", after: 0, among: [.jk]) == nil)
    precondition(ModeTrigger.typed("j", "k", after: 0, among: triggers(true)) == nil, "off until the user opts in")
    precondition(jk.works(inField: true, methodSelected: false) && !jk.works(inField: false, methodSelected: false))
    precondition(!jk.works(inField: true, methodSelected: true))
    for id in ModeTrigger.ID.allCases where id != .jk {
        let row = ModeTrigger.table.first { $0.id == id }!
        precondition(row.works(inField: true, methodSelected: true) && row.works(inField: false, methodSelected: false) == (id == .navigation))
    }
    precondition(ModeTrigger.lettered("k", after: nil, among: [.jk]) == nil && ModeTrigger.lettered("j", after: "j", among: [.jk]) == jk)
    precondition(ModeTrigger.named("j") == nil && Set(ModeTrigger.table.map(\.id)) == Set(ModeTrigger.ID.allCases))
}

// MARK: - jk

/// A field typed in as `Controller` has it: each key settles the one held before it, and the clock gives a held one back.
private struct Typist {
    var sim: Sim
    var hold = KeyHold<String>()
    var on: Set<ModeTrigger.ID> = [.controlBracket, .escape, .jk]
    var inField = true
    var inputMethod = false
    var now: UInt64 = 1_000_000_000
    var due: UInt64?

    init(_ text: String = "", _ keys: String = "i") {
        sim = Sim(text: text, caret: 0, profile: axProfile)
        sim.type(keys)
    }

    /// `key` comes `ms` after the last one; `<Nop>` is one the gate leaves to the app.
    mutating func press(_ key: String, after ms: UInt64 = 50, isRepeat: Bool = false) {
        wait(ms)
        let token = key == "<Nop>" ? nil : key
        let trigger = token.flatMap { ModeTrigger.lettered($0, after: hold.held?.token, among: on) }
        let works = sim.state.field.mode.isInserting && trigger?.works(inField: inField, methodSelected: inputMethod) == true
        let (released, verdict) = hold.key(token, isRepeat: isRepeat, at: now, event: works ? key : nil, among: on)
        if let released { sim.feed(released.token) }
        switch verdict {
        case .pass: if let token { sim.feed(token) }
        case .hold(let limit): due = now + limit
        case .enter(let trigger, let first):
            precondition(first.event == "j")
            sim.feed(trigger.token)
        }
    }

    mutating func type(_ keys: String, every ms: UInt64 = 50) { for key in keys { press(String(key), after: ms) } }

    mutating func wait(_ ms: UInt64) {
        now += ms * 1_000_000
        if let due, due < now { release() }
    }

    mutating func release() {
        if let key = hold.release() { sim.feed(key.token) }
        due = nil
    }

    var isNormal: Bool { sim.state.field.mode == .normal }
}

func testTypedTrigger() {
    var enters = Typist()
    enters.type("abj")
    precondition(enters.sim.text == "ab" && enters.hold.held?.token == "j", "the app has not seen the letter")
    enters.type("k")
    precondition(enters.sim.text == "ab" && enters.isNormal && enters.hold.held == nil && enters.sim.bells == 0)
    enters.type("jk")
    precondition(enters.sim.text == "ab" && enters.isNormal && enters.hold.held == nil, "both are motions in Normal mode")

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
    precondition(slow.sim.text == "j" && slow.hold.held == nil, "given back at the limit")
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
    precondition(repeats.sim.text == "jj" && repeats.hold.held == nil, "a key held down types on")
    repeats.press("k", after: 30)
    precondition(repeats.sim.text == "jjk")

    var chord = Typist()
    chord.type("j")
    chord.press("<Nop>")
    precondition(chord.sim.text == "j" && chord.hold.held == nil, "before a key the app keeps, such as a shortcut")
    for escape in ["<Esc>", "<C-[>"] {
        var escaped = Typist()
        escaped.type("aj")
        escaped.press(escape)
        precondition(escaped.sim.text == "aj" && escaped.isNormal && escaped.sim.caret == 1, escape)
    }

    var composing = Typist()
    composing.inputMethod = true
    composing.type("jk")
    precondition(composing.sim.text == "jk" && !composing.isNormal, "off while an input method is selected")
    for leaves in [false, true] {
        var changed = Typist()
        changed.type("j")
        if leaves { changed.inField = false } else { changed.inputMethod = true }
        changed.press("k", after: 80)
        precondition(changed.sim.text == "jk" && !changed.isNormal && changed.hold.held == nil, "the second letter has to qualify too")
    }
    var off = Typist()
    off.on = triggers(true)
    off.type("jk")
    precondition(off.sim.text == "jk" && !off.isNormal)

    var dot = Typist("one\ntwo", "A")
    dot.type("jaj jk")
    dot.type("j.")
    precondition(dot.sim.text == "onejaj \ntwojaj " && dot.sim.bells == 0, "`.` types the letters given back, and neither of jk: \(dot.sim.text)")
}
