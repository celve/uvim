import Foundation

// MARK: - Leaving a web field with the block cursor drawn

/// Something that happens between the command that drew the block and a label or ⇧⇥.
struct LeavingEvent {
    let name: String
    /// Whether the user selected something, so that what shows is theirs.
    var selects = false
    let run: (inout Sim) -> Void

    /// Keys typed while the field or the clock misbehaves.
    static func keys(_ name: String, _ keys: String..., with fault: @escaping (inout Sim, Bool) -> Void = { _, _ in }) -> Self {
        Self(name: name) { sim in
            fault(&sim, true)
            for key in keys { sim.feed(key) }
            fault(&sim, false)
        }
    }

    static func all() -> [LeavingEvent] {
        [".", "h", "l", "j", "x", "u"].map { .keys($0, $0) } + [
            .keys("fQ", "f", "Q"), .keys("\"qp", "\"", "q", "p"), .keys("⌃r", "<C-r>"),
            .keys("i⎋", "i", "<Esc>"), .keys("v⎋", "v", "<Esc>"),
            .keys("l refused", "l") { $0.swallowsSelect = $1 }, .keys("x refused", "x") { $0.swallowsReplace = $1 },
            .keys("u, its landing refused", "u") { $0.swallowsLandingSelect = $1 },
            .keys("u, its landing left to the next command", "u") { $0.plansBeforeDeadline = $1 ? 0 : nil },
            .keys("u, shown late", "u") { $0.undoesAfterWait = $1 },
            LeavingEvent(name: "a drag", selects: true) { sim in
                let end = sim.text.utf16.count, start = min(sim.selection.upperBound + 1, max(0, end - 3))
                sim.buttonEvents &+= 2
                sim.selection = start..<min(end, start + 2)
            },
            LeavingEvent(name: "⌘A", selects: true) { $0.appGotKey(); $0.selection = 0..<$0.text.utf16.count },
            LeavingEvent(name: "a click in the field") { $0.click(at: $0.text.utf16.count / 2) },
            LeavingEvent(name: "a button elsewhere") { $0.buttonEvents &+= 2 },
            LeavingEvent(name: "a key of the app's") { $0.appGotKey() },
        ]
    }
}

/// Leaves by a label or by ⇧⇥, comes back and types a letter: what is wrong, nil where the user's selection stayed, or uvim's block
/// went and the letter replaced nothing. `shown` is what uvim drew last.
func leaves(_ sim: Sim, byLabel: Bool, usersSelection: Bool, shown: Range<Int>) -> String? {
    var out = sim, reader = sim, drawn = sim
    guard out.state.field.cursor != nil, !out.selection.isEmpty else { return nil }
    let (selection, text) = (out.selection, out.text)
    drawn.selection = shown
    let paragraphs = reader.snapshotAside().breaks != nil
    // A paragraph's break and the letter the block covers read as the block does where the editor's offsets leave breaks out.
    let alike = reader.selectionRead(paragraphs: paragraphs)?.range == drawn.selectionRead(paragraphs: paragraphs)?.range
    if byLabel { out.appGotKey() }  // ⌃\
    out.clearCursor()
    if usersSelection, !alike { return out.selection == selection ? nil : "the user's selection went" }
    guard out.selection.isEmpty else { return "the block stayed" }
    out.refocus(.newSession, web: true)
    out.type("z")
    return out.text.utf16.count == text.utf16.count + 1 && out.pulls == 0 ? nil : "a letter was replaced"
}

/// Printed, as an optimized build drops a precondition's message.
private func report(_ faults: [String], of tried: Int, always: Bool = false) {
    if always || !faults.isEmpty { print("Left a field \(tried) ways, \(faults.count) wrong:", faults.sorted { $0.count < $1.count }.prefix(9)) }
    fflush(stdout)
    precondition(faults.isEmpty)
}

