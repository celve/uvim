/// What a run teaches beside its audit: the one guard that stopped it, read once from the plan and what the guard read.
public enum Guards {
    /// The write a guard at `index` checks: a selection or text write since the settle before it with no key after it, or, where
    /// it `checksWrite`, the selection write the keys since finish; with that write's index.
    static func write(checkedAt index: Int, in steps: [PhysicalStep]) -> (index: Int, question: Question)? {
        guard case .settle(let expectation) = steps[index] else { return nil }
        var pressed = false
        for at in steps[..<index].indices.reversed() {
            switch steps[at] {
            case .setSelection:
                return pressed && !expectation.checksWrite ? nil : (at, .write(.writeSelection))
            case .replaceSelection:
                return pressed ? nil : (at, .write(.insertText))
            case .press:
                pressed = true
            default:
                return nil
            }
        }
        return nil
    }

    /// A failed guard at `index` would judge a write the field refused, which is that write's failure and no misfit.
    static func judgesRefusedWrite(at index: Int, in steps: [PhysicalStep], writeErrors: [Int: Int32]) -> Bool {
        guard case .settle(let expectation) = steps[index], expectation.blame == nil,
              let write = write(checkedAt: index, in: steps) else { return false }
        return writeErrors[write.index] != nil
    }

    /// What the guard at `index` that stopped a run teaches, from what it read: on the write it checks, on the key it blames, or
    /// on offsets where its range held and its text did not; and the optional route it checked.
    public static func stopped(
        at index: Int, in steps: [PhysicalStep], selection: Range<Int>?, length: Int?, selectedText: String?,
        writeErrors: [Int: Int32] = [:], misfit: Bool = false
    ) -> (evidence: Evidence?, missedRoute: Route?) {
        guard steps.indices.contains(index), case .settle(let expectation) = steps[index], !expectation.wait else {
            return (nil, nil)
        }
        let seen = Evidence.Seen.settle(index)
        let route = selection == nil ? nil : expectation.route
        let pending = write(checkedAt: index, in: steps)?.question
        if misfit, !judgesRefusedWrite(at: index, in: steps, writeErrors: writeErrors) {
            let question = expectation.blame.map { Question($0.capability) } ?? pending
            return (question.map { Evidence($0, .neutral, why: .misfit, seen: seen) }, route)
        }
        if let expected = expectation.selectedText, expectation.rangeHeld(selection: selection, length: length) {
            // An unanswered text read contradicts nothing.
            guard let selectedText, !Expectation.sameText(expected, selectedText) else { return (nil, route) }
            return (.offsets(.refutes, .textCheck, seen: seen), route)
        }
        guard let blame = expectation.blame else {
            let why = expectation.miss(selection: selection, length: length)
            return (pending.map { Evidence($0, .refutes, why: why, seen: seen) }, route)
        }
        guard let selection else { return (nil, route) }
        if let why = expectation.strike(selection) {
            return (Evidence(Question(blame.capability), .refutes, why: why, seen: seen), route)
        }
        let exempt = expectation.exemption(selection).map { Evidence(Question(blame.capability), .neutral, why: $0, seen: seen) }
        return (exempt, route)
    }
}

public extension PhysicalPlan {
    /// The ways its steps act by: the AX writes, typing over a selection an AX write made, and the keys its guards check.
    var ways: Set<Capability> {
        var ways: Set<Capability> = []
        for (index, step) in steps.enumerated() {
            switch step {
            case .setSelection: ways.insert(.writeSelection)
            case .replaceSelection: ways.insert(.insertText)
            case .typeText, .clipboardInsert: if typesOverWrite(at: index, written: false) { ways.insert(.typeOver) }
            case .settle(let expectation): if !expectation.wait, let key = expectation.checkedKey { ways.insert(key) }
            default: break
            }
        }
        return ways
    }

    /// Whether the plan types over a selection an AX write made, with no key between them; `written` where the selection it began
    /// with was, as a Visual selection in a field whose selections are written.
    func typesOverWrite(written: Bool = false) -> Bool { steps.indices.contains { typesOverWrite(at: $0, written: written) } }

    private func typesOverWrite(at index: Int, written: Bool) -> Bool {
        switch steps[index] {
        case .typeText, .clipboardInsert: break
        default: return false
        }
        for step in steps[..<index].reversed() {
            switch step {
            case .setSelection(let range): return !range.isEmpty
            case .settle, .captureSelectedText, .commit: continue
            default: return false
            }
        }
        return written
    }
}

// MARK: - Verdicts

extension Expectation {
    /// The key a non-converged settle blames, given the last selection it read.
    public func blamed(observed: Range<Int>?) -> Capability? {
        guard let observed, strike(observed) != nil else { return nil }
        return blame?.capability
    }

    /// The rule a failed settle's read broke, which strikes its key; nil when exempt.
    public func strike(_ observed: Range<Int>) -> Evidence.Why? {
        guard let blame, !blame.exempt else { return nil }
        return broken(blame, observed)
    }

    /// The exemption that leaves a failed settle's key unblamed.
    public func exemption(_ observed: Range<Int>) -> Evidence.Why? {
        guard let blame, strike(observed) == nil else { return nil }
        return blame.exemptions.first { exemption in
            exemption.all ? broken(blame, observed) != nil
                : exemption.offTarget && landing?.matches(observed) == false || exemption.unmoved.contains(observed)
        }.map { Evidence.Why($0.reason) }
    }

    /// Why a failed settle after a write missed, when its selected text is not the reason.
    public func miss(selection observed: Range<Int>?, length observedLength: Int?) -> Evidence.Why {
        if landing != nil && observed == nil || length != nil && observedLength == nil { return .unanswered }
        if let length, observedLength != length { return .length }
        if let landing, let observed, !landing.matches(observed) { return .moved }
        if let longest, let observed, observed.count > longest { return .tooLong }
        return .edge
    }

    public var checkedKey: Capability? {
        blame.flatMap { $0.exempt ? nil : $0.capability }
    }

    private func broken(_ blame: Blame, _ observed: Range<Int>) -> Evidence.Why? {
        if blame.unmoved.contains(observed) { return .unmoved }
        if blame.leavesCaret && !observed.isEmpty { return .leftSelection }
        if blame.selects && observed.isEmpty { return .leftCaret }
        if let longest, observed.count > longest { return .tooLong }
        if blame.offTarget && landing?.matches(observed) == false { return .offTarget }
        return nil
    }
}

private extension Expectation.Blame {
    var exempt: Bool { exemptions.contains(where: \.all) }
}

extension Evidence.Why {
    init(_ reason: Expectation.Exemption.Reason) {
        switch reason {
        case .paragraphLines: self = .paragraphLines
        case .emptyParagraph: self = .emptyParagraph
        case .webContent: self = .webContent
        }
    }
}
