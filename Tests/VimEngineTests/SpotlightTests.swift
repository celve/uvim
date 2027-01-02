/// Spotlight shows no selection while it suggests a completion, so the block cursor was written and never seen (LIN-4783).
func testSpotlight() {
    precondition(EditorFacts.isSpotlight(engine: .appkit, identifier: "SpotlightSearchField"))
    precondition(!EditorFacts.isSpotlight(engine: .chromium, identifier: "SpotlightSearchField"), "a page may name a field anything")
    precondition(!EditorFacts.isSpotlight(engine: .appkit, identifier: nil))

    // Each leaves a block cursor at `block`, from a caret at either end of the text, inside it, and after an edit.
    for (text, caret, keys, want, block) in [
        ("safa", 4, ["i", "<C-[>"], "safa", 3), ("safa", 0, ["i", "<C-[>"], "safa", 0), ("safa", 2, ["i", "<C-[>"], "safa", 1),
        ("s", 1, ["i", "<C-[>"], "s", 0), ("safa", 4, ["i", "r", "i", "<C-[>"], "safari", 5),
        ("safa", 4, ["i", "<C-[>", "0"], "safa", 0), ("safa", 4, ["i", "<C-[>", "0", "x"], "afa", 0),
        ("set a timer", 11, ["i", "<C-[>", "b", "d", "b"], "set timer", 4), ("safa", 4, ["i", "<C-[>", "v", "h", "<C-[>"], "safa", 2),
    ] {
        var field = Sim(text: text, caret: caret, profile: axProfile)
        field.emulatesKeys = true
        field.completes = true
        for key in keys { field.feed(key) }
        let got = "\(keys): \(field.text.debugDescription) \(field.selection) completion=\(field.showsCompletion) bells=\(field.bells)"
        precondition(field.text == want && field.selection == block..<(block + 1) && field.state.field.cursor == field.selection, got)
        precondition(!field.showsCompletion && field.bells == 0 && field.waitMisses == 0 && field.unsupportedSteps == 0, got)
    }

    // Typing on brings completions back, and no other field gets the ←.
    var field = Sim(text: "safa", caret: 4, profile: axProfile)
    field.completes = true
    for key in ["i", "<C-[>", "a", "r"] { field.feed(key) }
    precondition(field.text == "safar" && field.showsCompletion)
    var plain = Sim(text: "safa", caret: 4, profile: axProfile)
    for key in ["i", "<C-[>", "0"] { plain.feed(key) }
    precondition(plain.selection == 0..<1 && plain.presses == 0)
}