/// Sequences of up to two events after a drawing command, in four editor models. `whole` tries them all, some 100,000, which takes
/// minutes unoptimized; without it, single events in the two short models, and pairs after three of the drawing commands.
func testLeavingAfterAnything(whole: Bool) {
    let events = LeavingEvent.all()
    let hosts = [Sim(text: "abcdef ghi\njkl mno\npqr", caret: 0, profile: axProfile),
                 blankSim(["ab", "cd", "", "efgh"], caret: 0, profile: axProfile), blockSim(axProfile), linearSim(axProfile)]
    var starts: [(sim: Sim, name: String, depth: Int)] = []
    for (number, host) in hosts.enumerated() where whole || number < 2 {
        let length = host.text.utf16.count
        for caret in stride(from: 0, to: length, by: max(1, length / 7)) {
            for keys in ["l", "x", "dw", "dd", "yyp"] {
                var sim = host
                sim.click(at: caret)
                sim.type(keys)
                guard sim.state.field.cursor != nil, !sim.selection.isEmpty else { continue }
                let pairs = whole || [[0, 0], [1, 6]].contains([number, caret]) && ["l", "dd", "yyp"].contains(keys)
                starts.append((sim, "model \(number) at \(caret): \(keys)", pairs ? 2 : 1))
            }
        }
    }
    let lock = NSLock()
    var (tried, faults) = (0, [String]())
    DispatchQueue.concurrentPerform(iterations: starts.count) { index in
        var (count, found) = (0, [String]())
        func go(_ sim: Sim, _ usersSelection: Bool, _ shown: Range<Int>, _ name: String, _ left: Int) {
            for byLabel in [true, false] {
                count += 1
                if let fault = leaves(sim, byLabel: byLabel, usersSelection: usersSelection, shown: shown) {
                    found.append("\(name), \(byLabel ? "a label" : "⇧⇥"): \(fault)")
                }
            }
            guard left > 0 else { return }
            for event in events {
                var next = sim
                event.run(&next)
                // A command that changed nothing leaves what shows to whoever it was; a click elsewhere does too.
                let untouched = next.selection == sim.selection && next.state.field.cursor == sim.state.field.cursor && next.text == sim.text
                let users = event.selects || usersSelection && untouched
                go(next, users, users || next.selection.isEmpty ? shown : next.selection, "\(name), \(event.name)", left - 1)
            }
        }
        go(starts[index].sim, false, starts[index].sim.selection, starts[index].name, starts[index].depth)
        lock.withLock { (tried, faults) = (tried + count, faults + found) }
    }
    report(faults, of: tried, always: whole)
}

/// Ways out that earlier rules got wrong, by name, and one no sequence above reaches.
func testLeavingByName() {
    func drawn(_ keys: String...) -> Sim {
        var sim = Sim(text: "abcdef", caret: 0, profile: axProfile)
        sim.type("l")
        for key in keys { sim.type(key) }
        return sim
    }
    var faults: [String] = []
    // ⌃\ passes the editor's handler and starts navigation, whose grab then hides ⌘A from it.
    var selected = drawn()
    selected.appGotKey()
    selected.selection = 0..<6
    selected.clearCursor()
    if selected.selection != 0..<6 { faults.append("⌘A in navigation, then a label") }

    for caret in [71, 102] {
        var misplaced = linearSim(axProfile)
        misplaced.click(at: caret)
        misplaced.type("yyp")
        misplaced.buttonEvents &+= 2
        if let fault = leaves(misplaced, byLabel: false, usersSelection: false, shown: misplaced.selection) {
            faults.append("yyp at \(caret), its block elsewhere than uvim meant it, and a button: \(fault)")
        }
    }

    for nothing in [".", "fQ", "\"qp"] {
        let still = drawn(nothing)
        if let fault = leaves(still, byLabel: true, usersSelection: false, shown: 1..<2) {
            faults.append("l, \(nothing) and a label: \(fault)")
        }
        var dragged = drawn()
        dragged.buttonEvents &+= 2
        dragged.selection = 2..<5
        dragged.type(nothing)
        if let fault = leaves(dragged, byLabel: false, usersSelection: true, shown: 1..<2) {
            faults.append("l, a drag, \(nothing) and ⇧⇥: \(fault)")
        }
    }

    // A selection the app made after an edit, which uvim could not collapse then, is uvim's to take off.
    var stranded = Sim(text: "hello world", caret: 0, profile: deleteBackTyping)
    (stranded.emulatesKeys, stranded.selectsAfterDelete) = (true, true)
    stranded.type("vl")
    (stranded.swallowsSelect, stranded.ignoredChords) = (true, [.left])
    stranded.type("c")
    (stranded.swallowsSelect, stranded.ignoredChords) = (false, [])
    precondition(stranded.state.field.cursor == 0..<1 && stranded.selection == 0..<1)
    stranded.buttonEvents &+= 2
    if let fault = leaves(stranded, byLabel: false, usersSelection: false, shown: 0..<1) { faults.append("a stranded selection: \(fault)") }
    report(faults, of: 10)
}
