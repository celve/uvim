// MARK: - The learning step after each command

private struct Unwritable: Error {}

func testLearningStep() {
    let miss = Evidence(.key(.lineEndKey), .refutes, why: .unmoved, seen: .settle(1))
    let pass = Evidence(.key(.lineEndKey), .supports(nil), why: .settled, seen: .settle(1))
    let textCheck = Evidence.offsets(.refutes, .textCheck, seen: .settle(1))
    let plain = Learning.Observation(before: .value, source: .start)
    func command(_ run: [Evidence], observed: Learning.Observation = plain) -> Learning.Command {
        Learning.Command(
            observed: observed, run: run, model: ReadModel(answer: .value), rung: learnRung, versions: learnVersions
        )
    }

    var store = BeliefStore()
    var opened = 0
    func learn(_ command: Learning.Command, _ counts: inout Learning.Counts, overridden: Bool = false) -> Learning.Outcome {
        Learning.learn(from: command, counts: &counts) { change in
            opened += 1
            change(&store, Provenance(tag: "e1.c1")) { _ in overridden }
        }
    }

    // Every guard leaves the counts and the store alone.
    var counts = Learning.Counts()
    var refused = command([miss, textCheck], observed: Learning.Observation(
        before: .value, source: .start, evidence: supportsTextContent, after: .textContent
    ))
    refused.missedRoute = Route.allCases[0]
    precondition(refused.items == [supportsTextContent, miss, textCheck] && refused.teaching == refused.items)
    var left = refused
    left.departed = true
    (left.model, left.rung) = (nil, nil)
    precondition(learn(left, &counts) == .skipped(.left))
    var forced = refused
    (forced.model, forced.rung) = (nil, nil)
    precondition(learn(forced, &counts) == .skipped(.unbound))
    var roleless = refused
    roleless.rung = nil
    precondition(learn(roleless, &counts) == .skipped(.noRung) && Learning.Skipped.noRung.rawValue == "no-rung")
    precondition(counts == Learning.Counts() && opened == 0 && store == BeliefStore())

    // Passing teaches nothing, so it opens no store, and still breaks a row of strikes.
    for _ in 1..<Strikes.limit { _ = learn(command([miss]), &counts) }
    precondition(counts.verdicts.session.runs(.lineEndKey) == Strikes.limit - 1 && opened == Strikes.limit - 1)
    precondition(learn(command([pass]), &counts) == .learned(Learning.Lesson(), rung: learnRung))
    precondition(counts.verdicts.session.runs(.lineEndKey) == 0 && opened == Strikes.limit - 1)
    for count in 1...Strikes.limit {
        guard case .learned(let lesson, learnRung) = learn(command([miss]), &counts) else { preconditionFailure() }
        precondition(lesson.strikes == count && (lesson.committed == .lineEndKey) == (count == Strikes.limit))
    }
    precondition(broken(store) == [.lineEndKey] && counts.verdicts.session.isEmpty)
    store = BeliefStore()
    guard case .learned(let kept, _) = learn(command([miss]), &counts, overridden: true) else { preconditionFailure() }
    precondition(kept.skip == .userOverride && counts.verdicts.session.isEmpty && store == BeliefStore())

    // A missed route is kept though nothing else was learned.
    opened = 0
    var routed = command([])
    routed.missedRoute = Route.allCases[0]
    precondition(learn(routed, &counts) == .learned(Learning.Lesson(), rung: learnRung) && opened == 0)
    precondition(counts.verdicts.session.missed(judgedUnder: .value, app: learnVersions.app) == [Route.allCases[0]])

    // A snapshot under another answer than the bind's republishes, with nothing taught.
    var bound = command([])
    bound.model = ReadModel(answer: .textContent)
    guard case .learned(let republished, _) = learn(bound, &counts) else { preconditionFailure() }
    precondition(republished == Learning.Lesson(republish: true) && opened == 1 && store == BeliefStore())

    // The snapshot's evidence and the run's are tallied where the reads teach the rung, and a miss is judged under its answer.
    counts = Learning.Counts()
    var pinned = command([textCheck], observed: Learning.Observation(before: .value, source: .user))
    _ = learn(pinned, &counts)
    precondition(counts.tally == Tally())
    pinned.observed = Learning.Observation(before: .value, source: .start, evidence: supportsTextContent, after: .textContent)
    pinned.missedRoute = Route.allCases[0]
    _ = learn(pinned, &counts)
    precondition(counts.tally.textContent == 1 && counts.tally.misfit == 1)
    precondition(counts.verdicts.session.missed(judgedUnder: .textContent, app: learnVersions.app) == [Route.allCases[0]])
    precondition(counts.verdicts.session.missed(judgedUnder: .value, app: learnVersions.app) == [])

    // A host that counted the snapshot's evidence as it read it counts the run's alone.
    counts = Learning.Counts()
    pinned.snapshotCounted = true
    _ = learn(pinned, &counts)
    precondition(counts.tally.textContent == 0 && counts.tally.misfit == 1)

    // A change applied again to a newer store counts its strike and its evidence once.
    counts = Learning.Counts()
    var stores: [BeliefStore] = []
    let reapplied = Learning.learn(from: command([miss, textCheck]), counts: &counts) { change in
        for _ in 0..<3 {
            var newer = BeliefStore()
            change(&newer, Provenance()) { _ in false }
            stores.append(newer)
        }
    }
    guard case .learned(let once, _) = reapplied else { preconditionFailure() }
    precondition(once.strikes == 1 && counts.verdicts.session.runs(.lineEndKey) == 1)
    precondition(stores.count == 3 && stores.allSatisfy { $0 == stores[0] } && counts.tally.misfit == 1)
    precondition(stores[0].offsetsBelief(at: learnRung)?.tally?.misfit == 1)

    // A store that cannot be written takes no strike, and keeps the run's pass and missed route.
    counts = Learning.Counts()
    _ = learn(command([miss]), &counts)
    precondition(counts.verdicts.session.runs(.lineEndKey) == 1)
    var failing = command([pass, Evidence(.write(.insertText), .refutes, why: .length)])
    failing.missedRoute = Route.allCases[0]
    do {
        _ = try Learning.learn(from: failing, counts: &counts) { change in
            change(&store, Provenance()) { _ in false }
            throw Unwritable()
        }
        preconditionFailure()
    } catch {
        precondition(error is Unwritable)
    }
    precondition(counts.verdicts.session.runs(.lineEndKey) == 0 && counts.verdicts.session.runs(.insertText) == 0)
    precondition(counts.verdicts.session.missed(judgedUnder: .value, app: learnVersions.app) == [Route.allCases[0]])

    // The host's editor reaches the store, which a second site promotes to the editor's rung.
    store = BeliefStore()
    var byRung: [String: Learning.Counts] = [:]
    var promoted: [String?] = []
    for surface in [slackApp, quillInDia] {
        var at = command([Evidence(.key(.wordKeys), .refutes, why: .unmoved), textCheck])
        (at.rung, at.editor) = (surface.roleRung, surface.editor)
        guard case .learned(let lesson, _) = learn(at, &byRung[at: at.rung]) else { preconditionFailure() }
        promoted.append(lesson.promoted)
    }
    precondition(promoted == [nil, "editor:quill"])
    precondition([slackApp, quillInDia].allSatisfy { byRung[at: $0.roleRung].tally.misfit == 1 } && byRung.count == 2)
    byRung[at: nil] = counts
    precondition(byRung.count == 2 && byRung[at: nil] == Learning.Counts())
}
