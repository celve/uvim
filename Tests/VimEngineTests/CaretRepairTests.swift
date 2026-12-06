// MARK: - The caret repair after a `caretOff` (LIN-3660)

private func repaired(_ sim: Sim) -> [Audit.Verdict?] { sim.repairs.map { $0.audit?.verdict } }

func testCaretRepair() {
    // Slack 4.53.287's `x`: ⌫ leaves the next character selected, and a selection write puts the caret back.
    var written = Sim(text: "hello world", caret: 6, profile: deleteBackTyping)
    written.selectsAfterDelete = true
    written.type("x")
    precondition(written.audits.last?.verdict == .caretOff && repaired(written) == [.met] && written.repairs[0].followed == nil)
    precondition(written.text == "hello orld" && written.selection == 6..<6 && written.state.field.cursor == nil)
    written.type("iZ")
    precondition(written.text == "hello Zorld", "typing goes in at the caret, not over the character")

    // By keys, where no write is had.
    var keyed = Sim(text: "hello world", caret: 6, profile: keyProfile)
    keyed.emulatesKeys = true
    keyed.selectsAfterDelete = true
    keyed.type("x")
    precondition(keyed.audits.last?.verdict == .caretOff && repaired(keyed) == [.met] && keyed.selection == 6..<6)

    // The field ignores the move: uvim takes the selection as its cursor, and rings nothing.
    var stuck = Sim(text: "hello world", caret: 6, profile: keyProfile)
    stuck.emulatesKeys = true
    stuck.selectsAfterDelete = true
    stuck.ignoredChords = [.left, .right]
    stuck.type("x")
    precondition(repaired(stuck) == [.caretOff] && stuck.repairs[0].followed == 6..<7 && stuck.bells == 0)
    precondition(stuck.selection == 6..<7 && stuck.state.field.cursor == 6..<7)
    stuck.ignoredChords = []
    stuck.type("iZ")
    precondition(stuck.text == "hello Zorld", "the next command collapses the selection first, as it does the block cursor")

    // A read uvim's offsets may not hold is followed, never moved from: Chromium's count without its breaks (LIN-1533).
    var misread = Sim(text: "single line", caret: 0, profile: keyProfile)
    misread.emulatesKeys = true
    misread.reads = omitsBreaks
    misread.type("yy")
    misread.type("P")
    precondition(misread.audits.last == Audit(.caretOff, want: 12..<12, got: 11..<11))
    precondition(repaired(misread) == [nil] && misread.repairs[0].followed == 11..<11)
    precondition(misread.selection == 12..<12, "the field's caret is where the goal has it, and stays")

    var opened = Sim(text: "single line", caret: 0, profile: keyProfile)
    opened.emulatesKeys = true
    opened.reads = omitsBreaks
    opened.type("o")
    precondition(opened.state.field.mode == .insert && opened.repairs.map(\.followed) == [11..<11])
    precondition(opened.state.field.insertStart == 11, "Insert's start is where the field reads its caret")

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

    precondition(Audit.repairFields(Audit(.met, want: 6..<6, got: 6..<6), milliseconds: 4, followed: nil) == "fix=met fixgot=6..6 fixms=4")
    precondition(Audit.repairFields(Audit(.caretOff, want: 6..<6, got: 6..<7), milliseconds: 3, followed: 6..<7)
        == "fix=caret-off fixgot=6..7 fixms=3 state=read@6..7")
    precondition(Audit.repairFields(nil, milliseconds: nil, followed: 11..<11) == "fix=none state=read@11..11")
}
