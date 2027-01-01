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
    precondition(ModeTrigger.named("j") == nil && Set(ModeTrigger.table.map(\.id)) == Set(ModeTrigger.ID.allCases))
}
