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
        counts.learn(from: command) { change in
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
    precondition(counts.strikes[learnRung]?.runs(.lineEndKey) == Strikes.limit - 1 && opened == Strikes.limit - 1)
    precondition(learn(command([pass]), &counts) == .learned(Learning.Lesson(), rung: learnRung))
    precondition(counts.strikes[learnRung]?.runs(.lineEndKey) == 0 && opened == Strikes.limit - 1)
    for count in 1...Strikes.limit {
        guard case .learned(let lesson, learnRung) = learn(command([miss]), &counts) else { preconditionFailure() }
        precondition(lesson.strikes == count && (lesson.committed == .lineEndKey) == (count == Strikes.limit))
    }
    precondition(broken(store) == [.lineEndKey] && counts.strikes[learnRung] == nil)
    store = BeliefStore()
    guard case .learned(let kept, _) = learn(command([miss]), &counts, overridden: true) else { preconditionFailure() }
    precondition(kept.skip == .userOverride && counts.strikes[learnRung] == nil && store == BeliefStore())

    // A missed route is kept though nothing else was learned.
    opened = 0
    var routed = command([])
    routed.missedRoute = Route.allCases[0]
    precondition(learn(routed, &counts) == .learned(Learning.Lesson(), rung: learnRung) && opened == 0)
    precondition(counts.strikes[learnRung]?.missed(judgedUnder: .value, app: learnVersions.app) == [Route.allCases[0]])

    // A snapshot under another answer than the bind's republishes, with nothing taught.
    var bound = command([])
    bound.model = ReadModel(answer: .textContent)
    guard case .learned(let republished, _) = learn(bound, &counts) else { preconditionFailure() }
    precondition(republished == Learning.Lesson(republish: true) && opened == 1 && store == BeliefStore())

    // The snapshot's evidence and the run's are tallied where the reads teach the rung, and a miss is judged under its answer.
    counts = Learning.Counts()
    var pinned = command([textCheck], observed: Learning.Observation(before: .value, source: .user))
    _ = learn(pinned, &counts)
    precondition(counts.tallies.isEmpty)
    pinned.observed = Learning.Observation(before: .value, source: .start, evidence: supportsTextContent, after: .textContent)
    pinned.missedRoute = Route.allCases[0]
    _ = learn(pinned, &counts)
    precondition(counts.tallies[learnRung]?.textContent == 1 && counts.tallies[learnRung]?.misfit == 1)
    precondition(counts.strikes[learnRung]?.missed(judgedUnder: .textContent, app: learnVersions.app) == [Route.allCases[0]])
    precondition(counts.strikes[learnRung]?.missed(judgedUnder: .value, app: learnVersions.app) == [])

    // A change applied again to a newer store counts its strike and its evidence once.
    counts = Learning.Counts()
    var stores: [BeliefStore] = []
    let reapplied = counts.learn(from: command([miss, textCheck])) { change in
        for _ in 0..<3 {
            var newer = BeliefStore()
            change(&newer, Provenance()) { _ in false }
            stores.append(newer)
        }
    }
    guard case .learned(let once, _) = reapplied else { preconditionFailure() }
    precondition(once.strikes == 1 && counts.strikes[learnRung]?.runs(.lineEndKey) == 1)
    precondition(stores.count == 3 && stores.allSatisfy { $0 == stores[0] } && counts.tallies[learnRung]?.misfit == 1)
    precondition(stores[0].offsetsBelief(at: learnRung)?.tally?.misfit == 1)

    // A store that cannot be written takes no strike, and keeps the run's pass and missed route.
    _ = counts.learn(from: command([Evidence(.key(.wordKeys), .refutes, why: .unmoved)])) { $0(&store, Provenance()) { _ in true } }
    var failing = command([pass, Evidence(.write(.insertText), .refutes, why: .length)])
    failing.missedRoute = Route.allCases[0]
    do {
        _ = try counts.learn(from: failing) { change in
            change(&store, Provenance()) { _ in false }
            throw Unwritable()
        }
        preconditionFailure()
    } catch {
        precondition(error is Unwritable)
    }
    precondition(counts.strikes[learnRung]?.runs(.lineEndKey) == 0 && counts.strikes[learnRung]?.runs(.insertText) == 0)
    precondition(counts.strikes[learnRung]?.missed(judgedUnder: .value, app: learnVersions.app) == [Route.allCases[0]])

    // The host's editor reaches the store, which a second site promotes to the editor's rung.
    store = BeliefStore()
    counts = Learning.Counts()
    var promoted: [String?] = []
    for surface in [slackApp, quillInDia] {
        var at = command([Evidence(.key(.wordKeys), .refutes, why: .unmoved)])
        (at.rung, at.editor) = (surface.roleRung, surface.editor)
        guard case .learned(let lesson, _) = learn(at, &counts) else { preconditionFailure() }
        promoted.append(lesson.promoted)
    }
    precondition(promoted == [nil, "editor:quill"])
}
