// MARK: - The caret repair after a `caretOff` (LIN-3660)

private func repaired(_ sim: Sim) -> [Audit.Verdict?] { sim.repairs.map { $0.audit?.verdict } }

private func keyed(_ text: String, caret: Int) -> Sim {
    var sim = Sim(text: text, caret: caret, profile: keyProfile)
    sim.emulatesKeys = true
    return sim
}

func testCaretRepair() {
    // Slack 4.53.287's `x`: ⌫ leaves the next character selected, and a selection write puts the caret back.
    var written = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    written.selectsAfterDelete = true
    written.type("x")
    precondition(written.audits.last?.verdict == .caretOff && repaired(written) == [.met] && written.repairs[0].followed == nil)
    precondition(written.text == "hello orld" && written.selection == 6..<6 && written.state.field.cursor == nil)
    written.type("iZ")
    precondition(written.text == "hello Zorld", "typing goes in at the caret, not over the character")

    var byKeys = keyed("hello world", caret: 6)
    byKeys.selectsAfterDelete = true
    byKeys.type("x")
    precondition(byKeys.audits.last?.verdict == .caretOff && repaired(byKeys) == [.met] && byKeys.selection == 6..<6)

    // Web content whose offsets answer is not learned yet, where no break comes before the caret to be left out of a count.
    var webKit = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    webKit.webContent = true
    webKit.learn(with: Sim.Learner(probed: deleteBackTyping))
    webKit.selectsAfterDelete = true
    webKit.type("x")
    precondition(repaired(webKit) == [.met] && webKit.selection == 6..<6)

    // sol, rounds 2 and 3: a break before the caret holds the move, since no read there confirms the offsets, but ← still
    // collapses the selection the field left, so Insert types beside the word, not over the space.
    var below = Sim(text: "abc\nhello world", caret: 4, profile: deleteBackTyping)
    below.webContent = true
    below.learn(with: Sim.Learner(probed: deleteBackTyping))
    below.emulatesKeys = true
    below.selectsAfterDelete = true
    below.type("ciw")
    precondition(below.repairs.map(\.held) == [.offsets] && below.state.field.mode == .insert && below.selection == 4..<4)
    below.type("Z")
    precondition(below.text == "abc\nZ world")

    // sol, round 3: writes that stay broken leave the selection to ←, which needs none.
    var swallowed = Sim(text: "hello world", caret: 0, profile: deleteBackTyping)
    swallowed.emulatesKeys = true
    swallowed.selectsAfterDelete = true
    swallowed.type("vl")
    swallowed.swallowsSelect = true
    swallowed.type("c")
    precondition(repaired(swallowed) == [.caretOff] && swallowed.state.field.mode == .insert && swallowed.selection == 0..<0)
    swallowed.type("Z")
    precondition(swallowed.text == "Zello world")

    // sol, round 4: Insert's start is where a read after the ← finds the caret, not the selection's start.
    var rebound = Sim(text: "hello world", caret: 0, profile: deleteBackTyping)
    rebound.emulatesKeys = true
    rebound.selectsAfterDelete = true
    rebound.type("vl")
    rebound.swallowsSelect = true
    rebound.reboundChords = [.left: .right]
    rebound.type("c")
    precondition(rebound.selection == 1..<1 && rebound.state.field.insertStart == 1 && rebound.repairs.last?.followed == 1..<1)

    // sol, round 4: where neither a write nor ← collapses it, no command enters Insert mode over it until one does.
    var stranded = Sim(text: "hello world", caret: 0, profile: deleteBackTyping)
    stranded.emulatesKeys = true
    stranded.selectsAfterDelete = true
    stranded.type("vl")
    stranded.swallowsSelect = true
    stranded.ignoredChords = [.left]
    stranded.type("c")
    precondition(stranded.state.field.mode == .normal && stranded.selection == 0..<1 && stranded.bells == 0)
    stranded.type("i")
    precondition(stranded.state.field.mode == .normal && stranded.bells == 1)
    // sol, round 5: a read that answers no range does not show the selection gone.
    stranded.reads = { _, _ in 500 }
    stranded.type("i")
    precondition(stranded.state.field.mode == .normal && stranded.bells == 2 && stranded.text == "ello world")
    stranded.reads = nil
    stranded.ignoredChords = []
    stranded.type("iZ")
    precondition(stranded.text == "Zello world")

    // sol, round 6: a read after the ← is checked for itself, and here the ← landed past the break.
    var landed = Sim(text: "hello\nworld", caret: 0, profile: deleteBackTyping)
    landed.emulatesKeys = true
    landed.selectsAfterDelete = true
    landed.reads = omitsBreaks
    landed.learn(with: Sim.Learner(probed: deleteBackTyping))
    landed.type("vl")
    landed.swallowsSelect = true
    landed.reboundChords = [.left: .documentEnd]
    landed.type("c")
    precondition(landed.selection == 10..<10 && landed.state.field.insertStart == 0 && landed.repairs.last?.followed == nil)

    // sol, round 7: a read at the first break's own offset is also the caret just past it.
    for text in ["hello\n", "hello\n\n"] {
        var edge = Sim(text: text, caret: 0, profile: deleteBackTyping)
        edge.emulatesKeys = true
        edge.selectsAfterDelete = true
        edge.reads = omitsBreaks
        edge.learn(with: Sim.Learner(probed: deleteBackTyping))
        edge.type("vl")
        edge.swallowsSelect = true
        edge.reboundChords = [.left: .documentEnd]
        edge.type("c")
        precondition(edge.state.field.insertStart == 0 && edge.repairs.last?.followed == nil, text.debugDescription)
    }

    // sol, round 6: a collapse no read confirms keeps the selection it was pressed on.
    var unread = keyed("ab\ncd", caret: 3)
    unread.reads = omitsBreaks
    unread.type("i")
    unread.selection = 3..<4
    let unreadReading = unread.snapshot(anchor: nil)
    unread.reads = { _, _ in 500 }
    unread.ignoredChords = [.left, .right]
    let unreadRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: "ab\ncd", selection: 3..<3), before: FieldSnapshot(capabilities: keyProfile, text: "ab\ncd", selection: 1..<1),
        after: unreadReading.snapshot, reading: unreadReading, host: &unread
    )
    precondition(unreadRepair.leftInsert && unread.loop.stranded?.selection == 2..<3)
    unread.reads = omitsBreaks
    unread.type("i")
    precondition(unread.state.field.mode == .normal && unread.bells == 1)

    // Codex on #108: the move's own audit unanswered still leaves the selection the first read showed to ← and the gate.
    var blind = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    blind.emulatesKeys = true
    blind.type("i")
    blind.selection = 6..<7
    let blindReading = blind.snapshot(anchor: nil)
    blind.swallowsSelect = true
    blind.reads = { _, _ in 500 }
    blind.ignoredChords = [.left, .right]
    let blindRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: "hello world", selection: 6..<6), before: FieldSnapshot(capabilities: deleteBackTyping, text: "hello world", selection: 6..<6),
        after: blindReading.snapshot, reading: blindReading, host: &blind
    )
    precondition(blindRepair.audit?.verdict == .unreadable && blindRepair.leftInsert && blind.state.field.mode == .normal)
    precondition(blind.loop.stranded?.selection == 6..<7 && blind.presses == 0)
    blind.type("i")
    precondition(blind.state.field.mode == .normal && blind.bells == 1)
    blind.unreadableSelection = true
    blind.ignoredChords = []
    blind.type("i")
    precondition(blind.state.field.mode == .normal && blind.bells == 2 && blind.selection == 6..<7, "no read, no ←")
    blind.unreadableSelection = false
    // sol, round 10: a caret placed since takes no ← at the next Insert, though the command's read still answers no range.
    blind.refocus(.sameElement, text: "hello world", caret: 6)
    blind.ignoredChords = []
    let pressed = blind.presses
    blind.type("i")
    precondition(blind.state.field.mode == .insert && blind.presses == pressed && blind.loop.stranded == nil)
    blind.reads = nil
    blind.type("Z")
    precondition(blind.text == "hello Zworld", blind.text)

    // sol, round 9: where the move did collapse it, no ← moves the caret it placed.
    var placed = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    placed.emulatesKeys = true
    placed.type("i")
    placed.selection = 6..<7
    let placedReading = placed.snapshot(anchor: nil)
    placed.reads = { _, _ in 500 }
    let placedRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: "hello world", selection: 6..<6), before: FieldSnapshot(capabilities: deleteBackTyping, text: "hello world", selection: 6..<6),
        after: placedReading.snapshot, reading: placedReading, host: &placed
    )
    precondition(placedRepair.audit?.verdict == .unreadable && !placedRepair.leftInsert && placed.presses == 0)
    precondition(placed.selection == 6..<6 && placed.state.field.mode == .insert && placed.state.field.insertStart == 6)
    placed.reads = nil
    placed.type("Z")
    precondition(placed.text == "hello Zworld", placed.text)

    // sol, round 5: another field's selection is its own.
    var elsewhere = Sim(text: "hello world", caret: 0, profile: deleteBackTyping)
    elsewhere.emulatesKeys = true
    elsewhere.selectsAfterDelete = true
    elsewhere.type("vl")
    elsewhere.swallowsSelect = true
    elsewhere.ignoredChords = [.left]
    elsewhere.type("c")
    elsewhere.refocus(.sameDocument, text: "ello world", caret: 0)
    elsewhere.selection = 0..<1
    elsewhere.type("i")
    precondition(elsewhere.state.field.mode == .insert && elsewhere.bells == 0)

    // The field ignores the move: uvim takes the selection as its cursor.
    var stuck = keyed("hello world", caret: 6)
    stuck.selectsAfterDelete = true
    stuck.ignoredChords = [.left, .right]
    stuck.type("x")
    precondition(repaired(stuck) == [.caretOff] && stuck.repairs[0].followed == 6..<7)
    precondition(stuck.selection == 6..<7 && stuck.state.field.cursor == 6..<7)
    stuck.ignoredChords = []
    stuck.type("iZ")
    precondition(stuck.text == "hello Zorld", "the next command collapses the selection first, as it does the block cursor")

    // sol, round 1: in Insert mode such a selection would be typed over, so Insert mode ends as after an aborted run.
    var changed = keyed("hello world", caret: 0)
    changed.selectsAfterDelete = true
    changed.ignoredChords = [.left, .right]
    changed.type("ciw")
    precondition(changed.text == " world" && changed.selection == 0..<1 && changed.repairs.last?.leftInsert == true)
    precondition(changed.state.field.mode == .normal && changed.state.field.cursor == 0..<1)
    changed.ignoredChords = []
    changed.type("iZ")
    precondition(changed.text == "Z world")

    // Chromium counts a caret without the breaks before it (LIN-1533): such a read moves nothing and teaches state nothing.
    var misread = keyed("single line", caret: 0)
    misread.reads = omitsBreaks
    misread.type("yy")
    misread.type("P")
    precondition(misread.audits.last == Audit(.caretOff, want: 12..<12, got: 11..<11))
    precondition(misread.repairs.last?.held == .offsets && misread.repairs.last?.followed == nil)
    precondition(misread.selection == 12..<12, "the field's caret is where the goal has it, and stays")

    var opened = keyed("single line", caret: 0)
    opened.reads = omitsBreaks
    opened.type("oA")
    precondition(opened.repairs.map(\.held) == [.offsets] && opened.state.field.insertStart == 12)
    opened.feed("<Esc>")
    opened.type("gggiZ")
    precondition(opened.text == "single line\nZA", "sol, round 1: `gi` goes back where Insert began")

    // In Insert mode, where the caret will not move, Insert's start is the caret as read.
    var typing = keyed("hello world", caret: 6)
    typing.type("i")
    typing.selection = 2..<2
    typing.ignoredChords = [.left, .right]
    let typingReading = typing.snapshot(anchor: nil)
    let typingRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: "hello world", selection: 6..<6), before: FieldSnapshot(capabilities: keyProfile, text: "hello world", selection: 4..<4),
        after: typingReading.snapshot, reading: typingReading, host: &typing
    )
    precondition(typingRepair.audit?.verdict == .caretOff && typingRepair.followed == 2..<2 && typing.state.field.insertStart == 2)

    // A read with a break before it moves nothing and sets no Insert start; where ← will not collapse the selection it shows,
    // Insert mode ends, and its offsets become no cursor that a later write would act on.
    var crossed = keyed("ab\ncd", caret: 3)
    crossed.reads = omitsBreaks
    crossed.type("i")
    crossed.selection = 3..<4
    crossed.ignoredChords = [.left, .right]
    let began = crossed.state.field.insertStart
    let crossedReading = crossed.snapshot(anchor: nil)
    let crossedRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: "ab\ncd", selection: 3..<3), before: FieldSnapshot(capabilities: keyProfile, text: "ab\ncd", selection: 1..<1),
        after: crossedReading.snapshot, reading: crossedReading, host: &crossed
    )
    precondition(crossedRepair.held == .offsets && crossedRepair.leftInsert && crossedRepair.followed == nil)
    precondition(crossed.state.field.mode == .normal && crossed.state.field.insertStart == began && crossed.state.field.cursor == nil)
    crossed.refocus(.newSession)
    precondition(crossed.selection == 3..<4, "sol, round 3: leaving the field writes nothing from those offsets")

    // A move longer than a repair may press is not made, and state follows the read.
    let long = String(repeating: "a", count: 300)
    var far = keyed(long, caret: 0)
    let farReading = far.snapshot(anchor: nil)
    let farRepair = CommandLoop<Sim>.repairCaret(
        goal: Goal(text: long, selection: 150..<150), before: farReading.snapshot, after: farReading.snapshot, reading: farReading,
        host: &far
    )
    precondition(farRepair.held == .plan && farRepair.followed == 0..<0 && far.presses == 0 && far.selection == 0..<0)

    // Met, and an aborted run, repair nothing.
    var met = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    met.type("x")
    precondition(met.audits.map(\.verdict) == [.met] && met.repairs.isEmpty)
    var ignored = Sim(text: "hello world", caret: 6, profile: noCursorProfile)
    ignored.swallowsReplace = true
    ignored.type("x")
    precondition(ignored.audits.map(\.verdict) == [.noEffect] && ignored.repairs.isEmpty)

    // The block cursor the goal draws is drawn again from where the caret reads.
    var drawn = Sim(text: "hello orld", caret: 2, profile: axProfile)
    let reading = drawn.snapshot(anchor: nil)
    let goal = Goal(text: "hello orld", selection: 6..<6, cursor: 6..<7, acted: 6..<7)
    let before = FieldSnapshot(capabilities: axProfile, text: "hello world", selection: 6..<6)
    let repair = CommandLoop<Sim>.repairCaret(goal: goal, before: before, after: reading.snapshot, reading: reading, host: &drawn)
    precondition(repair.audit?.verdict == .met && repair.followed == nil)
    precondition(drawn.selection == 6..<7 && drawn.state.field.cursor == 6..<7)

    // The audit's document is the next command's, not the one read before the edit.
    var paragraphs = joinedSim(keyProfile, caret: 2)
    paragraphs.type("l")
    let unedited = paragraphs.foundDocument
    paragraphs.type("x")
    precondition(unedited != nil && paragraphs.foundDocument != nil && paragraphs.foundDocument != unedited)

    precondition(Audit.repairFields(Audit(.met, want: 6..<6, got: 6..<6), held: nil, milliseconds: 4, followed: nil, leftInsert: false)
        == "fix=met fixgot=6..6 fixms=4")
    precondition(Audit.repairFields(Audit(.caretOff, want: 0..<0, got: 0..<1), held: nil, milliseconds: 3, followed: 0..<1, leftInsert: true)
        == "fix=caret-off fixgot=0..1 fixms=3 state=read@0..1 left=insert")
    precondition(Audit.repairFields(nil, held: "offsets", milliseconds: nil, followed: nil, leftInsert: false) == "fix=none held=offsets")
}
