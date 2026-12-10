// MARK: - Misfits: the field model before the key (LIN-2370)

func testMisfits() {
    // `•one⏎•two⏎•three` in field offsets, its markers held: `•` at 0..<1 starts the field, at 8..<9 follows a generated break.
    let held = [Expectation.Equivalence(run: 0..<1, afterBreak: false), Expectation.Equivalence(run: 8..<9, afterBreak: true)]
    var lineStart = Expectation(landing: .exact(9..<9), length: 16, edge: .paragraphStart)
    lineStart.equivalences = held
    let start = ParagraphBreaks.Side.start(skipping: 0)
    precondition(lineStart.converged(selection: 8..<8, length: 16, selectedText: nil, side: start), "before a held marker, on its start side")
    precondition(!lineStart.converged(selection: 8..<8, length: 16, selectedText: nil, side: .end), "the paragraph before's end is not")
    precondition(!lineStart.converged(selection: 8..<8, length: 16, selectedText: nil, side: nil), "nor an unread side")
    precondition(!lineStart.converged(selection: 8..<8, length: 15, selectedText: nil, side: start), "an equivalent place, a wrong length")
    precondition(!lineStart.converged(selection: 7..<7, length: 16, selectedText: nil, side: start), "a marker merely nearby")
    precondition(!lineStart.converged(selection: 10..<10, length: 16, selectedText: nil, side: start), "nor past it")
    var noEdge = Expectation(landing: .exact(9..<9), length: 16)
    noEdge.equivalences = held
    precondition(!noEdge.converged(selection: 8..<8, length: 16, selectedText: nil, side: start), "without an edge, a break's two sides stay apart")
    var lineEnd = Expectation(landing: .exact(8..<8), length: 16)
    lineEnd.equivalences = held
    precondition(!lineEnd.converged(selection: 9..<9, length: 16, selectedText: nil, side: start), "the line above's end is not the next one's start")
    var before = Expectation(landing: .exact(8..<8), length: 16, edge: .paragraphStart)
    before.equivalences = held
    precondition(before.converged(selection: 9..<9, length: 16, selectedText: nil, side: start), "unless the edge means its start side")
    var fieldStart = Expectation(landing: .exact(1..<1), length: 16)
    precondition(!fieldStart.matches(selection: 0..<0, length: 16), "only across a run the model holds")
    fieldStart.equivalences = held
    precondition(fieldStart.matches(selection: 0..<0, length: 16), "the field's start has no paragraph before it")
    var word = Expectation(landing: .exact(1..<4), length: 16, selectedText: "one")
    word.equivalences = held
    precondition(word.matches(selection: 0..<4, length: 16, selectedText: "one") && !word.matches(selection: 0..<4, length: 16, selectedText: "•one"),
                 "a selection's end across a marker, its text still checked")
    var span = Expectation(landing: .exact(1..<9), length: 16)
    span.equivalences = held
    precondition(!span.converged(selection: 1..<8, length: 16, selectedText: nil, side: start), "a selection's upper end after a break, with no edge")
    var spanToStart = Expectation(landing: .exact(1..<9), length: 16, edge: .paragraphStart)
    spanToStart.equivalences = held
    precondition(spanToStart.converged(selection: 1..<8, length: 16, selectedText: nil, side: start)
                 && !spanToStart.converged(selection: 1..<8, length: 16, selectedText: nil, side: .end), "and with one")
    var third = Expectation(landing: .exact(9..<14), length: 16, edge: .paragraphStart)
    third.equivalences = held
    precondition(!third.converged(selection: 8..<14, length: 16, selectedText: nil, side: nil), "a selection's lower end has no side")
    var strictBefore = Expectation(landing: .caretBefore(10, strict: true), length: 20, blame: .init(capability: .wordKeys, unmoved: [10..<10]))
    strictBefore.equivalences = [Expectation.Equivalence(run: 8..<10, afterBreak: true)]
    for side in [nil, start, ParagraphBreaks.Side.end] {
        precondition(!strictBefore.converged(selection: 10..<10, length: 20, selectedText: nil, side: side)
                     && !strictBefore.converged(selection: 8..<8, length: 20, selectedText: nil, side: side),
                     "an unmoved caret is no progress, nor a read that may be its other offset (sol, round 3)")
    }
    var farBefore = Expectation(landing: .caretBefore(12, strict: true), length: 20)
    farBefore.equivalences = strictBefore.equivalences
    var fromLineEnd = Expectation(landing: .caretAfter(8, strict: true), length: 20)
    fromLineEnd.equivalences = strictBefore.equivalences
    var pastLineEnd = Expectation(landing: .caretAfter(7, strict: true), length: 20)
    pastLineEnd.equivalences = strictBefore.equivalences
    precondition(farBefore.matches(selection: 8..<8, length: 20) && fromLineEnd.matches(selection: 10..<10, length: 20)
                 && pastLineEnd.matches(selection: 8..<8, length: 20) && !fromLineEnd.matches(selection: 8..<8, length: 20),
                 "progress either reading makes")

    var strictAfter = Expectation(landing: .caretAfter(0, strict: true), length: 20)
    strictAfter.equivalences = [Expectation.Equivalence(run: 0..<2, afterBreak: false)]
    precondition(!strictAfter.matches(selection: 2..<2, length: 20) && strictAfter.matches(selection: 3..<3, length: 20),
                 "crossing only a marker is no progress")
    var within = Expectation(landing: .caretWithin(1...3), length: 16)
    within.equivalences = held
    precondition(within.matches(selection: 0..<0, length: 16) && !within.matches(selection: 4..<4, length: 16))

    // `•one⏎•two` folded: the first marker starts the field, the second follows a generated break; `j` expects both held.
    let folded = ParagraphBreaks(offsets: [3], hidden: [.init(at: 0, text: "\u{2022}", kind: .prefix), .init(at: 4, text: "\u{2022}", kind: .prefix)])
    func settles(_ keys: String, _ breaks: ParagraphBreaks, caret: Int = 1, profile: CapabilityProfile = keyProfile) -> [Expectation] {
        webPhysical(keys, text: "one\ntwo", caret: caret, profile: profile, breaks: breaks).steps.compactMap { step in
            guard case .settle(let expectation) = step else { return nil }
            return expectation
        }
    }
    precondition(settles("j", folded).allSatisfy { $0.equivalences == [.init(run: 0..<1, afterBreak: false), .init(run: 4..<5, afterBreak: true)] })
    // A relative landing's reference leaves the model as the place it is: a line start after its marker, a line end before it.
    let references = [4, 3].map { caret in
        settles("b", folded, caret: caret, profile: nativeRead).compactMap { expectation -> Int? in
            guard case .caretBefore(let at, _)? = expectation.landing else { return nil }
            return at
        }
    }
    precondition(references == [[5], [4]], "\(references)")
    // Linear's own-paragraph markers are `.structure` runs: `2.` holds 5..<7, its start also `one`'s end (sol, round 2).
    let ownLines = ParagraphBreaks(offsets: [3], hidden: [.init(at: 0, text: "1.", kind: .structure), .init(at: 4, text: "2.", kind: .structure)])
    let ownHeld = settles("j", ownLines).first?.equivalences
    precondition(ownHeld == [.init(run: 0..<2, afterBreak: false), .init(run: 5..<7, afterBreak: true)], "\(String(describing: ownHeld))")
    var oneEnd = Expectation(landing: .exact(5..<5), length: 9)
    oneEnd.equivalences = ownHeld ?? []
    precondition(!oneEnd.matches(selection: 7..<7, length: 9) && oneEnd.misfit(selection: 7..<7, length: 9, selectedText: nil, side: nil) == [],
                 "a held marker, already judged, is no misfit")

    // The pre-#81 Slack `k`: ⌃A expected at 8, the start of `•three` as text, lands after the `•` it cannot reach.
    let unmoved = Expectation.Blame(capability: .lineStartKey, unmoved: [9..<9])
    let k = Expectation(landing: .exact(8..<8), length: 16, edge: .paragraphStart, blame: unmoved)
    precondition(k.misfit(selection: 9..<9, length: 16, selectedText: nil, side: start) == [8..<9])
    precondition(k.misfit(selection: 9..<9, length: 15, selectedText: nil, side: start) == [], "a wrong length is no misfit")
    precondition(k.misfit(selection: 9..<9, length: 16, selectedText: nil, side: .end) == [8..<9], "an empty item's caret ends its paragraph too")
    precondition(k.misfit(selection: 9..<9, length: 16, selectedText: nil, side: nil) == [], "an unread side is no side")
    precondition(Expectation(landing: .exact(9..<9), length: 16, edge: .paragraphStart).misfit(selection: 8..<8, length: 16, selectedText: nil, side: .end) == [],
                 "nor, before the prediction, the line above's end")
    precondition(k.misfit(selection: 15..<15, length: 16, selectedText: nil, side: start) == [], "nor beyond a marker's reach")
    precondition(k.misfit(selection: 9..<10, length: 16, selectedText: nil, side: start) == [], "nor a selection")
    precondition(k.misfit(selection: nil, length: 16, selectedText: nil, side: start) == [], "nor a non-answer")
    var lineAboveEnd = Expectation(landing: .exact(8..<8), length: 16)
    lineAboveEnd.onBreak = true
    precondition(lineAboveEnd.misfit(selection: 9..<9, length: 16, selectedText: nil, side: start) == [], "a caret short of the line above's end")
    precondition(Expectation(landing: .exact(8..<8), length: 16, edge: .paragraphEnd).misfit(selection: 9..<9, length: 16, selectedText: nil, side: start) == [])
    let afterNewline = Expectation(landing: .exact(6..<6), length: 13, blame: unmoved)
    precondition(afterNewline.misfit(selection: 7..<7, length: 13, selectedText: nil, side: nil) == [6..<7], "no break, so no side to tell")
    precondition(Expectation(landing: .caretBefore(9, strict: true), length: 16).misfit(selection: 9..<9, length: 16, selectedText: nil, side: start) == [],
                 "a relative landing is no misfit")
    precondition(Expectation(landing: .exact(9..<9), length: 16).misfit(selection: 8..<8, length: 16, selectedText: nil, side: start) == [],
                 "a caret before the prediction may be the line above's end")
    precondition(Expectation(landing: .exact(1..<1), length: 16).misfit(selection: 0..<0, length: 16, selectedText: nil, side: nil) == [0..<1])

    var misfitting = RunAttribution()
    misfitting.record(.settle(k), passed: false, selection: 9..<9, length: 16, misfit: true)
    precondition(misfitting.evidence == [key(.lineStartKey, .neutral, .misfit)], "a misfit strikes nothing")
    precondition(!Learning.teaches(misfitting.evidence[0]))
    precondition(judged(k, 9..<9) == key(.lineStartKey, .refutes, .unmoved), "unexplained, the unmoved key strikes")
    let text = Expectation(landing: .exact(8..<8), length: 16, selectedText: "")
    var written = RunAttribution()
    written.record(.setSelection(8..<8))
    written.record(.settle(text), passed: false, selection: 9..<9, length: 16, selectedText: "x", misfit: true)
    precondition(written.evidence == [Evidence(.write(.writeSelection), .neutral, why: .misfit, seen: .settle(1))],
                 "a write's misfit is never offsets evidence")
    var long = RunAttribution()
    long.record(.setSelection(8..<8))
    long.record(.settle(Expectation(landing: .exact(8..<8), length: 16)), passed: false, selection: 8..<8, length: 15)
    precondition(long.evidence == [Evidence(.write(.writeSelection), .refutes, why: .length, seen: .settle(1))], "a wrong length")
    var sided = RunAttribution()
    sided.record(.setSelection(8..<8))
    sided.record(.settle(Expectation(landing: .exact(8..<8), length: 16, edge: .paragraphStart)), passed: false, selection: 8..<8, length: 16)
    precondition(sided.evidence == [Evidence(.write(.writeSelection), .refutes, why: .edge, seen: .settle(1))], "a wrong side")

    // Quill's tree, as `UnreachableLineTests` has it: each item's `::before` group holds a generated `•`.
    let quillTree = fakeTree("0/L/0/12 0.0/G/0/4 0.0.0/G/0/1 0.0.0.0/Tg/0/1 0.0.1/T/1/4 0.1/G/4/6 0.1.0/G/4/5 0.1.0.0/Tg/4/5 0.2/G/6/12 0.2.0/G/6/7 0.2.0.0/Tg/6/7 0.2.1/T/7/12", linear: false)
    var generated = Set(quillTree[0].children.map { ObjectIdentifier($0.children[0].children[0]) })
    func generates(_ run: Range<Int>, in roots: [FakeNode], budget: Int = GeneratedText.runBudget) -> Bool {
        var scan = GeneratedTextScan<FakeNode>(budget: budget) { node in
            node.fails ? nil : .init(role: node.role, generated: generated.contains(ObjectIdentifier(node)), children: node.children)
        }
        return scan.generates(run, in: roots, offset: { node, end in end ? node.end : node.start })
    }
    precondition(generates(0..<1, in: quillTree) && generates(4..<5, in: quillTree) && generates(6..<7, in: quillTree))
    precondition(!generates(1..<2, in: quillTree) && !generates(0..<2, in: quillTree) && !generates(5..<6, in: quillTree),
                 "the item's own text, or a run past the marker")
    precondition(!generates(6..<7, in: quillTree, budget: 4), "past the budget")
    quillTree[0].children[2].fails = true
    precondition(!generates(6..<7, in: quillTree), "a failed read")
    // Linear's ordered marker is two generated nodes, `1` and `.` (softlash/LIN-2369's linearExample4).
    let linearSpec = "0/L/0/2 0.0/G/0/2 0.0.0/G/0/1 0.0.0.0/Tg/0/1 0.0.1/G/1/2 0.0.1.0/T/1/2 1/L/2/5 1.0/G/2/5 1.0.0/G/2/4 1.0.0.0/Tg/2/3 1.0.0.1/Tg/3/4 1.0.1/G/4/5 1.0.1.0/T/4/5 2/G/5/12 2.0/T/5/12"
    let linearTree = fakeTree(linearSpec, linear: false)
    for token in linearSpec.split(separator: " ") where token.split(separator: "/")[1] == "Tg" {
        let path = token.split(separator: "/")[0].split(separator: ".").map { Int($0)! }
        generated.insert(ObjectIdentifier(path.dropFirst().reduce(linearTree[path[0]]) { $0.children[$1] }))
    }
    precondition(generates(2..<4, in: linearTree) && generates(0..<1, in: linearTree), "a marker over two leaves")
    precondition(!generates(2..<5, in: linearTree) && !generates(1..<3, in: linearTree), "and not past them")
    let nativeTree = fakeTree("0/L/0/9 0.0/G/0/5 0.0.0/M/0/2 0.0.1/T/2/5 0.1/G/5/9 0.1.0/M/5/7 0.1.1/T/7/9", linear: false)
    precondition(generates(5..<7, in: nativeTree) && !generates(4..<6, in: nativeTree), "Chromium's own marker")

    // The Sim's Quill list without discovery is uvim's model before #81: `k`'s ⌃A misfits and strikes nothing.
    for (text, keys) in ["one\ntwo\nthree", "one\n\nthree"].flatMap({ text in ["jjkk", "jjjkkk", "Gkk", "jj0k"].map { (text, $0) } }) {
        var slack = Sim(text: text, caret: 0, profile: keyProfile)
        slack.emptyParagraphs = true
        slack.quill = true
        slack.listLines = Array(repeating: Sim.ListLine(marker: "\u{2022}", inline: true), count: 3)
        slack.emulatesKeys = true
        slack.readModel = .textContent
        slack.findsUnreachable = false
        slack.learn(with: Sim.Learner(chromium: true, probed: keyProfile))
        var misfits = 0
        for key in keys {
            slack.type(String(key))
            misfits += slack.attribution.evidence.filter { $0.why == .misfit }.count
        }
        precondition(misfits > 0 && slack.blamed.isEmpty && slack.learner!.verdicts.session.runs(.lineStartKey) == 0, "Slack's \(keys) in \(text)")
    }

    // A selection's ends misfit as a caret does, each across the marker before it (LIN-3329).
    let line = Expectation(landing: .exact(0..<5), length: 5)
    precondition(line.misfit(selection: 2..<5, length: 5, selectedText: nil, side: .end) == [0..<2], "Slack's one-line `1.abc`")
    precondition(line.misfit(selection: 2..<5, length: 4, selectedText: nil, side: .end) == [] && line.misfit(selection: 2..<2, length: 5, selectedText: nil, side: .end) == [],
                 "a wrong length, or a caret")
    var heldLine = line
    heldLine.equivalences = [Expectation.Equivalence(run: 0..<2, afterBreak: false)]
    precondition(heldLine.misfit(selection: 1..<5, length: 5, selectedText: nil, side: .end) == [], "across a held run")
    var texted = Expectation(landing: .exact(0..<5), length: 5, selectedText: "1.abc")
    precondition(texted.misfit(selection: 2..<5, length: 5, selectedText: "abc", side: .end) == [0..<2]
                 && texted.misfit(selection: 2..<5, length: 5, selectedText: "xyz", side: .end) == [], "its text checked less the gap")
    let firstItem = Expectation(landing: .exact(0..<5), length: 11, edge: .paragraphStart)
    precondition(firstItem.misfit(selection: 2..<7, length: 11, selectedText: nil, side: start) == [0..<2, 5..<7], "both ends past markers")
    precondition(firstItem.misfit(selection: 2..<7, length: 11, selectedText: nil, side: .end) == [0..<2, 5..<7], "an empty item's end too")
    precondition(Expectation(landing: .exact(0..<5), length: 11, edge: .paragraphEnd).misfit(selection: 0..<7, length: 11, selectedText: nil, side: start) == [],
                 "an upper end the edge puts before the break")
    var brokenUpper = Expectation(landing: .exact(0..<5), length: 11)
    brokenUpper.onBreak = true
    precondition(brokenUpper.misfit(selection: 0..<7, length: 11, selectedText: nil, side: nil) == [], "nor, with no edge, one on a break")
    texted = Expectation(landing: .exact(0..<5), length: 11, edge: .paragraphStart, selectedText: "1.one")
    precondition(texted.misfit(selection: 0..<7, length: 11, selectedText: "1.one2.", side: start) == [], "nor text past the prediction")

    // Slack's list before discovery: a line's selection write lands past its marker and strikes nothing.
    for (doc, caret, keys) in [(["abc"], 0, "dd"), (["abc"], 0, "D"), (["one", "two"], 0, "dd"), (["one", "two"], 4, "dd"), (["one", "two"], 0, "yy")] {
        for swallows in [false, true] {
            var slack = Sim(text: doc.joined(separator: "\n"), caret: caret, profile: writeKeys)
            slack.emptyParagraphs = true
            slack.quill = true
            slack.listLines = doc.indices.map { Sim.ListLine(marker: "\($0 + 1).", inline: true) }
            slack.emulatesKeys = true
            slack.readModel = .textContent
            slack.findsUnreachable = false
            slack.swallowsSelect = swallows
            slack.learn(with: Sim.Learner(chromium: true, probed: writeKeys))
            for key in keys { slack.type(String(key)) }
            let writes = slack.attribution.evidence.filter { $0.question == .write(.writeSelection) }.map(\.outcome)
            precondition(swallows ? writes.contains(.refutes) : writes == [.neutral] && slack.learner!.verdicts.session.runs(.writeSelection) == 0,
                         "\(keys) at \(caret) in \(doc), writes \(swallows ? "swallowed" : "landing"): \(writes)")
        }
    }
    // A write the field refuses still refutes, though the selection it left would misfit (sol, round 1).
    var refused = Sim(text: "abc", caret: 0, profile: writeKeys)
    refused.emptyParagraphs = true
    refused.quill = true
    refused.listLines = [Sim.ListLine(marker: "1.", inline: true)]
    refused.findsUnreachable = false
    refused.readModel = .textContent
    refused.selection = 0..<3
    refused.rejectsSelect = -25205
    _ = refused.execute([.setSelection(0..<5), .settle(line)])
    precondition(refused.attribution.evidence == [Evidence(.write(.writeSelection), .refutes, why: .moved, seen: .settle(1))],
                 "\(refused.attribution.evidence)")
    // And after the keys that finish it, where the settle checks the write (sol, round 2).
    var finished = Sim(text: "abc\ndef", caret: 0, profile: writeKeys)
    finished.emptyParagraphs = true
    finished.quill = true
    finished.listLines = [Sim.ListLine(marker: "1.", inline: true), Sim.ListLine()]
    finished.findsUnreachable = false
    finished.emulatesKeys = true
    finished.readModel = .textContent
    finished.selection = 0..<4
    finished.rejectsSelect = -25205
    finished.type("c")
    finished.type("c")
    let finishedWrites = finished.attribution.evidence.filter { $0.question == .write(.writeSelection) }.map(\.outcome)
    precondition(finishedWrites == [.refutes], "cc: \(finished.attribution.evidence)")

    // With the model right and ⌃A really dead, `k` from mid-line still strikes it.
    var dead = Sim(text: "one\ntwo\nthree", caret: 10, profile: keyProfile)
    dead.emptyParagraphs = true
    dead.quill = true
    dead.listLines = Array(repeating: Sim.ListLine(marker: "\u{2022}", inline: true), count: 3)
    dead.emulatesKeys = true
    dead.readModel = .textContent
    dead.ignoredChords = [.paragraphStart]
    dead.type("k")
    precondition(dead.blamed == [.lineStartKey], "an unmoved key beside a marker it is not next to")
}
